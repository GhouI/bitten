# Approach

### No virtual machine
macOS in QEMU takes gigabytes of disk and minutes to start, and raises a licence
question. The owner ruled it out: macOS programs run as ordinary Linux processes.

### Our own layer, not Darling
[Darling](https://github.com/darlinghq/darling) would have been the quicker start.
The owner chose a small MIT-licensed implementation of our own, with no Darling code,
headers or binaries. The cost is that each library covers only a part of Apple's: a
window that opens does not mean every view in it works.

### The interfaces are ours, the work behind them may be the host's
Apple's libraries cannot be distributed and are not in a `.dmg`, so bitten implements
their interfaces itself. Behind an interface it may use host facilities: glibc,
libcurl, OpenSSL, fonts, OpenJPEG, Mesa, Vulkan, libX11. It does not call another
compatibility layer. clang, `ld64.lld` and the open-source Swift compiler build it, and
a Metal shader that is not cached needs Python and clang at run time.

### Frameworks are Mach-O libraries
Foundation and everything above it is written in Objective-C and Swift, compiled for
macOS, and loaded like an app's own library. As C functions registered one by one it
would be slow to write and hard to read. What must exist before the first Mach-O image
stays in C: the runtime, CoreFoundation and the bridged classes.

### Our own SDK headers
Tests and frameworks compile against `sdk/include`, not Apple's headers. It declares
only what bitten implements, so what compiles is supported.

### Fail honestly
A missing function is bound to a stub that names it when called. Nothing returns
made-up success, unless `BITTEN_STUBS=zero` asks for it to explore a program.

### Test with real Mach-O programs
Tests run under `mrun`, so each one goes through the loader, the fixups and the ABI. Go
programs are among them because Go's runtime asks much of signals, thread-local storage
and kqueue.
