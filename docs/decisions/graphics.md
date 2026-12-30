# Graphics

### OpenGL is the host's, through EGL
OpenGL is the same on both systems, so each `gl` call goes to the host's, and only
Apple's parts are ours: CGL, GLU, the `APPLE` extensions and AppKit's classes. Contexts
draw off screen and the frame is copied into the window, which works with both displays
and costs that copy.

### Metal shaders are compiled as C++ by clang
The shading language is C++14 with additions, so `tools/metal/source.py` rewrites only
what C++ lacks. On the processor a shader is an ordinary function, called through
`tools/metal/shader_abi.h`. Its version is part of the cache key: raise `BN_SHADER_ABI`
with every change there.

### For a graphics card, LLVM IR becomes SPIR-V, by our own translator
`tools/metal/translate.py` writes a Vulkan module for each shader, and `air.py` does the
same for compiled libraries (`.metallib`). LLVM's SPIR-V back end and other shader
translators are not used.

- Every call is inlined, so recursion is refused.
- A buffer pointer is a 64-bit address; textures and samplers are places in shared tables.
- What a card cannot do fails by name when the library is compiled. In a `.metallib`,
  the function is left out and named on the error output.

### Metal on a graphics card is the host's Vulkan driver
It is used where a card has Vulkan 1.3 with buffer addresses and texture tables that can
change while in use. Elsewhere our processor renderer draws, also where Vulkan has only
a driver for the processor. `BITTEN_METAL` overrides the choice, and
`BITTEN_METAL_DEBUG=1` says what each device lacks.

- One barrier for all memory stands between passes, because programs leave tracking to
  Metal. All queues share one Vulkan queue.
- A finished frame is read back into memory to be shown. Avoiding that copy is left to do.
- Mesa's lavapipe is enough to test this, but says nothing about a card's speed.

### PDF files are read, drawn and written by our own code
Pages use the same paths, glyphs and images as other drawing. A page drawn into a new
PDF is copied with its objects.

- A damaged file is read by looking for its objects, as most viewers do.
- Writing with a password is refused, because we do not encrypt.
- Not covered: annotations (PDFKit's part), JBIG2, ICC profiles, knockout groups,
  overprint, transfer functions, and Chinese, Japanese and Korean character maps other
  than Unicode and identity ones.
