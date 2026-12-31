#!/usr/bin/env python3
"""A list of function starts (LC_FUNCTION_STARTS) that is damaged: exceptions
still find their handlers. The unwind tables are built from it at the first one."""
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

PAGE = 4096


def damaged(program):
    """Yields copies of the program with a list that is not to be believed."""
    data = bytearray(program)
    at, starts, linkedit = 32, None, None
    for _ in range(struct.unpack_from("<I", data, 16)[0]):
        cmd, size = struct.unpack_from("<II", data, at)
        if cmd == 0x26:
            starts = at + 8
        elif cmd == 0x19 and data[at + 8:at + 18] == b"__LINKEDIT":
            linkedit = at + 24
        at += size
    offset, length = struct.unpack_from("<II", data, starts)

    def with_list(offset, length, base=data):
        copy = bytearray(base)
        struct.pack_into("<II", copy, starts, offset, length)
        return copy

    yield "no list", with_list(offset, 0)
    yield "a list outside the file", with_list(0x7FFFFF00, length)
    yield "a list longer than the file", with_list(offset, 0xFFFFFFF0)
    ones = bytearray(data)
    ones[offset:offset + length] = b"\1" * length
    yield "a start on every byte", ones
    # Up to the last byte of the last page that is mapped, and said to go on.
    vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<4Q", data, linkedit)
    end = (fileoff + filesize + PAGE - 1) // PAGE * PAGE
    past = data[:fileoff + filesize] + bytes(end - fileoff - filesize)
    past[end - 16:] = b"\1" * 16
    struct.pack_into("<4Q", past, linkedit, vmaddr, max(vmsize, end - fileoff), fileoff, end - fileoff)
    yield "a list past the end of its segment", with_list(end - 16, 0xFFFFFFF0, past)


def main():
    mrun = Path(sys.argv[1])
    program = mrun.parent / "tests/cxx/lib_streams"
    with tempfile.TemporaryDirectory() as folder:
        for what, data in damaged(program.read_bytes()):
            path = Path(folder) / "damaged"
            path.write_bytes(data)
            path.chmod(0o755)
            result = subprocess.run([mrun, path], capture_output=True, text=True, timeout=60)
            if result.returncode:
                sys.exit(f"FAIL {what}: status {result.returncode}\n{result.stdout}{result.stderr}")
    print("function starts ok")


if __name__ == "__main__":
    main()
