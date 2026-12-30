#!/usr/bin/env python3
"""What macOS documents, what programs use, and what bitten lacks of it.

    tools/api-audit.py --scan NAME=DIR ... --programs FILE     read programs into FILE
    tools/api-audit.py --programs FILE                         what they use that is missing
    tools/api-audit.py --class NSWindow ...                    what one class or protocol lacks
    tools/api-audit.py --framework QuartzCore ...              what a framework lacks

A program stops at the first method, class, protocol or function that is not
there, and which one that is says little: its neighbours are missing too. So
this compares whole classes with Apple's documentation, and uses programs only
to say which classes to complete first.

--scan reads every x86-64 Mach-O file under a directory: what it imports from
macOS, the selectors it sends, the methods it has itself, and the names it
could look up. FILE keeps that, so the programs can be deleted.

The report ranks, by the number of programs that use each:
  functions   imported functions, classes and constants with no definition
  methods     documented members of a class that the program refers to, sent by
              the program, that bitten's class neither has nor inherits. That
              another class has a method of the name does not count.
  protocols   documented protocols the program names that cannot be looked up
  classes     the methods again, added up per class, with how much of the whole
              documented class is missing: the list to work from

The documentation is Apple's public index, read from developer.apple.com and
kept in --docs. Members that are newer than --macos, or not on macOS, are left
out. A method that is sent need not be reached, and one that is there need not
behave as on macOS."""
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
import threading

ROOT = pathlib.Path(__file__).resolve().parent.parent
SITE = "https://developer.apple.com/tutorials/data"
FRAMEWORKS = """appkit foundation objectivec quartzcore webkit corefoundation corevideo coregraphics coretext findersync
avfoundation avfaudio avkit usernotifications coreservices applicationservices security metal metalkit coreimage iokit
systemconfiguration pdfkit scriptingbridge servicemanagement uniformtypeidentifiers corelocation localauthentication
network iosurface imageio coremedia videotoolbox audiotoolbox coreaudio quicklookui quartz eventkit contacts storekit
gamecontroller multipeerconnectivity coredata""".split()
RUNTIME = re.compile(rb"objc_getProtocol|NSProtocolFromString|objc_getClass|NSClassFromString|objc_lookUpClass|sel_registerName")


