#!/usr/bin/env python3
"""Exercise Mach-O export-trie lookup for legacy ld64 empty leaf edges and bounds checks."""
import struct
import subprocess
import sys
import tempfile
from pathlib import Path


def uleb(n):
    buf = bytearray()
    while n >= 128:
        buf.append(128 | (n & 127))
        n >>= 7
    buf.append(n)
    return bytes(buf)


def encode_trie(nodes):
    """Encode a list of (terminal_bytes, [(edge_bytes, child_idx), ...]) nodes."""
    offsets = [0] * len(nodes)
    for _ in range(16):
        cur = 0
        encoded = []
        changed = False
        for i, (term, edges) in enumerate(nodes):
            if offsets[i] != cur:
                offsets[i] = cur
                changed = True
            buf = bytearray(uleb(len(term)) + term + bytes([len(edges)]))
            for edge, child in edges:
                buf += edge + b"\x00" + uleb(offsets[child])
            encoded.append(bytes(buf))
            cur += len(buf)
        if not changed:
            return b"".join(encoded)
    raise RuntimeError("export trie offsets did not converge")


def locate_tables(data):
    offset = 32  # mach_header_64
    ncmds = struct.unpack_from("<I", data, 16)[0]
    symtab = None
    export_field = None
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", data, offset)
        if cmd == 0x2:  # LC_SYMTAB
            symtab = struct.unpack_from("<IIII", data, offset + 8)
        elif cmd in (0x22, 0x80000022):  # LC_DYLD_INFO[_ONLY]
            export_field = offset + 40
        elif cmd == 0x80000033:  # LC_DYLD_EXPORTS_TRIE
            export_field = offset + 8
        offset += size
    assert symtab is not None and export_field is not None
    return symtab, export_field


def replace_trie(lib, trie):
    data = bytearray(lib.read_bytes())
    _, export_field = locate_tables(data)
    trieoff, reserved = struct.unpack_from("<II", data, export_field)
    assert len(trie) <= reserved, f"trie {len(trie)} > reserved {reserved}"
    data[trieoff:trieoff + len(trie)] = trie
    struct.pack_into("<I", data, export_field + 4, len(trie))
    lib.write_bytes(data)


def make_legacy_trie(lib, shape):
    data = bytearray(lib.read_bytes())
    symtab, _ = locate_tables(data)
    symoff, nsyms, stroff, _ = symtab

    values = {}
    for i in range(nsyms):
        nameoff, _, _, _, value = struct.unpack_from("<IBBHQ", data, symoff + 16 * i)
        start = stroff + nameoff
        name = bytes(data[start:data.index(0, start)])
        values[name] = value

    def term_bytes(name):
        return b"\x00" + uleb(values[name])

    # Place the exact-name export _pick under an empty child edge of the
    # non-terminal _pick node, alongside the longer _pick_long child.
    branch_edges = [(b"", 3), (b"_long", 2)] if shape == "first" else [(b"_long", 2), (b"", 3)]
    if shape == "inner":
        # fontconfig 2.13: an empty edge leads to a node with names below it.
        nodes = [
            (b"", [(b"_pi", 1)]),
            (b"", [(b"zza", 4), (b"", 2)]),
            (b"", [(b"ck", 3)]),
            (term_bytes(b"_pick"), [(b"_long", 4)]),
            (term_bytes(b"_pick_long"), []),
        ]
        return replace_trie(lib, encode_trie(nodes))
    trie = encode_trie([
        (b"", [(b"_pick", 1)]),          # 0: root
        (b"", branch_edges),             # 1: _pick (non-terminal)
        (term_bytes(b"_pick_long"), []), # 2: _pick_long terminal
        (term_bytes(b"_pick"), []),      # 3: _pick terminal via empty edge
    ])
    replace_trie(lib, trie)


