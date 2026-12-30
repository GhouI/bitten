# Loader, runtime and languages

### One registry for native functions
The loader looks in the library an import names, then in a registry keyed by symbol
name alone, then in the other loaded images: programs do import a symbol through
another library's re-export.

### glibc, not raw Linux system calls
glibc gives a tested `malloc`, stdio, resolver, locales and threads. The cost is two
thread pointers: `%fs` for glibc and `%gs` for Darwin code.

### Raw system calls go through syscall user dispatch
Some programs issue Darwin system calls themselves. Rewriting the instructions misses
generated code, seccomp cannot tell the host's calls from the program's, and ptrace is
slow. Syscall user dispatch is made for this and costs nothing otherwise. It needs
Linux 5.11.

### Real directories
`/Applications`, `/Users` and the like exist in the container. Only missing read-only
system files, and `launchctl`, are redirected.

### Swift's standard library is our own, matched by declaration
A Swift symbol name follows from its declaration, so `stdlib/` declares the documented
API again with implementations of our own, and programs bind to it. Layouts of
`@frozen` types follow the ABI, because programs inline against them. The swift.org
compiler for Linux builds it; the image ships the libraries, not the compiler.

### The C++ library is our own, not LLVM's
The owner chose this over building libc++. `frameworks/libcxx` is written by area and
not by the symbols one app misses, in C++, so that the compiler makes the vtables, RTTI
and mangled names.

### The disk-image reader is Python
`dmgx` runs once per container start, waits mostly for the disk, and gets zlib, bz2 and
lzma from the standard library.

### Mistakes not to repeat
- `LC_UNIXTHREAD` does not mean a static program: Go's dynamic ones have it, and expect
  the kernel's first stack layout. Go also walks past `envp`, so Linux's own `argv`
  cannot be handed over.
- `malloc_default_zone()` must be a real zone: SQLite calls through its functions.
- `sysctl` must write the width the caller's buffer has.
- `SOL_LOCAL` is 0, like `IPPROTO_IP`: the socket's family tells them apart.
