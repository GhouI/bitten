#!/usr/bin/env python3
"""Generate src/frameworks/objc/protocols_documented.inc: the protocols that
Apple documents, with their methods, so that a program can look them up by
name whether or not bitten's own code uses them.

    tools/gen-protocols.py --docs DIR > src/frameworks/objc/protocols_documented.inc

The names, types and which methods are optional come from the public
documentation, read as tools/api-audit.py reads it. A protocol is found once
its framework is loaded, which the runtime tells by a class of it. Metal's are
left out: a program that finds one takes the feature to be there."""
import argparse
import importlib.util
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("api_audit", ROOT / "tools" / "api-audit.py")
audit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(audit)

FRAMEWORKS = {"foundation": "NSObject", "appkit": "NSApplication", "quartzcore": "CALayer", "webkit": "WKWebView",
              "usernotifications": "UNUserNotificationCenter", "avfoundation": "AVPlayer", "avfaudio": "AVAudioPlayer", "avkit": "AVPlayerView",
              "corelocation": "CLLocationManager", "quicklookui": "QLPreviewPanel", "metalkit": "MTKView", "storekit": "SKPaymentQueue",
              "contacts": "CNContactStore", "eventkit": "EKEventStore", "multipeerconnectivity": "MCSession", "pdfkit": "PDFView",
              "localauthentication": "LAContext", "findersync": "FIFinderSync"}
POINT, SIZE = "{CGPoint=dd}", "{CGSize=dd}"
RECT = "{CGRect=" + POINT + SIZE + "}"
TIME = "{?=qiIq}"
# type: (encoding, bytes)
TYPES = {
    "void": ("v", 0), "BOOL": ("c", 4), "bool": ("B", 4), "Boolean": ("C", 4), "char": ("c", 4), "unsigned char": ("C", 4), "unichar": ("S", 4), "UniChar": ("S", 4),
    "short": ("s", 4), "int": ("i", 4), "int32_t": ("i", 4), "OSStatus": ("i", 4), "unsigned int": ("I", 4), "uint32_t": ("I", 4), "UInt32": ("I", 4),
    "OSType": ("I", 4), "FourCharCode": ("I", 4), "uint8_t": ("C", 4), "CGWindowLevel": ("i", 4), "CMTimeValue": ("q", 8), "CGGlyph": ("S", 4),
    "long": ("q", 8), "long long": ("q", 8), "int64_t": ("q", 8), "NSInteger": ("q", 8), "CFIndex": ("q", 8), "off_t": ("q", 8),
    "unsigned long": ("Q", 8), "NSUInteger": ("Q", 8), "uint64_t": ("Q", 8), "size_t": ("Q", 8), "unsigned long long": ("Q", 8), "CFOptionFlags": ("Q", 8),
    "float": ("f", 4), "double": ("d", 8), "CGFloat": ("d", 8), "NSTimeInterval": ("d", 8), "CFTimeInterval": ("d", 8), "CLLocationDistance": ("d", 8),
    "CLLocationDegrees": ("d", 8), "SEL": (":", 8), "Class": ("#", 8), "id": ("@", 8), "instancetype": ("@", 8), "IMP": ("^?", 8),
    "NSRect": (RECT, 32), "CGRect": (RECT, 32), "NSPoint": (POINT, 16), "CGPoint": (POINT, 16), "NSSize": (SIZE, 16), "CGSize": (SIZE, 16),
    "NSRange": ("{_NSRange=QQ}", 16), "NSEdgeInsets": ("{NSEdgeInsets=dddd}", 32), "NSDirectionalEdgeInsets": ("{NSDirectionalEdgeInsets=dddd}", 32),
    "CMTime": (TIME, 24), "CMTimeRange": ("{?=" + TIME + TIME + "}", 48), "CGAffineTransform": ("{CGAffineTransform=dddddd}", 48),
    "CLLocationCoordinate2D": ("{CLLocationCoordinate2D=dd}", 16), "NSFastEnumerationState *": ("^{?=Q^@^Q[5Q]}", 8),
    "AVAudio3DPoint": ("{AVAudio3DPoint=fff}", 12), "NSZone *": ("^{_NSZone=}", 8),
    "CVTimeStamp": ("{?=IiqQdq{CVSMPTETime=ssIIIssss}QQ}", 80),
}
STRUCT_OF = {"CGContextRef": "CGContext", "CMSampleBufferRef": "opaqueCMSampleBuffer", "CVPixelBufferRef": "__CVBuffer", "CVImageBufferRef": "__CVBuffer",
             "SecTrustRef": "__SecTrust", "CGEventRef": "__CGEvent", "CFRunLoopRef": "__CFRunLoop"}


