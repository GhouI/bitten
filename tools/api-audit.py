#!/usr/bin/env python3
"""What programs use of macOS that bitten lacks, by how many use it.

    tools/api-audit.py --scan NAME=DIR ... --programs FILE     read programs into FILE
    tools/api-audit.py --programs FILE                         what they use that is missing

--scan reads every x86-64 Mach-O file under a directory: what it imports from
macOS, the selectors it sends, the methods it has itself, the protocols it was
compiled with, and those it could look up by name. FILE keeps that, so the
programs can be deleted.

The report ranks, by the number of programs that use each:
  functions   imported functions, classes and constants with no definition
  methods     selectors a program sends that neither its own classes nor any of
              bitten's have a method for
  protocols   names of protocols, in files that look protocols up, that cannot
              be looked up here. A name counts as a protocol's when one of the
              programs was compiled with that protocol.

It reads nothing but the programs and bitten, so it cannot say which class a
method belongs to, nor what else that class should have: look that up in the
class's documentation. A method that is sent need not be reached, and one that
another class has is not listed."""
import argparse
import collections
import concurrent.futures
import importlib.util
import json
import pathlib
import re
import struct
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
LOOKUP = re.compile(rb"objc_getProtocol|NSProtocolFromString")


def load_coverage():
    spec = importlib.util.spec_from_file_location("library_coverage", ROOT / "tools" / "library-coverage.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


# ---- bitten -----------------------------------------------------------------
class Bitten:
    def __init__(self, mrun, coverage, nm):
        self.methods, self.protocols = set(), set()
        listing = subprocess.run([mrun, "--list-objc"], capture_output=True, text=True, errors="replace")
        if "class NSObject " not in listing.stdout:
            sys.exit(f"api-audit: {mrun} --list-objc: {listing.stderr[-300:]}")
        for line in listing.stdout.splitlines():
            if line.startswith("protocol "):
                self.protocols.add(line[9:])
            elif line[0] in "+-":
                self.methods.add(line[1:])
        self.symbols = coverage.implemented(mrun, nm)


# ---- programs ---------------------------------------------------------------
class MachO:
    """The x86-64 slice of a file, as far as Objective-C goes."""

    def __init__(self, path):
        data = path.read_bytes()
        if data[:4] in (b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"):
            wide = data[3] == 0xBF
            for i in range(struct.unpack_from(">I", data, 4)[0]):
                cpu, _, offset, size = struct.unpack_from(">IIQQ" if wide else ">IIII", data, 8 + i * (32 if wide else 20))
                if cpu == 0x01000007:
                    data = data[offset:offset + size]
                    break
        self.data, self.segments, self.sections = data, [], collections.defaultdict(list)
        self.base = 0
        if len(data) < 32 or data[:8] != b"\xcf\xfa\xed\xfe\x07\0\0\1":
            return
        at = 32
        for _ in range(struct.unpack_from("<I", data, 16)[0]):
            command, size = struct.unpack_from("<II", data, at)
            if command == 0x19:
                address, extent, offset, length, _, _, count = struct.unpack_from("<QQQQiiI", data, at + 24)
                self.segments.append((address, length, offset))
                if data[at + 8:at + 24].rstrip(b"\0") == b"__TEXT":
                    self.base = address
                for i in range(count):
                    s = at + 72 + 80 * i
                    name = data[s:s + 16].rstrip(b"\0").decode()
                    self.sections[name].append(struct.unpack_from("<QQI", data, s + 32))
            at += size

    def offset(self, address):
        for start, length, offset in self.segments:
            if start <= address < start + length:
                return offset + address - start

    def pointer(self, address):
        """What a slot points at: a plain pointer, or a chained rebase."""
        offset = self.offset(address)
        if offset is None or offset + 8 > len(self.data):
            return 0
        value, = struct.unpack_from("<Q", self.data, offset)
        if value >> 63:                                  # a bind
            return 0
        for target in (value, value & 0xFFFFFFFFF, self.base + (value & 0xFFFFFFFFF)):
            if target and self.offset(target) is not None:
                return target
        return 0

    def u32(self, address):
        offset = self.offset(address)
        return struct.unpack_from("<I", self.data, offset)[0] if offset is not None and offset + 4 <= len(self.data) else 0

    def i32(self, address):
        return (self.u32(address) ^ 0x80000000) - 0x80000000

    def string(self, address):
        offset = self.offset(address)
        if offset is None:
            return ""
        return self.data[offset:self.data.find(b"\0", offset)].decode(errors="replace")

    def slots(self, section):
        for address, size, _ in self.sections.get(section, []):
            yield from range(address, address + size // 8 * 8, 8)

    def sent(self):
        return {self.string(self.pointer(slot)) for slot in self.slots("__objc_selrefs")} - {""}

    def method_list(self, address):
        if not address:
            return
        flags, count = self.u32(address), self.u32(address + 4)
        size = flags & 0xFFFC
        if count > 100000:
            return
        for i in range(count):
            entry = address + 8 + i * size
            if flags & 0x80000000:                       # relative, through a selector reference
                yield self.string(self.pointer(entry + self.i32(entry)))
            else:
                yield self.string(self.pointer(entry))

    def own(self):
        """The methods of the classes and categories in this file."""
        found = set()
        for slot in self.slots("__objc_classlist"):
            cls = self.pointer(slot)
            for c in (cls, self.pointer(cls)):
                data = self.pointer(c + 32) & ~7 if c else 0
                found.update(self.method_list(self.pointer(data + 32) if data else 0))
        for slot in self.slots("__objc_catlist"):
            category = self.pointer(slot)
            for field in (16, 24):
                found.update(self.method_list(self.pointer(category + field) if category else 0))
        return found - {""}


    def protocols(self):
        """The names of the protocols this file was compiled with."""
        found = {self.string(self.pointer(p + 8)) for slot in self.slots("__objc_protolist") if (p := self.pointer(slot))}
        return {n for n in found if re.fullmatch(r"[A-Za-z]\w{4,90}", n)}


def scan_file(path, coverage, tools):
    m = MachO(path)
    found = {"imports": {" ".join(pair) for pair in coverage.imports(path, *tools)}, "sent": set(), "own": set(), "compiled": set()}
    if m.segments:
        found["sent"], found["own"], found["compiled"] = m.sent(), m.own(), m.protocols()
    return found


def scan(folder, coverage, tools):
    total = {"imports": set(), "sent": set(), "own": set(), "compiled": set()}
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        for found in pool.map(lambda p: scan_file(p, coverage, tools), coverage.machos(folder)):
            for key, value in found.items():
                total[key] |= value
    return total


def looked_up(folder, coverage, names):
    """Which of these protocols are named in files that look protocols up."""
    names, found = [n.encode() for n in names], set()
    for path in coverage.machos(folder):
        data = MachO(path).data
        if LOOKUP.search(data):
            # Rust keeps its strings end to end, so a name can be inside a longer word.
            words = b"\n".join(set(re.findall(rb"[A-Za-z_][A-Za-z0-9_]{4,}", data)))
            found |= {n.decode() for n in names if n in words}
    return found


# ---- the report -------------------------------------------------------------
def ranked(title, found, limit):
    print(f"## {title}: {len(found)}")
    for name, who in sorted(found.items(), key=lambda kv: (-len(kv[1]), kv[0]))[:limit]:
        print(f"{len(who)}\t{name}\t{' '.join(sorted(who))}")
    print()


def report(bitten, programs, limit, coverage, mrun):
    print(f"# {len(programs)} programs: {', '.join(programs)}\n")
    functions, methods, protocols = (collections.defaultdict(set) for _ in range(3))
    host = coverage.host_symbols(mrun, {tuple(pair.split(" ", 1)) for p in programs.values() for pair in p["imports"]})
    for name, p in programs.items():
        for pair in p["imports"]:
            library, symbol = pair.split(" ", 1)
            if symbol not in bitten.symbols and (library, symbol) not in host and not symbol.startswith(("_$s", "__swift", "__Z")):
                functions[symbol].add(name)
        for selector in set(p["sent"]) - set(p["own"]) - bitten.methods:
            methods[selector].add(name)
        for protocol in set(p["looked_up"]) - set(p["compiled"]) - bitten.protocols:
            protocols[protocol].add(name)
    ranked("Functions, classes and constants without a definition", functions, limit)
    ranked("Methods that programs send and no class has", methods, limit)
    ranked("Protocols that programs name and that cannot be looked up", protocols, limit)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--mrun", default=ROOT / "build" / "mrun", type=pathlib.Path)
    p.add_argument("--programs", type=pathlib.Path, required=True)
    p.add_argument("--scan", nargs="+", metavar="NAME=DIR", default=[])
    p.add_argument("--limit", type=int, default=10**6)
    o = p.parse_args()
    coverage = load_coverage()
    if o.scan:
        tools = coverage.find("llvm-nm"), coverage.find("llvm-otool")
        programs = json.loads(o.programs.read_text()) if o.programs.exists() else {}
        folders = dict(item.split("=", 1) for item in o.scan)
        for name, folder in folders.items():
            programs[name] = scan(folder, coverage, tools)
            print(f"{name}: " + ", ".join(f"{len(v)} {k}" for k, v in programs[name].items()), file=sys.stderr)
        names = set().union(*(p["compiled"] for p in programs.values()))
        for name, folder in folders.items():
            programs[name]["looked_up"] = looked_up(folder, coverage, names) if names else set()
        o.programs.write_text(json.dumps({n: {k: sorted(v) for k, v in p.items()} for n, p in programs.items()}, indent=0))
        return
    report(Bitten(str(o.mrun), coverage, coverage.find("llvm-nm")), json.loads(o.programs.read_text()), o.limit, coverage, o.mrun)


if __name__ == "__main__":
    main()