def main():
    mrun, cc, ld, sdk = sys.argv[1:]
    cc = [cc, "-target", "x86_64-apple-macos11", "-c"]
    ld = [ld, "-arch", "x86_64", "-platform_version", "macos", "11.0", "11.0"]

    with tempfile.TemporaryDirectory(prefix="bitten-export-trie-") as tmp:
        tmp = Path(tmp)
        (tmp / "lib.c").write_text(
            "int pick(void) { return 17; }\n"
            "int pick_long(void) { return 23; }\n"
            "int reserve_linkedit_trie_space(void) { return 0; }\n"
        )
        (tmp / "test.c").write_text(
            "extern int pick(void), pick_long(void);\n"
            "extern void *dlsym(void *, const char *);\n"
            "int main(void) {\n"
            "    void *rtld_default = (void *)-2;\n"
            "    int (*p)(void) = dlsym(rtld_default, \"pick\");\n"
            "    int (*pl)(void) = dlsym(rtld_default, \"pick_long\");\n"
            "    if (pick() != 17 || pick_long() != 23) return 1;\n"
            "    if (!p || p() != 17 || !pl || pl() != 23) return 2;\n"
            "    if (dlsym(rtld_default, \"pick_missing\") != (void *)0) return 3;\n"
            "    if (dlsym(rtld_default, \"pic\") != (void *)0) return 4;\n"
            "    return 0;\n"
            "}\n"
        )
        (tmp / "probe_bad.c").write_text(
            "extern void *dlopen(const char *, int);\n"
            "extern void *dlsym(void *, const char *);\n"
            "int main(int argc, char **argv) {\n"
            "    for (int i = 1; i < argc; i++) {\n"
            "        void *h = dlopen(argv[i], 2);\n"
            "        if (!h) return 10 + i;\n"
            "        if (dlsym(h, \"pick\") != (void *)0) return 20 + i;\n"
            "        if (dlsym(h, \"\") != (void *)0) return 30 + i;\n"
            "    }\n"
            "    return 0;\n"
            "}\n"
        )
        subprocess.run([*cc, tmp / "lib.c", "-o", tmp / "lib.o"], check=True)
        subprocess.run([*cc, tmp / "test.c", "-o", tmp / "test.o"], check=True)
        subprocess.run([*cc, tmp / "probe_bad.c", "-o", tmp / "probe_bad.o"], check=True)

        for shape in ("last", "first", "inner"):
            lib = tmp / f"liblegacy_{shape}.dylib"
            exe = tmp / f"test_{shape}"
            subprocess.run([*ld, "-dylib", "-install_name", f"@loader_path/{lib.name}",
                            "-o", lib, tmp / "lib.o"], check=True)
            subprocess.run([*ld, "-e", "_main", "-L" + sdk, "-lSystem",
                            "-o", exe, tmp / "test.o", lib], check=True)
            make_legacy_trie(lib, shape)
            subprocess.run([mrun, "--check", exe], check=True)
            subprocess.run([mrun, exe], check=True)

        # Verify malformed tries fail closed without crashing or looping.
        probe = tmp / "probe_bad"
        subprocess.run([*ld, "-e", "_main", "-L" + sdk, "-lSystem",
                        "-o", probe, tmp / "probe_bad.o"], check=True)
        empty_cycle = encode_trie([
            (b"", [(b"_pick", 1)]),          # 0: root -> _pick
            (b"", [(b"", 1)]),               # 1: empty-edge self cycle
        ])
        bad_reexport = encode_trie([
            (b"", [(b"_pick", 1)]),          # 0: root -> _pick
            (b"\x08\x01", []),               # 1: REEXPORT missing NUL name
        ])
        bad_cases = [
            ("bad_term", b"\x7f"),                   # terminal length past end
            ("bad_edge", b"\x00\x01_pick"),          # unterminated edge string
            ("bad_trunc_off", b"\x00\x01_pick\x00"), # missing child offset ULEB
            ("bad_off", b"\x00\x01_pick\x00\x7f"),   # child offset past trie_size
            ("empty_cycle", empty_cycle),            # empty-edge self cycle
            ("bad_reexport", bad_reexport),          # truncated reexport terminal
        ]
        bad_libs = []
        for label, payload in bad_cases:
            lib = tmp / f"lib{label}.dylib"
            subprocess.run([*ld, "-dylib", "-install_name", str(lib),
                            "-o", lib, tmp / "lib.o"], check=True)
            replace_trie(lib, payload)
            bad_libs.append(str(lib))
        subprocess.run([mrun, probe, *bad_libs], check=True)

    print("export trie ok")


if __name__ == "__main__":
    main()