class Generator:
    def __init__(self, docs):
        self.docs, self.unknown = docs, {}

    def tokens(self, page, language):
        sections = [page.get("primaryContentSections", [])]
        if language == "occ":
            for variant in page.get("variantOverrides", []):
                if {"interfaceLanguage": "occ"} in variant.get("traits", []):
                    sections += [c["value"] if isinstance(c.get("value"), list) else [c.get("value")] for c in variant["patch"]
                                 if c["path"].startswith("/primaryContentSections")]
        found = []
        for section in sections:
            for part in section:
                for declaration in part.get("declarations", []) if isinstance(part, dict) else []:
                    if language in declaration.get("languages", []):
                        found = declaration["tokens"]
        return found

    def encode(self, text, identifiers):
        """The runtime's encoding of a type as declared, and its size as an argument."""
        text = re.sub(r"\b(const|nullable|nonnull|_Nullable|_Nonnull|__kindof|inout|oneway|_Null_unspecified|__strong|__autoreleasing|unsafe_unretained)\b", "", text)
        while (short := re.sub(r"<[^<>]*>", "", text)) != text:
            text = short
        text = re.sub(r"\s+", " ", text).strip()
        text = re.sub(r"\s*\*", " *", text)
        if "^" in text:
            return "@?", 8
        if text in TYPES:
            return TYPES[text]
        if text.endswith("* *") or text in ("id *", "id[]", "id []"):
            return "^@", 8
        if text.endswith(" *"):
            inner = text[:-2]
            if inner in ("char", "unsigned char", "UInt8"):
                return "*", 8
            if inner in TYPES or inner == "void":
                return "^" + TYPES[inner][0], 8
            kind = identifiers.get(inner, ("", ""))[0]
            if inner[:1].isupper() and ("(cs)" in kind or not kind or "c:objc" in kind):
                return "@", 8
            return "^" + self.encode(inner, identifiers)[0], 8
        if text in STRUCT_OF:
            return "^{" + STRUCT_OF[text] + "=}", 8
        kind, page = identifiers.get(text, ("", ""))
        if page.startswith("doc://"):
            path = "/documentation/" + page.split("/documentation/", 1)[-1].lower()
            declared = "".join(t["text"] for t in self.tokens(self.docs.fetch(path.lstrip("/") + ".json") or {}, "occ"))
            under = re.search(r"(?:enum|NS_ENUM|NS_OPTIONS|NS_ERROR_ENUM)\b[^:(]*:\s*(\w[\w ]*)", declared) or re.search(r"NS_\w+\(\s*(\w+)\s*,", declared)
            if under and under[1].strip() in TYPES:
                return TYPES[under[1].strip()]
            alias = re.search(r"typedef\s+(.*?)\s*\*?\s*" + re.escape(text) + r"\b", declared)
            if alias and "struct" in alias[1]:
                return "^{" + alias[1].replace("struct", "").replace("const", "").strip() + "=}", 8
            if alias and re.search(r"\*\s*" + re.escape(text), declared):
                return "@", 8
            if alias and alias[1].strip() != text:
                return self.encode(alias[1], identifiers)
        if kind.startswith("c:@E@"):
            return "q", 8
        if text.endswith("Ref"):
            return "^{" + text[:-3] + "=}", 8
        self.unknown[text] = self.unknown.get(text, 0) + 1
        return "@", 8

    @staticmethod
    def signature(result, arguments):
        total = 16 + sum(size for _, size in arguments)
        at, text = 16, f"{result[0]}{total}@0:8"
        for encoding, size in arguments:
            text += f"{encoding}{at}"
            at += size
        return text

    def methods(self, name):
        """(kind, optional, selector, types) of a protocol's documented methods."""
        for member, path in sorted(self.docs.kinds["protocol"][name].items()):
            there, text = self.docs.facts(path)
            page = self.docs.fetch(path.lstrip("/") + ".json") if path else None
            if not there or not page or not text:
                continue
            identifiers = {t["text"]: (t.get("preciseIdentifier", ""), t.get("identifier", "")) for t in self.tokens(page, "occ") if t.get("kind") == "typeIdentifier"}
            swift = [t["text"] for t in self.tokens(page, "swift")]
            optional = "optional" in swift or "@optional" in text
            if member[0] != "@":
                declared = re.match(r"\s*[-+]\s*\(((?:[^()]|\([^()]*\)|\((?:[^()]|\([^()]*\))*\))*)\)", text)
                if not declared:
                    continue
                arguments = re.findall(r":\s*\(((?:[^()]|\((?:[^()]|\([^()]*\))*\))*)\)", text[declared.end():])
                if len(arguments) != member.count(":"):
                    print(f"{name} {member}: {text}", file=sys.stderr)
                    continue
                yield member[0], optional, member[1:], self.signature(self.encode(declared[1], identifiers), [self.encode(a, identifiers) for a in arguments])
                continue
            if "@property" not in text:
                continue  # a field of a structure the page goes on to describe
            declared = re.match(r"\s*@property\s*(?:\(([^)]*)\))?\s*(.*?)\s*\b" + re.escape(member[1:]) + r"\s*;?\s*$", text, re.S)
            if not declared:
                print(f"{name} {member}: {text}", file=sys.stderr)
                continue
            attributes = [a.strip() for a in (declared[1] or "").split(",")]
            encoding = self.encode(declared[2], identifiers)
            getter = next((a[7:].strip() for a in attributes if a.startswith("getter=")), member[1:])
            setter = next((a[7:].strip() for a in attributes if a.startswith("setter=")), f"set{member[1:2].upper()}{member[2:]}:")
            kind = "+" if "class" in attributes else "-"
            yield kind, optional, getter, self.signature(encoding, [])
            if "readonly" not in attributes:
                yield kind, optional, setter, self.signature(("v", 0), [encoding])

    def parents(self, name):
        """The protocols it takes in, but for NSObject, which nearly all do."""
        page = self.docs.fetch(self.docs.page_of[name].lstrip("/") + ".json") or {}
        text = "".join(t["text"] for t in self.tokens(page, "occ"))
        listed = re.search(r"@protocol\s+\w+\s*<([^>]*)>", text)
        names = [n.strip() for n in listed[1].split(",")] if listed else []
        if not text:
            for section in page.get("relationshipsSections", []):
                if section.get("type") == "inheritsFrom":
                    names += [page["references"][i]["title"] for i in section["identifiers"] if i in page.get("references", {})]
        return [n for n in names if n != "NSObject"], "NSObject" in names


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--docs", type=pathlib.Path, required=True)
    parser.add_argument("--macos", default="15.0")
    options = parser.parse_args()
    docs = audit.Docs(options.docs, options.macos)
    names = sorted(n for n in docs.kinds["protocol"] if docs.framework[n] in FRAMEWORKS)
    docs.prefetch([docs.page_of[n] for n in names if docs.page_of[n]])
    names = [n for n in names if docs.facts(docs.page_of[n])[0] and re.fullmatch(r"\w+", n)]
    docs.prefetch([p for n in names for p in docs.kinds["protocol"][n].values() if p])
    generator = Generator(docs)
    print("/* Made by tools/gen-protocols.py from Apple's public documentation. */")
    for name in names:
        parents, root = generator.parents(name)
        print(f'PROTOCOL({FRAMEWORKS[docs.framework[name]]}, {name}, "{" ".join((["NSObject"] if root else []) + parents)}",')
        for kind, optional, selector, types in generator.methods(name):
            print(f'    METHOD("{kind}{"?" if optional else "!"}", "{selector}", "{types}")')
        print(")")
    for text, count in sorted(generator.unknown.items(), key=lambda e: -e[1]):
        print(f"taken for an object: {text} ({count})", file=sys.stderr)


main()
