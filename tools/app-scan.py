#!/usr/bin/env python3
"""What programs ask macOS for that bitten does not have, read from their files.

    tools/app-scan.py scan FOLDER [--facts FILE.gz] [--mrun build/mrun] [--out FILE.json]
    tools/app-scan.py scan FILE.gz [--mrun build/mrun] [--out FILE.json]
    tools/app-scan.py rank FILE.json...

Nothing is run. scan reads the x86-64 half of every Mach-O file under FOLDER
(an unpacked disk image or a .app) and lists, against this build of bitten,
what follows. --facts keeps what the program asks for, so that a later build of
bitten can be compared without the program:

  imports    functions, constants, classes and Swift names no library of
             bitten defines
  selectors  Objective-C methods the program sends that no class of bitten
             has and the program does not define itself
  typed      methods sent to a class of macOS by name ([NSDate now]) that
             this class of bitten lacks, even if another class has one by
             that name
  named      strings shaped like a method's name, in programs that send
             messages by string (Rust, Go); some are not methods at all
  hollow     functions bitten has that do nothing but give one fixed answer
             (from its C source), which may or may not be the right one

Each carries what can be told about how it is used:

  weak      every file imports it weakly, so it may be tested for first
  asked     every use is in a function that also asks respondsToSelector:
            about it
  newer     every use is in code skipped unless macOS is newer than 15
  launch    a file loaded with the main program, or named by one, has it
  start     a chain of plain calls, blocks and the program's own methods
            leads to it from main, +load or the end of launching

rank counts the programs that need each name, most wanted first.

What this cannot see: names built at run time (dlsym, NSSelectorFromString,
scripts), code in archives such as .jar, anything downloaded later, whether a
use is ever reached, and everything that is there but behaves wrongly.

Standard-library Python."""
import argparse
import bisect
import collections
import concurrent.futures
import gzip
import importlib.machinery
import importlib.util
import json
import os
import pathlib
import re
import struct
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
CLASS, META = "_OBJC_CLASS_$_", "_OBJC_METACLASS_$_"
U32, U64 = struct.Struct("<I"), struct.Struct("<Q")
NEWER = b"\x10\x1a\x1b"          # 16, 26 and 27: bitten says it is macOS 15
FACTORY = re.compile(r"(shared|default|standard|current|main)[A-Z]\w*$|processInfo$")
LAUNCH = {"applicationWillFinishLaunching:", "applicationDidFinishLaunching:", "awakeFromNib", "load", "initialize"}


def coverage():
    loader = importlib.machinery.SourceFileLoader("library_coverage", str(HERE / "library-coverage.py"))
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
    loader.exec_module(module)
    return module


def uleb(d, at):
    value = shift = 0
    while True:
        b = d[at]
        at += 1
        value |= (b & 0x7F) << shift
        shift += 7
        if b < 0x80:
            return value, at


def text(d, at):
    return d[at:d.index(b"\0", at)].decode("utf-8", "replace")