def load_coverage():
    spec = importlib.util.spec_from_file_location("library_coverage", ROOT / "tools" / "library-coverage.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


# ---- the documentation ------------------------------------------------------
class Docs:
    def __init__(self, folder, macos):
        self.folder, self.macos = folder, tuple(map(int, macos.split(".")))
        self.kinds = {"class": {}, "protocol": {}}     # name -> {selector: page}
        self.framework, self.page_of = {}, {}
        self.refused = 0
        self.functions = {}                            # name -> (framework, page)
        folder.mkdir(parents=True, exist_ok=True)
        with concurrent.futures.ThreadPoolExecutor(4) as pool:
            for name, index in zip(FRAMEWORKS, pool.map(lambda f: self.fetch("index/" + f), FRAMEWORKS)):
                for tree in (index or {}).get("interfaceLanguages", {}).get("occ", []):
                    self.walk(tree, name, None)

    def fetch(self, path):
        """A page as it was published, from the cache or the site; None if there is none."""
        file = self.folder / (re.sub(r"[^\w.-]", "_", path)[:180] + ".json")
        if not file.exists():
            part = file.with_suffix(f".{threading.get_ident()}")
            done = subprocess.run(["curl", "-sSL", "--retry", "5", "--retry-all-errors", "-o", part, "-w", "%{http_code}", "--",
                                   f"{SITE}/{path}"], capture_output=True)
            code = done.stdout
            # A few pages are refused. Many refusals mean that the site wants us to stop.
            self.refused += code == b"403"
            if done.returncode or code not in (b"200", b"404", b"403") or self.refused > 40:
                raise SystemExit(f"api-audit: cannot read {SITE}/{path}: {code.decode()} {done.stderr.decode()[-200:]}")
            if code != b"200":
                part.write_bytes(b"null")
            part.rename(file)
        return json.loads(file.read_bytes())

    def walk(self, node, framework, owner):
        kind, title, path = node.get("type"), node.get("title", ""), node.get("path", "")
        if kind in self.kinds and path.startswith("/documentation/" + framework):
            owner = self.kinds[kind].setdefault(title, {})
            self.framework.setdefault(title, framework)
            self.page_of.setdefault(title, path)
        elif kind == "func" and path.startswith("/documentation/" + framework):
            self.functions.setdefault(title, (framework, path))
        elif owner is not None and kind == "method" and title[:2] in ("- ", "+ "):
            owner[title[0] + title[2:]] = path
        elif owner is not None and kind == "property":
            owner["@" + title] = path
        for child in node.get("children", []):
            self.walk(child, framework, owner)

    def facts(self, path):
        """(on this macOS, Objective-C declaration) from a page."""
        page = self.fetch(path.lstrip("/") + ".json") if path else None
        if not page:
            return True, ""
        platforms, text = page.get("metadata", {}).get("platforms"), ""
        sections = [page.get("primaryContentSections", [])]
        for variant in page.get("variantOverrides", []):
            if {"interfaceLanguage": "occ"} in variant.get("traits", []):
                for change in variant["patch"]:
                    value = change.get("value")
                    if change["path"] == "/metadata/platforms":
                        platforms = value
                    elif change["path"].startswith("/primaryContentSections"):
                        sections.append(value if isinstance(value, list) else [value])
        for section in sections:
            for part in section:
                for declaration in part.get("declarations", []) if isinstance(part, dict) else []:
                    if "occ" in declaration.get("languages", []):
                        text = "".join(t["text"] for t in declaration["tokens"])
        if platforms:
            mac = [p for p in platforms if p.get("name") == "macOS"]
            if not mac or mac[0].get("beta") or mac[0].get("unavailable"):
                return False, text
            introduced = mac[0].get("introducedAt")
            if introduced and tuple(map(int, introduced.split("."))) > self.macos:
                return False, text
        return True, text

    def prefetch(self, paths):
        """Reads pages that will be asked for, several at a time."""
        with concurrent.futures.ThreadPoolExecutor(4) as pool:
            list(pool.map(lambda path: self.fetch(path.lstrip("/") + ".json"), paths))

    @staticmethod
    def satisfied(member, known):
        if member[0] != "@":
            return member in known
        name = member[1:2].upper() + member[2:]
        return any(f"{k}set{name}:" in known and (k + member[1:] in known or f"{k}is{name}" in known) for k in "+-")

    def selectors(self, member, path, known):
        """The methods a documented member stands for. known: those there are."""
        if self.satisfied(member, known):
            return []
        if member[0] != "@":
            return [member] if self.facts(path)[0] else []
        name = member[1:]
        setter = f"set{name[:1].upper()}{name[1:]}:"
        there, text = self.facts(path)
        if not there or not text.startswith("@property") and text:
            return []
        attributes = re.search(r"@property\s*\(([^)]*)\)", text)
        attributes = [a.strip() for a in attributes[1].split(",")] if attributes else []
        kind = "+" if "class" in attributes else "-"
        getter = next((a[7:].strip() for a in attributes if a.startswith("getter=")), name)
        setter = next((a[7:].strip() for a in attributes if a.startswith("setter=")), setter)
        wanted = [kind + getter] + ([] if "readonly" in attributes else [kind + setter])
        return [s for s in wanted if s not in known]


# ---- bitten -----------------------------------------------------------------
class Bitten:
    def __init__(self, mrun, coverage, nm):
        self.classes, self.protocols, self.parent, self.conforms = {}, {}, {}, collections.defaultdict(set)
        listing = subprocess.run([mrun, "--list-objc"], capture_output=True, text=True, errors="replace")
        if "class NSObject " not in listing.stdout:
            sys.exit(f"api-audit: {mrun} --list-objc: {listing.stderr[-300:]}")
        for line in listing.stdout.splitlines():
            if line.startswith("class "):
                _, name, parent = line.split(" ")[:3]
                current = self.classes.setdefault(name, set())
                self.parent[name] = parent
            elif line.startswith("protocol "):
                current = self.protocols.setdefault(line[9:], set())
            elif line[0] == "<":
                self.conforms[name].add(line[1:])
            else:
                current.add(line)
        self.symbols = coverage.implemented(mrun, nm)
        self.every = set().union(*self.classes.values())

    def known(self, name, documented=()):
        """Every method a class has or inherits; a class object is an NSObject too.
        The objects of an abstract class are its private subclasses' (NSArray)."""
        found = set().union(*(self.classes[c] for c, parent in self.parent.items() if parent == name and c not in documented))
        seen = set()
        while name in self.classes and name not in seen:
            seen.add(name)
            found |= self.classes[name]
            name = self.parent[name]
        return found | {"+" + m[1:] for m in self.classes.get("NSObject", ()) if m[0] == "-"}


def missing_members(docs, bitten, name):
    """{selector: page} of what is documented for a class and neither there nor inherited."""
    known, members = bitten.known(name, docs.kinds["class"]), docs.kinds["class"].get(name, {})
    docs.prefetch(path for member, path in members.items() if not docs.satisfied(member, known))
    found = {}
    for member, path in members.items():
        for selector in docs.selectors(member, path, known):
            found[selector] = path
    return found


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


def scan_file(path, coverage, tools, names):
    m = MachO(path)
    found = {"imports": {" ".join(pair) for pair in coverage.imports(path, *tools)}, "sent": set(), "own": set(), "names": set()}
    if m.segments:
        found["sent"], found["own"] = m.sent(), m.own()
        if RUNTIME.search(m.data):
            found["names"] = {t.decode() for t in re.findall(rb"\0([A-Za-z][\w:]{3,90})(?=\0)", m.data)} & names
            found["names"] |= {t.decode() for t in re.findall(rb"[A-Za-z_][A-Za-z0-9_]{5,60}", m.data)} & {
                n for n in names if ":" not in n}
    return found


def scan(program, folder, coverage, tools, names):
    total = {"imports": set(), "sent": set(), "own": set(), "names": set()}
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        for found in pool.map(lambda p: scan_file(p, coverage, tools, names), coverage.machos(folder)):
            for key, value in found.items():
                total[key] |= value
    print(f"{program}: " + ", ".join(f"{len(v)} {k}" for k, v in total.items()), file=sys.stderr)
    return {k: sorted(v) for k, v in total.items()}


# ---- reports ----------------------------------------------------------------
def report(docs, bitten, programs, limit, coverage, mrun):
    print(f"# {len(programs)} programs: {', '.join(programs)}\n")

    functions = collections.defaultdict(set)
    host = coverage.host_symbols(mrun, {tuple(pair.split(" ", 1)) for p in programs.values() for pair in p["imports"]})
    for name, p in programs.items():
        for pair in p["imports"]:
            library, symbol = pair.split(" ", 1)
            if symbol not in bitten.symbols and (library, symbol) not in host and not symbol.startswith(("_$s", "__swift", "__Z")):
                functions[symbol].add(name)
    print(f"## Functions, classes and constants without a definition: {len(functions)}")
    for symbol, who in sorted(functions.items(), key=lambda kv: (-len(kv[1]), kv[0]))[:limit]:
        where = docs.functions.get(symbol[1:], ("",))[0] or docs.framework.get(symbol.rpartition("$_")[2], "")
        print(f"{len(who)}\t{symbol}\t{where}\t{' '.join(sorted(who))}")

    used, gaps = collections.defaultdict(lambda: collections.defaultdict(set)), {}
    for name, p in programs.items():
        sent = (set(p["sent"]) | {n for n in p["names"] if ":" in n}) - set(p["own"])
        referred = {s.rpartition("$_")[2] for s in p["imports"] if " _OBJC_CLASS_$_" in s} | set(p["names"])
        for cls in docs.kinds["class"]:
            if cls in bitten.classes:
                if cls not in gaps:
                    gaps[cls] = missing_members(docs, bitten, cls)
                # An object can also come from another call, without its class being
                # named: then only a method that no class has at all counts.
                for selector in gaps[cls]:
                    if selector[1:] in sent and (cls in referred or selector[1:] not in bitten.every_name):
                        used[cls][selector].add(name)
    methods = [(len(who), cls, selector, who) for cls, found in used.items() for selector, who in found.items()]
    print(f"\n## Documented methods that programs send and the class lacks: {len(methods)}")
    for n, cls, selector, who in sorted(methods, key=lambda m: (-m[0], m[1], m[2]))[:limit]:
        print(f"{n}\t{selector[0]}[{cls} {selector[1:]}]\t{docs.framework[cls]}\t{' '.join(sorted(who))}")

    named = collections.defaultdict(set)
    for name, p in programs.items():
        for protocol in set(p["names"]) & set(docs.kinds["protocol"]):
            if protocol not in bitten.protocols:
                named[protocol].add(name)
    print(f"\n## Documented protocols that programs name and that cannot be looked up: {len(named)}")
    for protocol, who in sorted(named.items(), key=lambda kv: (-len(kv[1]), kv[0]))[:limit]:
        print(f"{len(who)}\t{protocol}\t{docs.framework[protocol]}\t{' '.join(sorted(who))}")

    print(f"\n## Classes, by the programs that send something they lack: {len(used)}")
    order = sorted(used, key=lambda c: (-len(set().union(*used[c].values())), -len(used[c]), c))
    for cls in order[:limit]:
        print(f"{len(set().union(*used[cls].values()))}\t{cls}\t{docs.framework[cls]}\t"
              f"{len(used[cls])} sent, {len(gaps[cls])} of the documented class missing")


def report_class(docs, bitten, name):
    if name in docs.kinds["class"]:
        if name not in bitten.classes:
            there, _ = docs.facts(docs.page_of[name])
            print(f"## {name}: no such class{'' if there else ' (nor on this macOS)'}")
            return
        gap = missing_members(docs, bitten, name)
        print(f"## {name}: {len(gap)} missing of {len(docs.kinds['class'][name])} documented members")
        for selector, path in sorted(gap.items()):
            print(f"{selector}\t{docs.facts(path)[1]}")
    if name in docs.kinds["protocol"]:
        known, gap = bitten.protocols.get(name), {}
        for member, path in docs.kinds["protocol"][name].items():
            for selector in docs.selectors(member, path, known or set()):
                gap[selector] = path
        if known is None or gap:
            state = "cannot be looked up" if known is None else "there"
            print(f"## protocol {name}: {state}; {len(gap)} documented methods missing")
            for selector, path in sorted(gap.items()):
                print(f"{selector}\t{docs.facts(path)[1]}")


def report_framework(docs, bitten, framework):
    framework = framework.lower()
    print(f"## {framework}")
    for kind, there in ("class", bitten.classes), ("protocol", bitten.protocols):
        names = [n for n in docs.kinds[kind] if docs.framework[n] == framework]
        docs.prefetch(docs.page_of[n] for n in names if n not in there)
        absent = [n for n in names if n not in there and docs.facts(docs.page_of[n])[0]]
        print(f"{kind}: {len(names)} documented, absent {len(absent)}: {' '.join(sorted(absent))}")
    docs.prefetch(path for f, (where, path) in docs.functions.items() if where == framework and "_" + f not in bitten.symbols)
    absent = [f for f, (where, path) in docs.functions.items()
              if where == framework and "_" + f not in bitten.symbols and docs.facts(path)[0]
              and " NS_INLINE" not in docs.facts(path)[1] and "static inline" not in docs.facts(path)[1]]
    print(f"functions absent {len(absent)}: {' '.join(sorted(absent))}")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--mrun", default=ROOT / "build" / "mrun", type=pathlib.Path)
    p.add_argument("--docs", default=pathlib.Path.home() / ".cache" / "bitten-docs", type=pathlib.Path)
    p.add_argument("--macos", default="15.0")
    p.add_argument("--programs", type=pathlib.Path)
    p.add_argument("--scan", nargs="+", metavar="NAME=DIR", default=[])
    p.add_argument("--class", nargs="+", dest="classes", default=[])
    p.add_argument("--framework", nargs="+", default=[])
    p.add_argument("--limit", type=int, default=10**6)
    o = p.parse_args()
    if not (o.programs or o.classes or o.framework) or o.scan and not o.programs:
        p.error("nothing to do")
    coverage = load_coverage()
    docs = Docs(o.docs, o.macos)
    if o.scan:
        tools = coverage.find("llvm-nm"), coverage.find("llvm-otool")
        names = set(docs.kinds["class"]) | set(docs.kinds["protocol"])
        names |= {m[1:] for kind in docs.kinds.values() for found in kind.values() for m in found if ":" in m}
        programs = json.loads(o.programs.read_text()) if o.programs.exists() else {}
        for item in o.scan:
            name, _, folder = item.partition("=")
            programs[name] = scan(name, folder, coverage, tools, names)
            o.programs.write_text(json.dumps(programs, indent=0))
        return
    bitten = Bitten(str(o.mrun), coverage, coverage.find("llvm-nm"))
    bitten.every_name = {m[1:] for m in bitten.every}
    for name in o.classes:
        report_class(docs, bitten, name)
    for name in o.framework:
        report_framework(docs, bitten, name)
    if o.programs:
        report(docs, bitten, json.loads(o.programs.read_text()), o.limit, coverage, o.mrun)


if __name__ == "__main__":
    main()
