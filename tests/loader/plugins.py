#!/usr/bin/env python3
"""An application with plug-ins, laid out as on a Mac: bundles that NSBundle
loads, types that Info.plist declares, and two QuickLook generators whose
factories have the same name (tests/loader/plugins)."""
import os
import plistlib
import shlex
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
GENERATOR = "5E2D9680-5022-40FA-B806-43349622E5B9"
FRAMEWORKS = ["Foundation", "AppKit", "QuickLook", "QuickLookUI", "QuickLookThumbnailing"]


def main():
    mrun, cc, ld, sdk = Path(sys.argv[1]).resolve(), shlex.split(sys.argv[2]), shlex.split(sys.argv[3]), sys.argv[4]
    root = mrun.parent / "root/System/Library/Frameworks"
    libraries = [next(p for p in (root / f"{f}.framework/Versions").glob(f"*/{f}") if p.is_file()) for f in FRAMEWORKS]

    def build(source, out, *how, dylib=True):
        out.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run([*cc, "-target", "x86_64-apple-macos14", "-O1", "-fobjc-arc", "-fblocks", f"-I{HERE.parent.parent}/sdk/include", "-ffreestanding", "-nostdlibinc",
                        "-fno-stack-protector", "-w", *how, "-c", "-o", f"{out}.o", HERE / "plugins" / source], check=True)
        subprocess.run([*ld, "-arch", "x86_64", "-platform_version", "macos", "14.0", "14.0", *(["-bundle"] if dylib else ["-e", "_main"]),
                        "-L", sdk, "-lSystem", *libraries, "-o", out, f"{out}.o"], check=True)
        os.remove(f"{out}.o")

    def bundle(path, **info):
        (path / "Contents").mkdir(parents=True, exist_ok=True)
        (path / "Contents/Info.plist").write_bytes(plistlib.dumps({"CFBundleExecutable": path.stem, "CFBundleIdentifier": f"org.bitten.test.{path.stem}", **info}))
        return path / "Contents/MacOS" / path.stem

    def type_named(name, *parents, **more):
        return {"UTTypeIdentifier": f"org.bitten.test.{name}", "UTTypeConformsTo": list(parents), "UTTypeDescription": f"Test {name}",
                "UTTypeTagSpecification": {"public.filename-extension": [f"b{name}", "png"], "public.mime-type": f"application/x-b{name}"}, **more}

    def generator(app, name, number, claims, *how):
        factory = f"11111111-2222-3333-4444-5555555555{number}"
        build("generator.m", bundle(app / f"Contents/Library/QuickLook/{name}.qlgenerator", CFPlugInDynamicRegistration="NO",
                                    CFPlugInFactories={factory: "TestGeneratorFactory"}, CFPlugInTypes={GENERATOR: [factory]},
                                    CFBundleDocumentTypes=[{"CFBundleTypeRole": "QLGenerator", "LSItemContentTypes": claims}],
                                    QLThumbnailMinimumSize=17, QLNeedsToBeRunInMainThread=False,
                                    **({} if how else {"UTImportedTypeDeclarations": [type_named("page", "public.data")]})), *how)

    with tempfile.TemporaryDirectory() as folder:
        app = Path(folder).resolve() / "Host.app"
        host = bundle(app, UTExportedTypeDeclarations=[type_named("note", "public.data", UTTypeReferenceURL="http://example.com/note")])
        build("host.m", host, dylib=False)
        build("extra.m", bundle(app / "Contents/PlugIns/Extra.plugin", NSPrincipalClass="ExtraPrincipal"))
        bundle(app / "Contents/PlugIns/Empty.plugin")
        arm = bundle(app / "Contents/PlugIns/Arm.plugin")
        arm.parent.mkdir()
        arm.write_bytes(struct.pack("<8I", 0xfeedfacf, 0x0100000c, 0, 8, 0, 0, 0, 0))
        generator(app, "Red", "01", ["org.bitten.test.note"], "-DRED")
        generator(app, "Blue", "02", ["org.bitten.test.page"])
        out = subprocess.run([mrun, host], capture_output=True, text=True, timeout=120, env={**os.environ, "HOME": folder, "TMPDIR": folder})
        if out.stdout != "ok\n" or out.returncode:
            sys.exit(f"plugins: exit {out.returncode}\n{out.stdout}{out.stderr}")
    print("plugins: ok")


main()
