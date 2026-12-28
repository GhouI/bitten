#!/usr/bin/env python3
"""Libraries linked before dyld info existed (macOS 10.5 and earlier): relocation
entries, symbol pointers bound through the indirect symbol table, __dyld."""
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

LIB = """
int puts(const char *); int strcmp(const char *, const char *); extern int *__stderrp;
static int numbers[4] = {1, 2, 3, 4};
static int *second = &numbers[1];              /* a local relocation */
static int (*compare)(const char *, const char *) = strcmp;  /* an external one */
extern char **environ;
/* names make room in the export trie, where the relocation entries go */
int room_for_relocation_entries_one(void) { return 1; }
int room_for_relocation_entries_two(void) { return 2; }
int room_for_relocation_entries_three(void) { return 3; }
__attribute__((section("__DATA,__dyld"))) void *dyld_entry[2] = {(void *)0x1000, (void *)0x1000};
__attribute__((weak)) int shared = 2;         /* the program's comes first */
static int started;
__attribute__((constructor)) static void start(void) { started = *second; }
int classic(void) {
    void *found = 0;
    int (*lookup)(const char *, void **) = (int (*)(const char *, void **))dyld_entry[1];
    if (started != 2 || compare("a", "a") || !compare("a", "b")) return 1;
    if (!environ) return 2;                    /* a symbol pointer */
    if (!lookup("__dyld_image_count", &found) || !found) return 3;
    if (shared != 1) return 5;
    return puts("classic") < 0 ? 4 : 42;       /* a lazy pointer */
}
"""
MAIN = """
__attribute__((weak)) int shared = 1;
int classic(void);
int main(void) { return classic() == 42 && shared == 1 ? 0 : 1; }
"""


def uleb(data, at):
    value = shift = 0
    while True:
        byte = data[at]
        at += 1
        value |= (byte & 127) << shift
        shift += 7
        if not byte & 128:
            return value, at


def to_classic(path):
    """Replace the library's dyld info by what an old linker wrote."""
    data = bytearray(path.read_bytes())
    at, segments, info, dysymtab, symtab, sections = 32, [], None, None, None, []
    for _ in range(struct.unpack_from("<I", data, 16)[0]):
        cmd, size = struct.unpack_from("<II", data, at)
        if cmd == 0x19:
            segments.append(struct.unpack_from("<QQQQII", data, at + 24))
            for i in range(struct.unpack_from("<I", data, at + 64)[0]):
                s = at + 72 + i * 80
                sections.append((bytes(data[s:s + 16]).rstrip(b"\0"), *struct.unpack_from("<QQ", data, s + 32),
                                 struct.unpack_from("<I", data, s + 64)[0] & 0xFF))
        elif cmd in (0x22, 0x80000022):
            info = at
        elif cmd == 0xB:
            dysymtab = at
        elif cmd == 2:
            symtab = struct.unpack_from("<IIII", data, at + 8)
        at += size
    pointers = [(a, a + n) for _, a, n, kind in sections if kind in (6, 7)]
    base = next(s[0] for s in segments if s[5] & 2)
    rebase_off, rebase_size, bind_off, bind_size = struct.unpack_from("<IIII", data, info + 8)

    local, p, end, address = [], rebase_off, rebase_off + rebase_size, 0
    while p < end:
        op, imm = data[p] & 0xF0, data[p] & 15
        p += 1
        if op == 0:
            break
        count = skip = 0
        if op == 0x20:
            value, p = uleb(data, p)
            address = segments[imm][0] + value
        elif op == 0x30:
            value, p = uleb(data, p)
            address += value
        elif op == 0x40:
            address += imm * 8
        elif op == 0x50:
            count = imm
        elif op == 0x60:
            count, p = uleb(data, p)
        elif op == 0x70:
            count = 1
            skip, p = uleb(data, p)
        elif op == 0x80:
            count, p = uleb(data, p)
            skip, p = uleb(data, p)
        for _ in range(count):
            if not any(a <= address < b for a, b in pointers):
                local.append(address)
            address += 8 + skip

    names = {}
    for i in range(symtab[1]):
        start = symtab[2] + struct.unpack_from("<I", data, symtab[0] + 16 * i)[0]
        names[bytes(data[start:data.index(0, start)])] = i
    external, p, end, address, name = [], bind_off, bind_off + bind_size, 0, b""
    while p < end:
        op, imm = data[p] & 0xF0, data[p] & 15
        p += 1
        if op == 0:
            break
        count = skip = 0
        if op == 0x40:
            stop = data.index(0, p)
            name, p = bytes(data[p:stop]), stop + 1
        elif op in (0x20, 0x60):
            _, p = uleb(data, p)
        elif op == 0x70:
            value, p = uleb(data, p)
            address = segments[imm][0] + value
        elif op == 0x80:
            value, p = uleb(data, p)
            address = (address + value) % (1 << 64)
        elif op == 0x90:
            count = 1
        elif op == 0xA0:
            count = 1
            skip, p = uleb(data, p)
        elif op == 0xB0:
            count, skip = 1, imm * 8
        elif op == 0xC0:
            count, p = uleb(data, p)
            skip, p = uleb(data, p)
        for _ in range(count):
            if not any(a <= address < b for a, b in pointers):
                external.append((address, names[name]))
            address += 8 + skip
    assert local and external

    entries = [struct.pack("<iI", a - base, 3 << 25) for a in local]
    entries += [struct.pack("<iI", a - base, i | 3 << 25 | 1 << 27) for a, i in external]
    table = b"".join(entries)
    trie_off, trie_size = struct.unpack_from("<II", data, info + 40)
    assert len(table) <= trie_size, (len(table), trie_size)
    data[trie_off:trie_off + len(table)] = table
    struct.pack_into("<IIII", data, dysymtab + 64, trie_off + 8 * len(local), len(external), trie_off, len(local))
    size = struct.unpack_from("<I", data, info + 4)[0]
    data[info:info + size] = struct.pack("<II", 0x2B, size) + bytes(size - 8)
    path.write_bytes(data)


def main():
    mrun, cc, ld, sdk = sys.argv[1:5]
    with tempfile.TemporaryDirectory(prefix="bitten-classic-") as tmp:
        tmp = Path(tmp)
        for name, source, flags in (("lib", LIB, ["-dylib", "-install_name", "@executable_path/lib", "-no_fixup_chains"]),
                                    ("main", MAIN, ["-e", "_main", tmp / "lib"])):
            (tmp / f"{name}.c").write_text(source)
            subprocess.run([cc, "-target", "x86_64-apple-macos10.13", "-ffreestanding", "-fno-builtin", "-nostdinc",
                            "-fno-stack-protector", "-c", "-o", tmp / f"{name}.o", tmp / f"{name}.c"], check=True)
            subprocess.run([ld, "-arch", "x86_64", "-platform_version", "macos", "10.13", "10.13", f"-L{sdk}", "-lSystem",
                            *flags, "-o", tmp / name, tmp / f"{name}.o"], check=True)
        to_classic(tmp / "lib")
        r = subprocess.run([mrun, tmp / "main"], capture_output=True, text=True, timeout=60)
        assert (r.returncode, r.stdout) == (0, "classic\n"), r
    print("classic relocations: ok")


if __name__ == "__main__":
    main()
