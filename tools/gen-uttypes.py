#!/usr/bin/env python3
"""The type table and constant names for frameworks/Foundation/UTType.m, from
the Swift library's (frameworks/UniformTypeIdentifiers/swift/UTType.swift)."""
import re
import sys

src = open(sys.argv[1], encoding="utf-8").read()
UPPER = {"url", "rtf", "html", "xml", "json", "yaml", "exe", "png", "jpeg", "tiff", "gif", "heic", "bmp", "ico", "icns",
         "svg", "pdf", "mp3", "wav", "zip", "gzip", "utf", "mp", "mpeg", "osa", "aiff", "css", "php", "rtfd", "heif", "heics", "exr",
         "dng", "jpegxl", "usd", "usdz", "ar", "avi", "midi", "xpc", "bz", "pkcs", "epub", "ahap"}
SPECIAL = {"threeDContent": "UTType3DContent", "m3uPlaylist": "UTTypeM3UPlaylist", "webP": "UTTypeWebP"}


def constant(name):
    if name in SPECIAL:
        return SPECIAL[name]
    m = re.match(r"[a-z]+", name)
    word = m.group(0)
    head = word.upper() if word in UPPER else word[0].upper() + word[1:]
    return "UTType" + head + name[len(word):]


def words(text):
    return " ".join(re.findall(r'"([^"]*)"', text))


entries = re.findall(r'_UTEntry\("([^"]+)", \[([^\]]*)\], \[([^\]]*)\], \[([^\]]*)\], "([^"]*)"\)', src)
types = re.findall(r'static var (\w+): UTType \{ return UTType\(_id: "([^"]+)"\) \}', src)
assert entries and types
print("static const struct { const char *ident, *parents, *exts, *mimes, *name; } ut_table[] = {")
for ident, parents, exts, mimes, name in entries:
    print('    {"%s", "%s", "%s", "%s", "%s"},' % (ident, words(parents), words(exts), words(mimes), name))
print("};")
for name, ident in types:
    print("UTType *%s;" % constant(name))
print("static const struct { UTType *__strong *slot; const char *ident; } ut_constants[] = {")
for name, ident in types:
    print('    {&%s, "%s"},' % (constant(name), ident))
print("};")