def x86_slice(path):
    """The x86-64 image inside path, or None."""
    d = pathlib.Path(path).read_bytes()
    magic = d[:4]
    if magic in (b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"):
        wide = magic[3] == 0xBF
        for i in range(struct.unpack_from(">I", d, 4)[0]):
            if wide:
                cpu, _, at, size = struct.unpack_from(">IIQQ", d, 8 + 32 * i)
            else:
                cpu, _, at, size = struct.unpack_from(">IIII", d, 8 + 20 * i)
            if cpu == 0x01000007:
                return d[at:at + size]
        return None
    return d if magic == b"\xcf\xfa\xed\xfe" and U32.unpack_from(d, 4)[0] == 0x01000007 else None


class Image:
    """The load commands of one image, its imports and its pointers."""

    def __init__(self, d):
        self.d, self.segments, self.sections, self.libraries = d, [], [], []
        self.entry = self.chained = self.binds = self.starts = None
        self.symtab = self.dysymtab = None
        self.kind = U32.unpack_from(d, 12)[0]
        info = []
        at = 32
        end = at + U32.unpack_from(d, 20)[0]
        for _ in range(U32.unpack_from(d, 16)[0]):
            command, size = struct.unpack_from("<II", d, at)
            if size < 8 or at + size > end:
                raise ValueError(f"load command of size {size} at {at}")
            kind = command & 0x7FFFFFFF
            if kind == 0x19:
                va, vs, fo, fs = struct.unpack_from("<QQQQ", d, at + 24)
                self.segments.append((va, vs, fo, fs))
                for i in range(U32.unpack_from(d, at + 64)[0]):
                    s = at + 72 + 80 * i
                    addr, sz, off = struct.unpack_from("<QQI", d, s + 32)
                    flags, r1, r2 = struct.unpack_from("<III", d, s + 64)
                    self.sections.append((d[s:s + 16].split(b"\0")[0].decode(), addr, sz, off, flags, r1, r2))
            elif kind in (0xC, 0x18, 0x1F, 0x20, 0x23):
                self.libraries.append((text(d, at + U32.unpack_from(d, at + 8)[0]), kind == 0x18))
            elif kind == 0x2:
                self.symtab = struct.unpack_from("<IIII", d, at + 8)
            elif kind == 0xB:
                self.dysymtab = struct.unpack_from("<18I", d, at + 8)
            elif kind == 0x22:
                info = struct.unpack_from("<10I", d, at + 8)
            elif kind == 0x34:
                self.chained = U32.unpack_from(d, at + 8)[0]
            elif kind == 0x26:
                self.starts = struct.unpack_from("<II", d, at + 8)
            elif kind == 0x28:
                self.entry = U64.unpack_from(d, at + 8)[0]
            at += size
        self.base = next((va for va, _, fo, fs in self.segments if fo == 0 and fs), 0)
        if self.chained is not None:
            self._chained_imports()
        else:
            self.binds, self.bound = {}, set()
            if info:
                for off, size in (info[2:4], info[6:8]):
                    self._bind_opcodes(off, off + size)

    def offset(self, va):
        for v, _, fo, fs in self.segments:
            if v <= va < v + fs:
                return fo + va - v
        return None

    def section(self, name):
        return [s for s in self.sections if s[0] == name]

    def _chained_imports(self):
        d, h = self.d, self.chained
        _, starts, imports, symbols, count, form, _ = struct.unpack_from("<7I", d, h)
        self.names, self.bound = [], set()
        step = {1: 4, 2: 8, 3: 16}[form]
        for i in range(count):
            raw = U32.unpack_from(d, h + imports + step * i)[0] if form < 3 else U64.unpack_from(d, h + imports + 16 * i)[0]
            bits = 8 if form < 3 else 16
            self.names.append(text(d, h + symbols + (raw >> 9 if form < 3 else raw >> 32)))
            self.bound.add((self.names[-1], raw & (1 << bits) - 1, bool(raw >> bits & 1)))
        self.relative = True
        for i in range(U32.unpack_from(d, h + starts)[0]):
            at = U32.unpack_from(d, h + starts + 4 + 4 * i)[0]
            if at:
                self.relative = struct.unpack_from("<H", d, h + starts + at + 6)[0] == 6

    def _bind_opcodes(self, at, end):
        d, symbol, va, library, weak = self.d, "", 0, 0, False
        first = last = 0
        while at < end:
            op, low = d[at] & 0xF0, d[at] & 0x0F
            at += 1
            if op == 0x10:
                library = low
            elif op == 0x20:
                library, at = uleb(d, at)
            elif op == 0x30:
                library = 0
            elif op == 0x40:
                symbol, weak = text(d, at), bool(low & 1)
                at = d.index(b"\0", at) + 1
            elif op == 0x60:
                _, at = uleb(d, at)
            elif op == 0x70:
                delta, at = uleb(d, at)
                first, last = self.segments[low][0], sum(self.segments[low][:2])
                va = first + delta
            elif op == 0x80:
                delta, at = uleb(d, at)
                va = va + delta & 0xFFFFFFFFFFFFFFFF
            elif op in (0x90, 0xA0, 0xB0, 0xC0):
                times = skip = 0
                if op == 0xC0:
                    times, at = uleb(d, at)
                    skip, at = uleb(d, at)
                elif op == 0xA0:
                    skip, at = uleb(d, at)
                elif op == 0xB0:
                    skip = low * 8
                self.bound.add((symbol, library, weak))
                for _ in range(times if op == 0xC0 else 1):
                    if not first <= va < last:
                        raise ValueError(f"a bind outside its segment, at {va:#x}")
                    self.binds[va] = symbol
                    va = va + 8 + skip & 0xFFFFFFFFFFFFFFFF

    def pointer(self, va):
        """What the pointer at va holds once loaded: an address, a name, or None."""
        if self.binds and va in self.binds:
            return self.binds[va]
        at = self.offset(va)
        if at is None or at + 8 > len(self.d):
            return None
        v = U64.unpack_from(self.d, at)[0]
        if self.chained is None:
            return v or None
        if v >> 63:
            return self.names[v & 0xFFFFFF] if v & 0xFFFFFF < len(self.names) else None
        v &= 0xFFFFFFFFF
        return (v + self.base if self.relative else v) or None

    def string(self, va):
        at = self.offset(va) if isinstance(va, int) else None
        return text(self.d, at) if at is not None else None

    def symbols(self):
        """(name, library path or None, weak) for each import, and the names it defines.
        What the loader binds comes first: programs are often shipped with the
        Swift names stripped from the symbol table."""
        found, defined = {}, set()

        def add(name, ordinal, weak):
            library = self.libraries[ordinal - 1][0] if 0 < ordinal <= len(self.libraries) else None
            if name not in found or library and not found[name][0]:
                found[name] = (library, weak)
        for one in self.bound:
            add(*one)
        if not self.symtab or not self.dysymtab:
            return [(n, *v) for n, v in found.items()], defined
        d, (at, count, strings, _) = self.d, self.symtab
        first, many = self.dysymtab[4:6]
        for i in range(first, min(first + many, count)):
            name, kind, _, desc, _ = struct.unpack_from("<IBBHQ", d, at + 16 * i)
            if kind & 0x0E or not kind & 1:
                continue
            add(text(d, strings + name), desc >> 8, bool(desc & 0x40))
        first, many = self.dysymtab[2:4]
        for i in range(first, min(first + many, count)):
            defined.add(text(d, strings + U32.unpack_from(d, at + 16 * i)[0]))
        return [(n, *v) for n, v in found.items()], defined

    def stubs(self):
        """Address of each call stub -> the import it calls."""
        out = {}
        for _, addr, size, off, flags, _, each in self.sections:
            if flags & 0xFF == 8 and each:
                for k in range(0, size, each):
                    if self.d[off + k:off + k + 2] == b"\xff\x25":      # jmp *slot(%rip)
                        name = self.pointer(addr + k + 6 + struct.unpack_from("<i", self.d, off + k + 2)[0])
                        if isinstance(name, str):
                            out[addr + k] = name
        return out

    def functions(self):
        if not self.starts:
            return []
        at, end, va, out = self.starts[0], sum(self.starts), self.base, []
        while at < end and self.d[at]:
            delta, at = uleb(self.d, at)
            va += delta
            out.append(va)
        return out


class ObjC:
    """The classes, categories and protocols an image defines."""

    def __init__(self, image):
        self.i = image
        self.methods = collections.defaultdict(list)       # selector -> implementations
        self.declared, self.properties = set(), set()
        self.launch = []
        for va in self.pointers("__objc_classlist") + self.pointers("__objc_nlclslist"):
            self.a_class(va, True)
        for va in self.pointers("__objc_catlist") + self.pointers("__objc_catlist2") + self.pointers("__objc_nlcatlist"):
            for k in (2, 3):
                self.a_list(image.pointer(va + 8 * k))
            self.a_properties(image.pointer(va + 40))
        for va in self.pointers("__objc_protolist"):
            for k in range(3, 7):
                self.a_list(image.pointer(va + 8 * k), False)
            self.a_properties(image.pointer(va + 56))

    def pointers(self, name):
        found = []
        for _, addr, size, *_ in self.i.section(name):
            found += [p for p in (self.i.pointer(addr + k) for k in range(0, size, 8)) if isinstance(p, int)]
        return found

    def a_class(self, va, meta):
        data = self.i.pointer(va + 32)
        if isinstance(data, int):
            data &= ~7
            self.a_list(self.i.pointer(data + 32))
            self.a_properties(self.i.pointer(data + 64))
        isa = self.i.pointer(va)
        if meta and isinstance(isa, int):
            self.a_class(isa, False)

    def a_list(self, va, implemented=True):
        at = self.i.offset(va) if isinstance(va, int) else None
        if at is None:
            return
        head, count = struct.unpack_from("<II", self.i.d, at)
        if count > 100000:
            return
        for k in range(count):
            if head & 0x80000000:
                name = va + 8 + 12 * k
                body = name + 8
                where = name + struct.unpack_from("<i", self.i.d, at + 8 + 12 * k)[0]
                selector = self.i.string(where if head & 0x40000000 else self.i.pointer(where))
                body += struct.unpack_from("<i", self.i.d, at + 16 + 12 * k)[0]
            else:
                selector = self.i.string(self.i.pointer(va + 8 + 24 * k))
                body = self.i.pointer(va + 24 + 24 * k)
            if not selector:
                continue
            if implemented:
                self.methods[selector].append(body)
            else:
                self.declared.add(selector)

    def a_properties(self, va):
        at = self.i.offset(va) if isinstance(va, int) else None
        if at is None:
            return
        size, count = struct.unpack_from("<II", self.i.d, at)
        if size != 16 or count > 100000:
            return
        for k in range(count):
            name = self.i.string(self.i.pointer(va + 8 + 16 * k))
            kind = self.i.string(self.i.pointer(va + 16 + 16 * k)) or ""
            if name:
                get = re.search(r",G([^,]+)", kind)
                put = re.search(r",S([^,]+)", kind)
                self.properties |= {get[1] if get else name, put[1] if put else f"set{name[:1].upper()}{name[1:]}:"}


LOAD = re.compile(rb"[\x48\x4c][\x8b\x8d][\x05\x0d\x15\x1d\x25\x2d\x35\x3d]|\x48\x83\x3d|[\xe8\xe9]|\xff[\x15\x25]|\xff[\xd0-\xd7]", re.S)
A_JUMP = rb"\xeb.|\xe9.{3}[\0\xff]"                      # after one, what a register holds is not known
TO_RDI = re.compile(rb"[\x48\x4c]\x89[\xc7\xcf\xd7\xdf\xe7\xef\xf7]|[\x48\x49][\x8b\x8d][\x38-\x3c\x3e\x3f\x78-\x7f\xb8-\xbf]|"
                    rb"\x48\x8d\x3d|\x31\xff|" + A_JUMP, re.S)
TO_RSI = re.compile(rb"[\x48\x4c]\x89[\xc6\xce\xd6\xde\xe6\xee\xfe]|[\x48\x49][\x8b\x8d][\x30-\x34\x36\x37\x70-\x77\xb0-\xb7]|"
                    rb"\x48\x8d\x35|\x31\xf6|" + A_JUMP, re.S)
C_TEST = re.compile(rb"\xbf\x01\0\0\0.{0,8}?\xbe([" + re.escape(NEWER) + rb"])\0\0\0|\xbe([" + re.escape(NEWER) +
                    rb"])\0\0\0.{0,8}?\xbf\x01\0\0\0", re.S)
SWIFT_TEST = re.compile(rb"\xbf[\x1a\x1b]\0\0\0.{0,10}?(?:\x31\xf6|\x31\xd2|\xbe.\0\0\0).{0,10}?\xe8", re.S)
JUMP = re.compile(rb"[\x74\x75](.)|\x0f[\x84\x85](.{4})", re.S)
RDI, RSI, RDX = b"\x8b\x3d\x48", b"\x8b\x35\x48", b"\x8b\x15\x48"      # a load into it: opcode, register, prefix
ALLOC = {"_objc_alloc", "_objc_allocWithZone", "_swift_allocWithZone"}
SAME = {"_objc_opt_self", "_swift_getInitializedObjCClass", "_objc_opt_class", "_objc_retain", "_swift_retain",
        "_objc_retainAutoreleasedReturnValue", "_objc_unsafeClaimAutoreleasedReturnValue",
        "_objc_claimAutoreleasedReturnValue"}


class Code:
    """Where an image uses its selectors, classes and imports."""

    def __init__(self, image, objc):
        self.uses = collections.defaultdict(list)            # name -> [(function, asked or newer)]
        self.sent, self.typed = set(), collections.defaultdict(set)
        i, d = image, image.d
        self.sections = []
        slots = {}
        for name, addr, size, _, flags, *_ in i.sections:
            if name == "__objc_selrefs":
                for k in range(addr, addr + size, 8):
                    s = i.string(i.pointer(k))
                    if s:
                        slots[k] = ("sel", s)
            elif name in ("__objc_classrefs", "__objc_superrefs", "__got", "__auth_got", "__la_symbol_ptr"):
                for k in range(addr, addr + size, 8):
                    p = i.pointer(k)
                    if isinstance(p, str):
                        slots[k] = ("class", p[len(CLASS):]) if p.startswith(CLASS) else ("name", p)
        self.selectors = {v for k, v in slots.values() if k == "sel"}
        calls = i.stubs()
        starts = i.functions()
        known = set(starts)
        edges, self.reached = collections.defaultdict(set), set()
        newer = collections.defaultdict(list)
        per = collections.defaultdict(list)
        want_edges = len(d) < 120_000_000
        for _, addr, size, off, flags, *_ in i.sections:
            if not flags & 0x80000000 or flags & 0xFF == 8 or not size:
                continue
            body = d[off:off + size]
            self.sections.append((addr, body))
            for test in (C_TEST, SWIFT_TEST):
                for m in test.finditer(body):
                    jump = JUMP.search(body, m.end(), m.end() + 40)
                    if jump:
                        after = jump.end()
                        far = int.from_bytes(jump[1] or jump[2], "little", signed=True)
                        span = (after, after + far) if jump[0][-1 - len(jump[1] or jump[2])] in b"\x74\x84" else \
                            (after + far, after + far + 512)
                        newer[self.owner(starts, addr + m.start())].append((addr + span[0], addr + span[1]))
            for m in LOAD.finditer(body):
                at, n = m.start(), m.end()
                if body[at] == 0xFF and body[at + 1] >= 0xD0:
                    per[self.owner(starts, addr + at)].append((addr + at, "call", ""))
                    continue
                if n + 4 > size:
                    continue
                target = addr + n + 4 + int.from_bytes(body[n:n + 4], "little", signed=True)
                first = body[at]
                if first in (0xE8, 0xE9):
                    if target in calls:
                        per[self.owner(starts, addr + at)].append((addr + at, "call", calls[target]))
                    elif want_edges and target in known:
                        f = self.owner(starts, addr + at)
                        edges[f].add(target)
                        per[f].append((addr + at, "call", ""))
                    continue
                if n - at == 3 and first == 0x48 and body[at + 1] == 0x83:
                    target += 1
                    register = "test"
                elif first == 0xFF:
                    register = "call"
                else:
                    register = body[at + 1:at + 3] + bytes([first])
                    if body[at + 1] == 0x8D:
                        if want_edges and target in known:
                            edges[self.owner(starts, addr + at)].add(target)
                        continue
                slot = slots.get(target)
                if slot:
                    per[self.owner(starts, addr + at)].append((addr + at, register, slot))
        for f, events in per.items():
            self.a_function(f, events, newer.get(f, ()))
        self.reach(i, objc, edges, per)

    @staticmethod
    def owner(starts, va):
        at = bisect.bisect_right(starts, va) - 1
        return starts[at] if at >= 0 else 0

    def moves(self, start, end, change=TO_RDI):
        """The last change of a register between two addresses: where, and whether it was rax copied to rdi."""
        for addr, body in self.sections:
            if addr <= start < addr + len(body):
                last = None
                for last in change.finditer(body, start - addr, end - addr):
                    pass
                if last:
                    return addr + last.start(), last[0] == b"\x48\x89\xc7"
        return 0, False

    @staticmethod
    def asked(events):
        """The selectors passed to respondsToSelector: in one function."""
        found, held = set(), None
        if not any(s == ("sel", "respondsToSelector:") for *_, s in events):
            return found
        ask = None                                           # the register it is kept in, or None for %rsi
        for _, register, slot in events:
            if isinstance(slot, tuple) and slot[0] == "sel":
                if slot[1] == "respondsToSelector:":
                    ask = register
                    if register == RSI and held:
                        found.add(held)
                elif register != RSI:
                    held = slot[1]
                    if ask not in (None, RSI) and register == RDX:
                        found.add(held)
        return found

    def passed(self, at, register):
        """Whether a selector loaded into another register is copied to %rsi later on."""
        number = register[1] >> 3 & 7
        copy = bytes([0x48 | register[2] & 4, 0x89, 0xC6 | number << 3])
        for addr, body in self.sections:
            if addr <= at < addr + len(body):
                return body.find(copy, at - addr, at - addr + 2048) >= 0
        return False

    def a_function(self, f, events, newer):
        """Goes from call to call: which class or selector the arguments of each were loaded from."""
        tested = {s[1] for _, r, s in events if r == "test"}
        asked = self.asked(events)
        result = cls = selector = None                       # result: (class, + or - or a) that the last call gave
        since = f
        for at, register, slot in events:
            late = any(a <= at < b for a, b in newer)
            if register != "call" or isinstance(slot, tuple) and slot[1] == "_objc_msgSend":
                kind, name = slot
                if kind != "sel":
                    self.uses[CLASS + name if kind == "class" else name].append((f, late or name in tested))
                    if kind == "class" and register == RDI:
                        cls = (name, at)
                else:
                    self.uses[":" + name].append((f, late or name in asked))
                    if register == RSI:
                        selector = (name, at)
                    if register == RSI or name not in self.sent and register != "test" and self.passed(at, register):
                        self.sent.add(name)
                if register != "call":
                    continue
            called = slot[1] if isinstance(slot, tuple) else slot
            if called and called != "_objc_msgSend":
                self.uses[called].append((f, late or called in tested))
            to = None
            if cls or result:
                moved, rax = self.moves(since, at)
                if cls and cls[1] > moved:
                    to = (cls[0], "+")
                elif moved and rax:
                    to = result
            result = None
            if to:
                if called in ALLOC:
                    result = (to[0], "a")
                elif called in SAME:
                    result = to
                elif selector and called in ("", "_objc_msgSend") and not self.moves(selector[1] + 7, at, TO_RSI)[0]:
                    selector = selector[0]
                    if to[1] != "a" or selector.startswith("init"):
                        self.typed[to[0], "+" if to[1] == "+" else "-", selector].add((f, late or selector in asked))
                    if selector in ("alloc", "allocWithZone:"):
                        result = (to[0], "a")
                    elif to[1] == "+" and FACTORY.match(selector):
                        result = (to[0], "-")
            cls, selector, since = None, None, at

    def reach(self, image, objc, edges, per):
        todo = [image.base + image.entry] if image.entry else []
        for selector in LAUNCH:
            todo += [m for m in objc.methods.get(selector, []) if isinstance(m, int)]
        for name, addr, size, *_ in image.sections:
            if name == "__mod_init_func":
                todo += [p for p in (image.pointer(k) for k in range(addr, addr + size, 8)) if isinstance(p, int)]
            elif name == "__init_offsets":
                at = image.offset(addr)
                todo += [image.base + U32.unpack_from(image.d, at + k)[0] for k in range(0, size, 4)]
        while todo:
            f = todo.pop()
            if f in self.reached:
                continue
            self.reached.add(f)
            todo += edges.get(f, ())
            for _, register, slot in per.get(f, ()):
                if isinstance(slot, tuple) and slot[0] == "sel":
                    own = objc.methods.get(slot[1], ())
                    if len(own) == 1 and isinstance(own[0], int):
                        todo += own


def mentions(image):
    """The last part of each string that could be a file name: how a small starter names the library it loads."""
    found = set()
    for _, _, size, off, *_ in image.section("__cstring"):
        found |= {t.rsplit(b"/", 1)[-1].decode() for t in image.d[off:off + size].split(b"\0") if len(t) < 200 and t.isascii()}
    return found


BY_NAME = re.compile(rb"(?<![\w:])(?:[a-z_]\w*:(?:\w+:)*)(?=\0)")


def named(image, imports):
    """Strings shaped like foo:bar: in a program that makes its selectors from strings, as Rust and Go do."""
    if not {"_sel_registerName", "_sel_getUid"} & {name for name, *_ in imports}:
        return set()
    found = set()
    for name, _, size, off, *_ in image.sections:
        if name in ("__const", "__cstring", "__rodata", "__literals"):
            found |= {m.decode() for m in BY_NAME.findall(image.d[off:off + size])
                      if len(m) > 9 and re.search(rb"[a-z][A-Z]", m)}
    return found


def read(path):
    """Everything one file asks for and defines, or None."""
    d = x86_slice(path)
    if d is None:
        return None
    image = Image(d)
    objc = ObjC(image)
    code = Code(image, objc)
    imports, _ = image.symbols()

    def how(name):
        uses = code.uses.get(name, ())
        return [bool(uses) and all(apart for _, apart in uses), any(f in code.reached for f, _ in uses)]
    return {
        "libraries": image.libraries, "mentions": mentions(image) if len(d) < 1 << 24 else set(), "main": image.kind == 2, 
        "imports": [(n, l, w, *how(n if not n.startswith(META) else CLASS + n[len(META):])) for n, l, w in imports],
        "named": named(image, imports), "methods": set(objc.methods), "declared": objc.declared | objc.properties,
        "sent": [(s, s in code.sent, *how(":" + s)) for s in code.selectors],
        "typed": [(*k, all(a for _, a in v), any(f in code.reached for f, _ in v)) for k, v in code.typed.items()],
    }


HOLLOW = re.compile(r"^[\w ]*?[\w*]+[ *]+(\w+)\([^;{}]*\)\s*\{((?:\s*(?:\(void\)\s*\w+|dx_log\([^;]*\)|DX_TRACE\([^;]*\));)*)"
                    r"\s*(?:return\s*(\(?-?\w+\)?-?\w*)?;)?\s*\}", re.M)


def hollow(source):
    """Functions of bitten whose whole body is one fixed answer: symbol -> that answer."""
    found = {}
    for path in sorted(pathlib.Path(source).rglob("*.c")):
        code = re.sub(r"/\*.*?\*/|//[^\n]*", "", path.read_text(errors="replace"), flags=re.S)
        bodies = {m[1]: m[3] or "nothing" for m in HOLLOW.finditer(code)
                  if not m[3] or not re.fullmatch(r"[a-z_]+", m[3]) or m[3] in ("true", "false")}
        for symbol, target in re.findall(r'DX_EXPORT\("(\w+)",\s*(\w+)\)', code):
            if target in bodies:
                found[symbol] = bodies[target]
        for name in re.findall(r"DX_FN\((\w+)\)", code):
            if "d_" + name in bodies:
                found["_" + name] = bodies["d_" + name]
    return found


class Bitten:
    """What a build of bitten defines."""

    def __init__(self, mrun):
        self.mrun, self.tool = mrun, coverage()
        self.symbols = set(self.tool.output(mrun, "--list-exports").split()) | self.tool.LOADER
        for path in self.tool.machos(pathlib.Path(mrun).resolve().parent / "root"):
            self.symbols |= Image(x86_slice(path)).symbols()[1]
        self.hollow = hollow(HERE.parent / "src")
        self.classes, self.protocols, now = {}, set(), None
        for line in self.tool.output(mrun, "--list-objc").splitlines():
            if line.startswith("class "):
                _, name, parent = line.split(" ")
                now = self.classes[name] = (parent, set())
            elif line.startswith("protocol "):
                now = None
            elif line[:1] in "+-":
                now[1].add(line) if now else self.protocols.add(line[1:])
        if not self.classes:
            sys.exit(f"app-scan: {mrun} --list-objc printed nothing")
        self.selectors = {m[1:] for _, own in self.classes.values() for m in own}

    def responds(self, cls, how, selector):
        while cls in self.classes:
            parent, own = self.classes[cls]
            if how + selector in own:
                return True
            cls = parent
        return how == "+" and "-" + selector in self.classes["NSObject"][1]


def program(root):
    """The main program of the first .app at the top of root, or None."""
    import plistlib
    for folder, inside, _ in os.walk(root):
        apps = sorted(n for n in inside if n.endswith(".app"))
        if str(folder).endswith(".app"):
            apps, folder = [os.path.basename(folder)], os.path.dirname(folder)
        for app in apps:
            contents = pathlib.Path(folder, app, "Contents")
            try:
                name = plistlib.loads((contents / "Info.plist").read_bytes()).get("CFBundleExecutable")
            except (OSError, ValueError, AttributeError, plistlib.InvalidFileException):
                name = None
            if not isinstance(name, str) or "/" in name or name in ("", ".", ".."):
                name = None
            found = [contents / "MacOS" / name] if name else sorted((contents / "MacOS").glob("*"))
            if found and found[0].is_file():
                return found[0].resolve()
        if apps:
            return None
    return None


def system(library):
    return library and (library.startswith(("/usr/lib/", "/System/Library/")) or
                        re.fullmatch(r"@rpath/libswift\w+\.dylib", library))


def merge(table, key, flags, file):
    """Weak, asked and newer hold only if they hold in every file; launch and start if in any."""
    old = table.setdefault(key, [True, True, False, False, []])
    table[key] = [old[0] and bool(flags[0]), old[1] and bool(flags[1]), old[2] or flags[2], old[3] or flags[3],
                  sorted({*old[4], file})]


def facts(root, tool, jobs):
    """All a comparison needs to know about the program under root, whatever bitten can do."""
    root = pathlib.Path(root)
    main = program(root)
    files, failed = {}, []
    with concurrent.futures.ProcessPoolExecutor(jobs) as pool:
        waiting = {pool.submit(read, p): p for p in sorted(tool.machos(root))}
        for done in concurrent.futures.as_completed(waiting):
            try:
                found = done.result()
            except (struct.error, ValueError, IndexError, KeyError) as error:
                failed.append(f"{waiting[done].relative_to(root)}: {error!r}")
                continue
            if found:
                files[waiting[done].resolve()] = found
    names = collections.defaultdict(list)
    for p in files:
        names[p.name].append(p)
    launch, todo = set(), [main] if main in files else []
    while todo:
        p = todo.pop()
        if p not in launch:
            launch.add(p)
            for library, _ in files[p]["libraries"]:
                if not library.startswith(("/usr/lib/", "/System/")):
                    todo += names.get(library.rsplit("/", 1)[-1], [])[:1]
            for name in files[p]["mentions"] & names.keys():
                todo += [q for q in names[name] if not files[q]["main"]][:1]
    return {"main": str(main.relative_to(root.resolve())) if main else None, "failed": failed,
            "methods": sorted(set().union(*(f["methods"] for f in files.values()))),
            "declared": sorted(set().union(*(f["declared"] for f in files.values()))),
            "files": [{"name": p.name, "launch": p in launch, "sent": f["sent"], "typed": f["typed"], "named": sorted(f["named"]),
                       "imports": [(n, tool.library_name(l), *how) for n, l, *how in f["imports"] if system(l)]}
                      for p, f in sorted(files.items())]}


def compare(known, bitten):
    """What bitten lacks of the facts about one program."""
    methods, declared = set(known["methods"]), {*known["declared"], *bitten.protocols}
    wanted = {(library, name) for f in known["files"] for name, library, *_ in f["imports"]}
    host = bitten.tool.host_symbols(bitten.mrun, wanted)
    imports, selectors, typed, by_name = {}, {}, {}, {}
    for f in known["files"]:
        file, launch = f["name"], f["launch"]
        for name, library, weak, apart, start in f["imports"]:
            if name not in bitten.symbols and not name.startswith("__swift_FORCE_LOAD_$") and (library, name) not in host:
                name = name.replace(META, CLASS, 1) if name.startswith(META) else name
                merge(imports, f"{library}\t{name}", (weak, apart, launch, start and launch), file)
        for selector, sent, apart, start in f["sent"]:
            if selector not in bitten.selectors and selector not in methods:
                merge(selectors, selector, (selector in declared or not sent, apart, launch, start and launch), file)
        for selector in f["named"]:
            if selector not in bitten.selectors and selector not in methods and selector not in declared:
                merge(by_name, selector, (False, False, launch, False), file)
        for cls, how, selector, apart, start in f["typed"]:
            if cls in bitten.classes and selector not in methods and not bitten.responds(cls, how, selector):
                merge(typed, f"{how}[{cls} {selector}]", (False, apart, launch, start and launch), file)
    return {"main": known["main"], "failed": known["failed"], "files": len(known["files"]),
            "columns": ["weak (selectors: only declared or named)", "asked or newer", "launch", "start", "files"],
            "wanted": len(wanted), "sent": len({s for f in known["files"] for s, *_ in f["sent"]}),
            "hollow": {n: bitten.hollow[n] for _, n in sorted(wanted) if n in bitten.hollow},
            "imports": imports, "selectors": selectors, "typed": typed, "named": by_name}


def rank(paths):
    programs = [json.loads(pathlib.Path(p).read_text()) for p in paths]
    count = collections.Counter(name for found in programs for name in found["hollow"].items())
    print("# hollow: programs, function of bitten, its one answer")
    for (name, answer), n in sorted(count.items(), key=lambda kv: (-kv[1], kv[0])):
        print(n, name, answer, sep="\t")
    for what in ("imports", "selectors", "typed", "named"):
        count = collections.defaultdict(lambda: [0, 0, 0, 0])
        for found in programs:
            for name, (weak, apart, launch, start, _) in found[what].items():
                c = count[name]
                c[0] += 1
                c[1] += not weak and not apart
                c[2] += launch and not weak and not apart
                c[3] += start and not weak and not apart
        print(f"# {what}: programs, plainly used, in files loaded at launch, reached from the start")
        for name, c in sorted(count.items(), key=lambda kv: ([-n for n in kv[1][1::-1]], kv[0])):
            print(*c, name, sep="\t")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="what", required=True)
    s = sub.add_parser("scan")
    s.add_argument("source", type=pathlib.Path)
    s.add_argument("--facts", type=pathlib.Path)
    s.add_argument("--mrun", default=HERE.parent / "build" / "mrun", type=pathlib.Path)
    s.add_argument("--out", type=pathlib.Path)
    s.add_argument("--jobs", type=int)
    r = sub.add_parser("rank")
    r.add_argument("files", nargs="+")
    o = p.parse_args()
    if o.what == "rank":
        return rank(o.files)
    if o.source.is_dir():
        known = facts(o.source, coverage(), o.jobs)
        if o.facts:
            o.facts.write_bytes(gzip.compress(json.dumps(known).encode()))
    else:
        known = json.loads(gzip.decompress(o.source.read_bytes()))
    found = json.dumps(compare(known, Bitten(o.mrun)), indent=0, sort_keys=True)
    if o.out:
        o.out.write_text(found)
    else:
        print(found)


if __name__ == "__main__":
    main()
