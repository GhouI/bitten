# bitten: Mach-O loader + Darwin compatibility layer for Linux x86-64.
CC      ?= cc
CFLAGS  ?= -O2 -g
CFLAGS  += -std=gnu17 -Wall -Wextra -Wno-unused-parameter -fno-strict-aliasing \
           -fno-omit-frame-pointer -Isrc/include -pthread
LDLIBS  := -lm -ldl -lresolv -lutil
# The Mach-O main executable prefers its linked address (0x100000000), so
# keep the loader itself out of the low 4 GiB+ range: a normal PIE lands high.
LDFLAGS += -pie -rdynamic -pthread

BUILD   ?= build
# EXCLUDE=path/to/file.c leaves a source out (useful while one is in flux).
SRCS := $(filter-out $(EXCLUDE),$(wildcard src/loader/*.c src/libsystem/*.c src/frameworks/*/*.c))
ASMS := $(wildcard src/loader/*.S src/frameworks/*/*.S)
OBJS := $(patsubst src/%.c,$(BUILD)/obj/%.o,$(SRCS)) $(patsubst src/%.S,$(BUILD)/obj/%.o,$(ASMS))

# Frameworks above CoreFoundation are written in Objective-C and built as
# real Mach-O libraries (clang + ld64.lld), then loaded by mrun like any
# other macOS framework. They are built when that toolchain is present.
MACHO_CC  ?= clang
# Debian and Ubuntu keep ld64.lld in a versioned LLVM directory.
MACHO_LD  ?= $(or $(shell command -v ld64.lld 2>/dev/null),$(shell ls /usr/lib/llvm-*/bin/ld64.lld 2>/dev/null | sort -V | tail -n 1),ld64.lld)
HAVE_MACHO := $(and $(shell command -v $(MACHO_CC) 2>/dev/null),$(shell command -v $(MACHO_LD) 2>/dev/null))
FW_ROOT    := $(BUILD)/root
FOUNDATION := $(FW_ROOT)/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation
LIBCXX := $(FW_ROOT)/usr/lib/libc++.1.dylib
FRAMEWORKS := $(if $(HAVE_MACHO),$(FOUNDATION))

all: $(BUILD)/mrun $(BUILD)/libbitten-exec.so $(FRAMEWORKS)

# Loaded into the Linux programs that apps start, so that they can start
# macOS programs.
$(BUILD)/libbitten-exec.so: src/preload/exec.c
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -fPIC -shared -o $@ $< -ldl

$(BUILD)/mrun: $(OBJS)
	$(CC) $(LDFLAGS) -o $@ $(OBJS) $(LDLIBS)

$(BUILD)/obj/%.o: src/%.c $(wildcard src/include/*.h src/frameworks/*/*.h tools/metal/*.h)
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -fPIE -c -o $@ $<

# The concurrency runtime implements functions with the swiftasync calling
# convention (async context in r14, guaranteed tail calls), which only
# clang can emit.
CLANG ?= clang
$(BUILD)/obj/frameworks/concurrency/%.o: src/frameworks/concurrency/%.c $(wildcard src/include/*.h src/frameworks/concurrency/*.h src/frameworks/swift/*.h)
	@mkdir -p $(dir $@)
	$(CLANG) $(CFLAGS) -Wno-unused-function -fPIE -c -o $@ $<

$(BUILD)/obj/%.o: src/%.S $(wildcard src/include/*.h src/frameworks/*/*.h)
	@mkdir -p $(dir $@)
	$(CC) -c -o $@ $<

# ---- tests ---------------------------------------------------------------
# C tests are compiled to real Mach-O with clang + ld64.lld against a stub
# libSystem generated from the symbols bitten implements. No Apple SDK.
TEST_C       := $(filter-out $(EXCLUDE),$(wildcard tests/c/*.c))
TEST_BINS    := $(if $(HAVE_MACHO),$(patsubst tests/c/%.c,$(BUILD)/tests/c/%,$(TEST_C)))
TEST_CXX     := $(filter-out $(EXCLUDE),$(wildcard tests/cxx/*.cpp))
TEST_CXXBINS := $(if $(HAVE_MACHO),$(patsubst tests/cxx/%.cpp,$(BUILD)/tests/cxx/%,$(TEST_CXX)))
$(BUILD)/sdk/libSystem.tbd: $(BUILD)/mrun tools/gen-tbd.sh
	@mkdir -p $(dir $@)
	tools/gen-tbd.sh $(BUILD)/mrun > $@.tmp && (cmp -s $@.tmp $@ && rm -f $@.tmp || mv $@.tmp $@)

# These call the C++ library by symbol name.
CXX_USERS := cxx_% carbon regressions threads
$(BUILD)/tests/c/%: tests/c/%.c tests/include/darwin.h | $(LIBCXX) $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@)
	$(MACHO_CC) -target x86_64-apple-macos11 -O1 -ffreestanding -fno-builtin -fblocks -nostdinc \
	    -Itests/include -fno-stack-protector -c -o $@.o $<
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -e _main \
	    $(if $(filter $(CXX_USERS),$*),$(LIBCXX)) -L$(BUILD)/sdk -lSystem -o $@ $@.o

# Those named lib_* are compiled like the library, on its headers.
cxx_test_flags = $(if $(filter lib_%,$(1)),$(LIBCXX_CFLAGS) -Iframeworks/libcxx,$(or $(CXXOPT_$(1)),-O0))
# Without frame pointers, functions get every kind of unwind encoding.
CXXOPT_exceptions := -O2 -fomit-frame-pointer
$(BUILD)/tests/cxx/%: tests/cxx/%.cpp | $(LIBCXX) $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@)
	$(MACHO_CC) -target x86_64-apple-macos11 -x c++ -std=c++17 $(call cxx_test_flags,$*) -ffreestanding \
	    -fexceptions -fno-stack-protector -c -o $@.o $<
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -e _main \
	    $(LIBCXX) -L$(BUILD)/sdk -lSystem -o $@ $@.o

# ---- C++ standard library ----------------------------------------------------
# Our own, in C++ templates over the ABI that programs are compiled for
# (frameworks/libcxx). Exceptions, RTTI and operator new are not in it: they
# are the loader's, in src/frameworks/cxx.
FRAMEWORKS += $(if $(HAVE_MACHO),$(LIBCXX))
all: $(if $(HAVE_MACHO),$(LIBCXX))
LIBCXX_CFLAGS := -target x86_64-apple-macos11 -x c++ -std=c++20 -O2 -ffreestanding -nostdinc++ -nostdlibinc \
                 -Isdk/include -fno-stack-protector -Drestrict=__restrict -Wall -Wno-unused-parameter \
                 -Wno-undefined-var-template -Wno-unused-private-field
LIBCXX_OBJS := $(patsubst frameworks/libcxx/%.cpp,$(BUILD)/fw/libcxx/%.o,$(wildcard frameworks/libcxx/*.cpp))
$(BUILD)/fw/libcxx/%.o: frameworks/libcxx/%.cpp $(wildcard frameworks/libcxx/*.h sdk/include/*.h)
	@mkdir -p $(dir $@)
	$(MACHO_CC) $(LIBCXX_CFLAGS) -c -o $@ $<
$(LIBCXX): $(LIBCXX_OBJS) | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@)
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -dylib -install_name /usr/lib/libc++.1.dylib \
	    -L$(BUILD)/sdk -lSystem -o $@ $(LIBCXX_OBJS)

# ---- Foundation ------------------------------------------------------------
MACHO_TARGET := -target x86_64-apple-macos11
FW_CFLAGS := $(MACHO_TARGET) -x objective-c -fobjc-arc -fblocks -O2 -ffreestanding -nostdlibinc \
             -Isdk/include -fno-stack-protector -Wall -Wno-unused-parameter \
             -Wno-objc-protocol-method-implementation -Wno-nullability-completeness
# Foundation is built for macOS 14, as Apple builds it for its own release:
# its Swift overlay uses POSIXErrorCode, which moved to the _errno overlay in
# macOS 14 and is hidden from older targets.
FOUNDATION_MACOS := 14.0
FOUNDATION_SRCS := $(wildcard frameworks/Foundation/*.m)
FOUNDATION_OBJS := $(patsubst frameworks/Foundation/%.m,$(BUILD)/fw/Foundation/%.o,$(FOUNDATION_SRCS))
$(BUILD)/fw/Foundation/%.o: frameworks/Foundation/%.m $(wildcard frameworks/Foundation/*.h sdk/include/*/*.h sdk/include/*.h)
	@mkdir -p $(dir $@)
	$(MACHO_CC) $(FW_CFLAGS) -c -o $@ $<
$(BUILD)/fw/Foundation/UTTypeTable.h: frameworks/UniformTypeIdentifiers/swift/UTType.swift tools/gen-uttypes.py
	@mkdir -p $(dir $@)
	python3 tools/gen-uttypes.py $< > $@.tmp && mv $@.tmp $@
$(BUILD)/fw/Foundation/UTType.o: $(BUILD)/fw/Foundation/UTTypeTable.h
$(BUILD)/fw/Foundation/UTType.o: FW_CFLAGS += -I$(BUILD)/fw/Foundation
$(FOUNDATION): $(FOUNDATION_OBJS) | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@)
	$(MACHO_LD) -arch x86_64 -platform_version macos $(FOUNDATION_MACOS) $(FOUNDATION_MACOS) -dylib \
	    -install_name /System/Library/Frameworks/Foundation.framework/Versions/C/Foundation \
	    -L$(BUILD)/sdk -lSystem -o $@ $(FOUNDATION_OBJS) $(FOUNDATION_SWIFT_LINK)

# ---- AppKit ----------------------------------------------------------------
# Objective-C like Foundation. The class skeleton and the exported
# constants are generated from the table in tools/gen-appkit.py (which also
# writes sdk/include/AppKit/AppKitClasses.h); behaviour is hand-written in
# frameworks/AppKit/*.m.
APPKIT := $(FW_ROOT)/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit
FRAMEWORKS += $(if $(HAVE_MACHO),$(APPKIT))
all: $(if $(HAVE_MACHO),$(APPKIT))
APPKIT_SRCS := $(wildcard frameworks/AppKit/*.m)
APPKIT_OBJS := $(patsubst frameworks/AppKit/%.m,$(BUILD)/fw/AppKit/%.o,$(APPKIT_SRCS)) $(BUILD)/fw/AppKit/AppKitClasses.o
sdk/include/AppKit/AppKitClasses.h: tools/gen-appkit.py
	python3 tools/gen-appkit.py header > $@.tmp && mv $@.tmp $@
$(BUILD)/fw/AppKit/AppKitClasses.m: tools/gen-appkit.py
	@mkdir -p $(dir $@)
	python3 tools/gen-appkit.py source > $@.tmp && mv $@.tmp $@
$(BUILD)/fw/AppKit/AppKitClasses.o: $(BUILD)/fw/AppKit/AppKitClasses.m sdk/include/AppKit/AppKitClasses.h $(wildcard sdk/include/AppKit/*.h)
	$(MACHO_CC) $(FW_CFLAGS) -c -o $@ $<
$(BUILD)/fw/AppKit/%.o: frameworks/AppKit/%.m sdk/include/AppKit/AppKitClasses.h $(wildcard frameworks/AppKit/*.h sdk/include/*/*.h sdk/include/*.h)
	@mkdir -p $(dir $@)
	$(MACHO_CC) $(FW_CFLAGS) -c -o $@ $<
$(APPKIT): $(APPKIT_OBJS) $(FOUNDATION) | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@)
	$(MACHO_LD) -arch x86_64 -platform_version macos $(if $(APPKIT_SWIFT_OBJ),$(FOUNDATION_MACOS) $(FOUNDATION_MACOS),11.0 11.0) -dylib \
	    -install_name /System/Library/Frameworks/AppKit.framework/Versions/C/AppKit \
	    -L$(BUILD)/sdk -lSystem $(FOUNDATION) -o $@ $(APPKIT_OBJS) $(APPKIT_SWIFT_LINK)

# ---- UserNotifications -------------------------------------------------------
# Objective-C over Foundation, like AppKit (frameworks/UserNotifications).
USERNOTIFICATIONS := $(FW_ROOT)/System/Library/Frameworks/UserNotifications.framework/Versions/A/UserNotifications
FRAMEWORKS += $(if $(HAVE_MACHO),$(USERNOTIFICATIONS))
all: $(if $(HAVE_MACHO),$(USERNOTIFICATIONS))
UN_OBJS := $(patsubst frameworks/UserNotifications/%.m,$(BUILD)/fw/UserNotifications/%.o,$(wildcard frameworks/UserNotifications/*.m))
$(BUILD)/fw/UserNotifications/%.o: frameworks/UserNotifications/%.m $(wildcard sdk/include/UserNotifications/*.h sdk/include/Foundation/*.h)
	@mkdir -p $(dir $@)
	$(MACHO_CC) $(FW_CFLAGS) -c -o $@ $<
$(USERNOTIFICATIONS): $(UN_OBJS) $(FOUNDATION) | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@)
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -dylib \
	    -install_name /System/Library/Frameworks/UserNotifications.framework/Versions/A/UserNotifications \
	    -L$(BUILD)/sdk -lSystem $(FOUNDATION) -o $@ $(UN_OBJS)

# ---- Metal ---------------------------------------------------------------------
# Objective-C over Foundation (frameworks/Metal), with the renderer in
# src/frameworks/metal.
METAL := $(FW_ROOT)/System/Library/Frameworks/Metal.framework/Versions/A/Metal
FRAMEWORKS += $(if $(HAVE_MACHO),$(METAL))
all: $(if $(HAVE_MACHO),$(METAL))
METAL_OBJS := $(patsubst frameworks/Metal/%.m,$(BUILD)/fw/Metal/%.o,$(wildcard frameworks/Metal/*.m))
$(BUILD)/fw/Metal/%.o: frameworks/Metal/%.m $(wildcard frameworks/Metal/*.h src/frameworks/metal/render.h tools/metal/*.h sdk/include/Metal/*.h sdk/include/Foundation/*.h)
	@mkdir -p $(dir $@)
	$(MACHO_CC) $(FW_CFLAGS) -c -o $@ $<
$(METAL): $(METAL_OBJS) $(FOUNDATION) | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@)
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -dylib \
	    -install_name /System/Library/Frameworks/Metal.framework/Versions/A/Metal \
	    -L$(BUILD)/sdk -lSystem $(FOUNDATION) -o $@ $(METAL_OBJS)

# The shader compiler, next to mrun as root/ is (find_tool in
# src/frameworks/metal/metal.c), so a build tree away from the sources
# (the Docker image's /out) compiles Metal libraries too.
METAL_TOOLS := $(patsubst tools/%,$(BUILD)/tools/%,tools/metal-compile.py tools/metal-runtime.c $(wildcard tools/metal/*.h tools/metal/*.py))
all: $(METAL_TOOLS)
$(BUILD)/tools/%: tools/%
	@mkdir -p $(dir $@)
	cp $< $@

# Metal tests, like the AppKit ones.
TEST_METAL     := $(wildcard tests/metal/*.m)
TEST_METALBINS := $(if $(HAVE_MACHO),$(patsubst tests/metal/%.m,$(BUILD)/tests/metal/%,$(TEST_METAL)))
# The render test's shaders: AIR written by hand, packed into a metallib.
$(BUILD)/tests/metal/render.metallib: $(wildcard tests/metal/shaders/*.ll) tools/metal-pack.py
	@mkdir -p $(dir $@)
	python3 tools/metal-pack.py $@ $(MACHO_CC) $(wildcard tests/metal/shaders/*.ll)
$(BUILD)/tests/metal/render: $(BUILD)/tests/metal/render.metallib
$(BUILD)/tests/metal/%: tests/metal/%.m $(METAL) $(wildcard sdk/include/*/*.h)
	@mkdir -p $(dir $@)
	$(MACHO_CC) $(FW_CFLAGS) -O1 -c -o $@.o $<
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -e _main \
	    -L$(BUILD)/sdk -lSystem $(FOUNDATION) $(METAL) -o $@ $@.o

# ---- small Objective-C frameworks ----------------------------------------------
# Each of OBJC_FWS is frameworks/NAME/*.m over Foundation, built into
# NAME.framework/Versions/A/NAME; tests/media links them all.
OBJC_FWS := CoreImage AVFAudio ScreenCaptureKit WebKit QuickLookUI QuickLookThumbnailing Quartz MediaPlayer AVFoundation StoreKit JavaScriptCore ScriptingBridge
# What else one links (WebKit's views are AppKit views).
OBJC_FW_EXTRA_WebKit = $(APPKIT)
OBJC_FW_EXTRA_QuickLookUI = $(APPKIT)
OBJC_FW_EXTRA_QuickLookThumbnailing = $(APPKIT)
OBJC_FW_EXTRA_MediaPlayer = $(APPKIT)
OBJC_FW_EXTRA_AVFoundation = $(call objc_fw_lib,AVFAudio) $(call objc_fw_lib,QuartzCore)
# AVFoundation is also how programs link the audio classes.
OBJC_FW_FLAGS_AVFoundation = -reexport_library $(call objc_fw_lib,AVFAudio)
# Quartz is an umbrella; of what it covers, the preview panel is here.
OBJC_FW_EXTRA_Quartz = $(call objc_fw_lib,QuickLookUI)
OBJC_FW_FLAGS_Quartz = -reexport_library $(call objc_fw_lib,QuickLookUI)
objc_fw_lib = $(FW_ROOT)/System/Library/Frameworks/$(1).framework/Versions/A/$(1)
objc_fw_objs = $(patsubst frameworks/$(1)/%.m,$(BUILD)/fw/$(1)/%.o,$(wildcard frameworks/$(1)/*.m))
OBJC_FW_LIBS := $(if $(HAVE_MACHO),$(foreach f,$(OBJC_FWS),$(call objc_fw_lib,$(f))))
FRAMEWORKS += $(OBJC_FW_LIBS)
all: $(OBJC_FW_LIBS)
define objc_framework
$(BUILD)/fw/$(1)/%.o: frameworks/$(1)/%.m $(wildcard sdk/include/$(1)/*.h sdk/include/Foundation/*.h sdk/include/CoreGraphics/*.h sdk/include/AppKit/*.h sdk/include/QuartzCore/*.h sdk/include/CoreMedia/*.h sdk/include/CoreVideo/*.h)
	@mkdir -p $$(dir $$@)
	$(MACHO_CC) $(FW_CFLAGS) -c -o $$@ $$<
$(call objc_fw_lib,$(1)): $(call objc_fw_objs,$(1)) $(FOUNDATION) $(OBJC_FW_EXTRA_$(1)) | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $$(dir $$@)
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -dylib \
	    -install_name /System/Library/Frameworks/$(1).framework/Versions/A/$(1) \
	    -L$(BUILD)/sdk -lSystem $(FOUNDATION) $(OBJC_FW_EXTRA_$(1)) $(OBJC_FW_FLAGS_$(1)) -o $$@ $(call objc_fw_objs,$(1))
endef
$(foreach f,$(OBJC_FWS),$(eval $(call objc_framework,$(f))))
TEST_MEDIA     := $(wildcard tests/media/*.m)
TEST_MEDIABINS := $(if $(HAVE_MACHO),$(patsubst tests/media/%.m,$(BUILD)/tests/media/%,$(TEST_MEDIA)))
$(BUILD)/tests/media/%: tests/media/%.m $(OBJC_FW_LIBS) $(APPKIT) $(wildcard sdk/include/*/*.h)
	@mkdir -p $(dir $@)
	$(MACHO_CC) $(FW_CFLAGS) -O1 -c -o $@.o $<
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -e _main \
	    -L$(BUILD)/sdk -lSystem -syslibroot $(FW_ROOT) $(FOUNDATION) $(APPKIT) $(QUARTZCORE) $(OBJC_FW_LIBS) -o $@ $@.o

# UserNotifications tests, like the AppKit ones.
TEST_UN     := $(wildcard tests/usernotifications/*.m)
TEST_UNBINS := $(if $(HAVE_MACHO),$(patsubst tests/usernotifications/%.m,$(BUILD)/tests/usernotifications/%,$(TEST_UN)))
$(BUILD)/tests/usernotifications/%: tests/usernotifications/%.m $(USERNOTIFICATIONS) $(wildcard sdk/include/*/*.h)
	@mkdir -p $(dir $@)
	$(MACHO_CC) $(FW_CFLAGS) -O1 -c -o $@.o $<
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -e _main \
	    -L$(BUILD)/sdk -lSystem $(FOUNDATION) $(USERNOTIFICATIONS) -o $@ $@.o

# AppKit tests, like the Foundation ones.
TEST_APPKIT     := $(wildcard tests/appkit/*.m)
TEST_APPKITBINS := $(if $(HAVE_MACHO),$(patsubst tests/appkit/%.m,$(BUILD)/tests/appkit/%,$(TEST_APPKIT)))
$(BUILD)/tests/appkit/%: tests/appkit/%.m $(APPKIT) $(wildcard sdk/include/*/*.h)
	@mkdir -p $(dir $@)
	$(MACHO_CC) $(FW_CFLAGS) -O1 -c -o $@.o $<
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -e _main \
	    -L$(BUILD)/sdk -lSystem $(FOUNDATION) $(APPKIT) -o $@ $@.o

# Tests that use Foundation, compiled against the SDK headers in sdk/include.
TEST_FND     := $(wildcard tests/foundation/*.m)
TEST_FNDBINS := $(if $(HAVE_MACHO),$(patsubst tests/foundation/%.m,$(BUILD)/tests/foundation/%,$(TEST_FND)))
$(BUILD)/tests/foundation/%: tests/foundation/%.m $(FOUNDATION) $(wildcard sdk/include/*/*.h)
	@mkdir -p $(dir $@)
	$(MACHO_CC) $(FW_CFLAGS) -O1 -c -o $@.o $<
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -e _main \
	    -L$(BUILD)/sdk -lSystem $(FOUNDATION) -o $@ $@.o

# Objective-C tests (ARC, blocks), against tests/include/objc.h.
TEST_OBJC     := $(wildcard tests/objc/*.m)
TEST_OBJCBINS := $(if $(HAVE_MACHO),$(patsubst tests/objc/%.m,$(BUILD)/tests/objc/%,$(TEST_OBJC)))
$(BUILD)/tests/objc/%: tests/objc/%.m tests/include/objc.h tests/include/darwin.h | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@)
	$(MACHO_CC) -target x86_64-apple-macos11 -x objective-c -fobjc-arc -fblocks -O1 -ffreestanding \
	    -fno-builtin -nostdinc -Itests/include -fno-stack-protector -Wno-objc-root-class \
	    -Wno-unused-parameter -c -o $@.o $<
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -e _main \
	    -L$(BUILD)/sdk -lSystem -o $@ $@.o

# Go tests: real darwin/amd64 binaries from the Go toolchain's own linker.
# They are built when a Go toolchain is available (GO=...), otherwise skipped.
GO ?= go
TEST_GO     := $(wildcard tests/go/*/main.go)
TEST_GOBINS := $(if $(shell command -v $(GO) 2>/dev/null),$(patsubst tests/go/%/main.go,$(BUILD)/tests/go/%,$(TEST_GO)))

$(BUILD)/tests/go/%: tests/go/%/main.go tests/go/go.mod
	@mkdir -p $(dir $@)
	cd tests/go && GOOS=darwin GOARCH=amd64 CGO_ENABLED=0 GOFLAGS=-buildvcs=false \
	    $(GO) build -o $(abspath $@) ./$*

# Swift tests: real compiler output from the open-source Swift toolchain
# (swift.org, any host) built with -parse-stdlib, so they need no standard
# library and no Apple files: only the runtime entry points bitten provides.
# Each test is tests/swift/NAME.swift (plus tests/swift/prelude.swift) and a
# C driver tests/swift/NAME.c with main(). Built when swiftc is available.
SWIFTC ?= $(or $(shell command -v swiftc 2>/dev/null),$(wildcard /opt/swift/usr/bin/swiftc))
SWIFT_FLAGS ?= -O
SWIFTFLAGS_ALL := -parse-stdlib -target x86_64-apple-macos11 -runtime-compatibility-version none \
                  -wmo -parse-as-library $(SWIFT_FLAGS)
# A test whose first line is "// module: Swift" is compiled as the module
# Swift itself: the compiler looks up a few types (Optional, for weak
# references) in the standard library by name, and the test declares them.
swift_module = $(or $(shell sed -n '1s|^// module: *||p' $(1)),$(subst -,_,$(2)))
# Optional per-test files: NAME.flags holds extra swiftc flags; NAME.lib.swift
# is a separate resilient module (-enable-library-evolution, named NAME_lib)
# that the test imports, which is how compiled code meets types whose layout
# it cannot know.
TEST_SWIFT     := $(filter-out tests/swift/prelude.swift tests/swift/%.lib.swift,$(wildcard tests/swift/*.swift))
TEST_SWIFTBINS := $(if $(and $(SWIFTC),$(HAVE_MACHO)),$(patsubst tests/swift/%.swift,$(BUILD)/tests/swift/%,$(TEST_SWIFT)))
swift_lib = $(wildcard tests/swift/$(1).lib.swift)
$(BUILD)/tests/swift/%: tests/swift/%.swift tests/swift/%.c tests/swift/prelude.swift $(wildcard tests/swift/*.flags tests/swift/*.lib.swift) tests/include/darwin.h | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@)
	$(if $(call swift_lib,$*),$(SWIFTC) $(SWIFTFLAGS_ALL) -enable-library-evolution -module-name $(subst -,_,$*)_lib \
	    -emit-module -emit-module-path $@.lib/$(subst -,_,$*)_lib.swiftmodule -c -o $@.lib.o \
	    tests/swift/prelude.swift $(call swift_lib,$*))
	$(SWIFTC) $(SWIFTFLAGS_ALL) -module-name $(call swift_module,$<,$*) $(shell cat tests/swift/$*.flags 2>/dev/null) \
	    $(if $(call swift_lib,$*),-I $@.lib) -c -o $@.swift.o tests/swift/prelude.swift $<
	$(MACHO_CC) -target x86_64-apple-macos11 -O1 -ffreestanding -fno-builtin -fblocks -nostdinc \
	    -Itests/include -fno-stack-protector -c -o $@.o tests/swift/$*.c
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -e _main \
	    -L$(BUILD)/sdk -lSystem -o $@ $@.o $@.swift.o $(if $(call swift_lib,$*),$@.lib.o)

# ---- the Swift standard library ------------------------------------------
# libswiftCore.dylib is Swift source of our own (stdlib/), compiled as the
# module Swift. Declaring the same public API as Apple's standard library
# makes the compiler emit the same symbol names, which is what programs
# bind to; @frozen types keep Apple's layouts because programs inline
# against them. The runtime itself (swift_retain, metadata...) stays in mrun.
# Like Apple's, the library is built without dynamic exclusivity checks:
# they would also be inlined into programs (array storage accesses).
SWIFT_MODDIR := $(BUILD)/swift
LIBSWIFTCORE := $(FW_ROOT)/usr/lib/swift/libswiftCore.dylib
STDLIB_SRCS  := $(wildcard stdlib/*.swift) $(BUILD)/stdlib/Integers.swift $(BUILD)/stdlib/Floats.swift \
                $(BUILD)/stdlib/Codable.swift $(BUILD)/stdlib/SIMD.swift
$(BUILD)/stdlib/SIMD.swift: tools/gen-simd.py
	@mkdir -p $(dir $@)
	python3 tools/gen-simd.py > $@.tmp && mv $@.tmp $@
$(BUILD)/stdlib/Codable.swift: tools/gen-codable.py
	@mkdir -p $(dir $@)
	python3 tools/gen-codable.py > $@.tmp && mv $@.tmp $@
SWIFT_TARGET := -target x86_64-apple-macos11 -runtime-compatibility-version none
FRAMEWORKS   += $(if $(and $(SWIFTC),$(HAVE_MACHO)),$(LIBSWIFTCORE))
all: $(if $(and $(SWIFTC),$(HAVE_MACHO)),$(LIBSWIFTCORE))

$(BUILD)/stdlib/Integers.swift: tools/gen-integers.py
	@mkdir -p $(dir $@)
	python3 tools/gen-integers.py > $@.tmp && mv $@.tmp $@
$(BUILD)/stdlib/Floats.swift: tools/gen-floats.py
	@mkdir -p $(dir $@)
	python3 tools/gen-floats.py > $@.tmp && mv $@.tmp $@
$(BUILD)/stdlib/Swift.o: $(STDLIB_SRCS)
	@mkdir -p $(dir $@) $(SWIFT_MODDIR)
	$(SWIFTC) -parse-stdlib -module-name Swift -module-link-name swiftCore $(SWIFT_TARGET) \
	    -enable-library-evolution -wmo -parse-as-library -O -enforce-exclusivity=unchecked \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/Swift.swiftmodule -c -o $@ $(STDLIB_SRCS)
	echo > $(BUILD)/stdlib/SwiftOnoneSupport.swift
	$(SWIFTC) -module-name SwiftOnoneSupport $(SWIFT_TARGET) -I $(SWIFT_MODDIR) -parse-as-library \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/SwiftOnoneSupport.swiftmodule \
	    -Xfrontend -disable-implicit-concurrency-module-import \
	    -Xfrontend -disable-implicit-string-processing-module-import -O \
	    -o $(BUILD)/stdlib/SwiftOnoneSupport.o -c $(BUILD)/stdlib/SwiftOnoneSupport.swift
	@# swiftc leaves an unchanged object untouched; mark it up to date.
	@touch $@
# The few parts of Apple's runtime that live in libswiftCore as C data
# (the empty collection singletons) are C here too: stdlib/*.c.
STDLIB_COBJS := $(patsubst stdlib/%.c,$(BUILD)/stdlib/%.o,$(wildcard stdlib/*.c))
$(BUILD)/stdlib/%.o: stdlib/%.c
	@mkdir -p $(dir $@)
	$(MACHO_CC) -target x86_64-apple-macos11 -O1 -ffreestanding -fno-builtin -nostdlibinc \
	    -fno-stack-protector -Wall -c -o $@ $<
$(LIBSWIFTCORE): $(BUILD)/stdlib/Swift.o $(STDLIB_COBJS) | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@)
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -dylib \
	    -install_name /usr/lib/swift/libswiftCore.dylib \
	    -L$(BUILD)/sdk -lSystem -o $@ $(BUILD)/stdlib/Swift.o $(STDLIB_COBJS)

# ---- an SDK and the Swift overlays ----------------------------------------
# build/MacOSX.sdk is bitten's own macOS SDK: the headers in sdk/include
# with Clang module maps, so Swift code compiled for macOS can import our
# C and Objective-C modules. The Swift overlays (overlays/NAME/*.swift) are
# built against it into build/root/usr/lib/swift/libswiftNAME.dylib, each
# with its module in build/swift. The compiler gets a resource directory of
# our own with only the Clang builtin headers and shims, so the Linux
# modules shipped with the toolchain (its CoreFoundation, Dispatch...)
# cannot shadow ours.
SDKROOT      := $(BUILD)/MacOSX.sdk
SWIFTRES     := $(BUILD)/swift-res
SWIFT_TOOLRES = $(dir $(SWIFTC))../lib/swift
OVERLAYS     := $(notdir $(wildcard overlays/*))
OVERLAY_LIBS := $(if $(and $(SWIFTC),$(HAVE_MACHO)),$(foreach o,$(OVERLAYS),$(FW_ROOT)/usr/lib/swift/libswift$(o).dylib))
FRAMEWORKS   += $(OVERLAY_LIBS)
all: $(OVERLAY_LIBS)
SWIFT_SDKFLAGS = -sdk $(SDKROOT) -resource-dir $(SWIFTRES) -I $(SWIFT_MODDIR) \
                 -Xfrontend -disable-implicit-concurrency-module-import \
                 -Xfrontend -disable-implicit-string-processing-module-import

$(SDKROOT)/.stamp: $(shell find sdk/include -type f)
	rm -rf $(SDKROOT)/usr/include
	@mkdir -p $(SDKROOT)/usr/include
	cp -r sdk/include/. $(SDKROOT)/usr/include/
	@touch $@
$(SWIFTRES)/.stamp:
	@mkdir -p $(SWIFTRES)
	ln -sfn $(abspath $(SWIFT_TOOLRES))/clang $(SWIFTRES)/clang
	ln -sfn $(abspath $(SWIFT_TOOLRES))/shims $(SWIFTRES)/shims
	@touch $@

# Overlays that import other overlays: the full list of overlays each one
# needs (built first, linked against).
OVERLAY_DEPS_Darwin     := _errno _signal
OVERLAY_DEPS_CoreGraphics := CoreFoundation
OVERLAY_DEPS_os := ObjectiveC
OVERLAY_DEPS_Dispatch := ObjectiveC Darwin _errno _signal
OVERLAY_DEPS_Synchronization := os ObjectiveC
OVERLAY_DEPS_RegexBuilder := _StringProcessing
OVERLAY_DEPS_Observation := _Concurrency
# An overlay can name a later deployment target: CoreGraphics' API uses
# CGFloat, which moved into the CoreFoundation overlay in macOS 14 and is
# hidden ($ld$hide) from older targets.
OVERLAY_MACOS_CoreGraphics := 14.0
overlay_macos  = $(or $(OVERLAY_MACOS_$(1)),11.0)
overlay_target = $(if $(OVERLAY_MACOS_$(1)),-target x86_64-apple-macos$(OVERLAY_MACOS_$(1)) -runtime-compatibility-version none,$(SWIFT_TARGET))
overlay_lib = $(FW_ROOT)/usr/lib/swift/libswift$(1).dylib
overlay_deps = $(foreach d,$(OVERLAY_DEPS_$(1)),$(call overlay_lib,$(d)))

.SECONDEXPANSION:
$(FW_ROOT)/usr/lib/swift/libswift%.dylib: $$(wildcard overlays/%/*.swift overlays/%/swiftc.flags) $$(call overlay_deps,$$*) $(LIBSWIFTCORE) $(SDKROOT)/.stamp $(SWIFTRES)/.stamp
	@mkdir -p $(dir $@) $(BUILD)/overlays
	$(SWIFTC) -module-name $* -module-link-name swift$* $(call overlay_target,$*) $(SWIFT_SDKFLAGS) \
	    $(shell cat overlays/$*/swiftc.flags 2>/dev/null) -enable-library-evolution -wmo -parse-as-library -O \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/$*.swiftmodule \
	    -c -o $(BUILD)/overlays/$*.o $(wildcard overlays/$*/*.swift)
	$(MACHO_LD) -arch x86_64 -platform_version macos $(call overlay_macos,$*) $(call overlay_macos,$*) -dylib \
	    -install_name /usr/lib/swift/libswift$*.dylib \
	    -L$(BUILD)/sdk -lSystem $(LIBSWIFTCORE) $(call overlay_deps,$*) -o $@ $(BUILD)/overlays/$*.o

# ---- CoreGraphics.framework ---------------------------------------------------
# CoreGraphics' C API is in the loader's export registry; on current macOS
# its Swift API lives in the framework too, so programs bind those symbols
# to CoreGraphics.framework. The framework image is empty and re-exports
# the overlay, which keeps one copy of its types in a process.
COREGRAPHICS := $(FW_ROOT)/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics
COREGRAPHICS_SWIFT := $(if $(and $(SWIFTC),$(HAVE_MACHO)),$(call overlay_lib,CoreGraphics))
FRAMEWORKS += $(if $(COREGRAPHICS_SWIFT),$(COREGRAPHICS))
all: $(if $(COREGRAPHICS_SWIFT),$(COREGRAPHICS))
$(COREGRAPHICS): $(COREGRAPHICS_SWIFT) | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@) $(BUILD)/fw/CoreGraphics
	echo 'static int bitten_coregraphics_shim __attribute__((unused));' > $(BUILD)/fw/CoreGraphics/shim.c
	$(MACHO_CC) $(MACHO_TARGET) -c -o $(BUILD)/fw/CoreGraphics/shim.o $(BUILD)/fw/CoreGraphics/shim.c
	$(MACHO_LD) -arch x86_64 -platform_version macos 14.0 14.0 -dylib \
	    -install_name /System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics \
	    -compatibility_version 64 -current_version 2050 \
	    -L$(BUILD)/sdk -lSystem -reexport_library $(COREGRAPHICS_SWIFT) -o $@ $(BUILD)/fw/CoreGraphics/shim.o

# ---- Foundation's Swift overlay ---------------------------------------------
# On macOS Foundation's Swift API lives in Foundation.framework itself, so
# frameworks/Foundation/swift/*.swift is compiled as module Foundation (over
# the Clang module of the same name) and linked into the framework with the
# Objective-C objects.
FOUNDATION_SWIFT_SRCS := $(wildcard frameworks/Foundation/swift/*.swift)
FOUNDATION_SWIFT_OBJ  := $(if $(and $(SWIFTC),$(HAVE_MACHO),$(FOUNDATION_SWIFT_SRCS)),$(BUILD)/fw/Foundation/FoundationSwift.o)
# Foundation's overlay adds Combine publishers, so Combine comes first.
FOUNDATION_COMBINE    := $(FW_ROOT)/System/Library/Frameworks/Combine.framework/Versions/A/Combine
FOUNDATION_SWIFT_LINK  = $(if $(FOUNDATION_SWIFT_OBJ),$(FOUNDATION_SWIFT_OBJ) $(LIBSWIFTCORE) $(OVERLAY_LIBS) $(FOUNDATION_COMBINE))
$(FOUNDATION): $(FOUNDATION_SWIFT_OBJ)
$(BUILD)/fw/Foundation/FoundationSwift.o: $(FOUNDATION_SWIFT_SRCS) $(OVERLAY_LIBS) $(FOUNDATION_COMBINE) $(SDKROOT)/.stamp $(SWIFTRES)/.stamp
	@mkdir -p $(dir $@)
	$(SWIFTC) -module-name Foundation -target x86_64-apple-macos$(FOUNDATION_MACOS) -runtime-compatibility-version none $(SWIFT_SDKFLAGS) \
	    -enable-library-evolution -wmo -parse-as-library -O \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/Foundation.swiftmodule \
	    -c -o $@ $(FOUNDATION_SWIFT_SRCS)
	@echo '@_exported import Foundation' > $(BUILD)/fw/Foundation/FoundationEssentials.swift
	$(SWIFTC) -module-name FoundationEssentials -target x86_64-apple-macos$(FOUNDATION_MACOS) -runtime-compatibility-version none $(SWIFT_SDKFLAGS) \
	    -enable-library-evolution -wmo -parse-as-library -O \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/FoundationEssentials.swiftmodule \
	    -c -o $(BUILD)/fw/Foundation/FoundationEssentials.o $(BUILD)/fw/Foundation/FoundationEssentials.swift
	@touch $@

# frameworks/AppKit/swift/*.swift is compiled as module AppKit (over the
# Clang module of the same name) and linked in with the Objective-C
# objects, as Foundation's Swift part is.
APPKIT_SWIFT_SRCS := $(wildcard frameworks/AppKit/swift/*.swift)
APPKIT_SWIFT_OBJ  := $(if $(and $(SWIFTC),$(HAVE_MACHO),$(APPKIT_SWIFT_SRCS)),$(BUILD)/fw/AppKit/AppKitSwift.o)
APPKIT_SWIFT_LINK  = $(if $(APPKIT_SWIFT_OBJ),$(APPKIT_SWIFT_OBJ) $(LIBSWIFTCORE) $(OVERLAY_LIBS))
$(BUILD)/fw/AppKit/AppKitSwift.o: $(APPKIT_SWIFT_SRCS) $(FOUNDATION) $(OVERLAY_LIBS) $(wildcard sdk/include/AppKit/*.h) sdk/include/AppKit/AppKitClasses.h $(SDKROOT)/.stamp $(SWIFTRES)/.stamp
	@mkdir -p $(dir $@)
	$(SWIFTC) -module-name AppKit -target x86_64-apple-macos$(FOUNDATION_MACOS) -runtime-compatibility-version none $(SWIFT_SDKFLAGS) \
	    -enable-library-evolution -wmo -parse-as-library -O \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/AppKit.swiftmodule \
	    -c -o $@ $(APPKIT_SWIFT_SRCS)
	@touch $@
$(APPKIT): $(APPKIT_SWIFT_OBJ)

# ---- QuartzCore ----------------------------------------------------------------
# Objective-C over Foundation, CoreGraphics and CoreText (frameworks/
# QuartzCore): layers drawn with -renderInContext:, animations that report
# but do not interpolate, transactions and display links. Its Swift overlay
# (frameworks/QuartzCore/swift, libswiftQuartzCore) bridges CATransform3D to
# NSValue, so it is built after Foundation's Swift module, not in overlays/.
QUARTZCORE := $(FW_ROOT)/System/Library/Frameworks/QuartzCore.framework/Versions/A/QuartzCore
FRAMEWORKS += $(if $(HAVE_MACHO),$(QUARTZCORE))
all: $(if $(HAVE_MACHO),$(QUARTZCORE))
QC_OBJS := $(patsubst frameworks/QuartzCore/%.m,$(BUILD)/fw/QuartzCore/%.o,$(wildcard frameworks/QuartzCore/*.m))
$(BUILD)/fw/QuartzCore/%.o: frameworks/QuartzCore/%.m $(wildcard sdk/include/QuartzCore/*.h sdk/include/Foundation/*.h sdk/include/CoreGraphics/*.h sdk/include/CoreText/*.h)
	@mkdir -p $(dir $@)
	$(MACHO_CC) $(FW_CFLAGS) -c -o $@ $<
$(QUARTZCORE): $(QC_OBJS) $(FOUNDATION) | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@)
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -dylib \
	    -install_name /System/Library/Frameworks/QuartzCore.framework/Versions/A/QuartzCore \
	    -L$(BUILD)/sdk -lSystem $(FOUNDATION) -o $@ $(QC_OBJS)
# QuartzCore tests, like the AppKit ones.
TEST_QC     := $(wildcard tests/quartzcore/*.m)
TEST_QCBINS := $(if $(HAVE_MACHO),$(patsubst tests/quartzcore/%.m,$(BUILD)/tests/quartzcore/%,$(TEST_QC)))
$(BUILD)/tests/quartzcore/%: tests/quartzcore/%.m $(QUARTZCORE) $(APPKIT) $(wildcard sdk/include/*/*.h)
	@mkdir -p $(dir $@)
	$(MACHO_CC) $(FW_CFLAGS) -O1 -c -o $@.o $<
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -e _main \
	    -L$(BUILD)/sdk -lSystem $(FOUNDATION) $(QUARTZCORE) $(APPKIT) -o $@ $@.o

# ---- Swift libraries above Foundation ------------------------------------------
# Apple's Swift-only libraries that use Foundation's Swift API, so they are
# built after it (overlays/ is built before): frameworks/NAME/swift/*.swift
# as module NAME into /usr/lib/swift/libswiftNAME.dylib, for macOS 14 like
# Foundation. LATE_SWIFT_LIBS_NAME: what else it links.
LATE_SWIFT := QuartzCore UniformTypeIdentifiers
LATE_SWIFT_LIBS_QuartzCore := $(QUARTZCORE)
late_swift_lib = $(FW_ROOT)/usr/lib/swift/libswift$(1).dylib
LATE_SWIFT_DYLIBS := $(if $(and $(SWIFTC),$(HAVE_MACHO)),$(foreach l,$(LATE_SWIFT),$(call late_swift_lib,$(l))))
FRAMEWORKS += $(LATE_SWIFT_DYLIBS)
all: $(LATE_SWIFT_DYLIBS)
define late_swift
$(call late_swift_lib,$(1)): $(wildcard frameworks/$(1)/swift/*.swift) $(LATE_SWIFT_LIBS_$(1)) $(FOUNDATION) $(OVERLAY_LIBS) $(SDKROOT)/.stamp $(SWIFTRES)/.stamp
	@mkdir -p $$(dir $$@) $(BUILD)/overlays
	$(SWIFTC) -module-name $(1) -module-link-name swift$(1) -target x86_64-apple-macos$(FOUNDATION_MACOS) \
	    -runtime-compatibility-version none $(SWIFT_SDKFLAGS) -enable-library-evolution -wmo -parse-as-library -O \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/$(1).swiftmodule \
	    -c -o $(BUILD)/overlays/$(1).o $(wildcard frameworks/$(1)/swift/*.swift)
	@touch $(BUILD)/overlays/$(1).o
	$(MACHO_LD) -arch x86_64 -platform_version macos $(FOUNDATION_MACOS) $(FOUNDATION_MACOS) -dylib \
	    -install_name /usr/lib/swift/libswift$(1).dylib \
	    -L$(BUILD)/sdk -lSystem $(LIBSWIFTCORE) $(OVERLAY_LIBS) $(FOUNDATION) $(LATE_SWIFT_LIBS_$(1)) -o $$@ $(BUILD)/overlays/$(1).o
endef
$(foreach l,$(LATE_SWIFT),$(eval $(call late_swift,$(l))))

# ---- PhotosUI ------------------------------------------------------------------
# Objective-C (the picker view controller, over AppKit) and Swift (its
# configuration, results and delegate) in one framework, like Foundation.
PHOTOSUI := $(FW_ROOT)/System/Library/Frameworks/PhotosUI.framework/Versions/A/PhotosUI
PHOTOSUI_ON := $(if $(and $(SWIFTC),$(HAVE_MACHO)),$(PHOTOSUI))
FRAMEWORKS += $(PHOTOSUI_ON)
all: $(PHOTOSUI_ON)
$(BUILD)/fw/PhotosUI/PhotosUI.o: frameworks/PhotosUI/PhotosUI.m $(wildcard sdk/include/PhotosUI/*.h sdk/include/AppKit/*.h)
	@mkdir -p $(dir $@)
	$(MACHO_CC) $(FW_CFLAGS) -c -o $@ $<
$(BUILD)/fw/PhotosUI/PhotosUISwift.o: $(wildcard frameworks/PhotosUI/swift/*.swift) $(FOUNDATION) $(APPKIT) $(OVERLAY_LIBS) $(SDKROOT)/.stamp $(SWIFTRES)/.stamp
	@mkdir -p $(dir $@)
	$(SWIFTC) -module-name PhotosUI -target x86_64-apple-macos$(FOUNDATION_MACOS) -runtime-compatibility-version none \
	    $(SWIFT_SDKFLAGS) -enable-library-evolution -wmo -parse-as-library -O \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/PhotosUI.swiftmodule \
	    -c -o $@ $(wildcard frameworks/PhotosUI/swift/*.swift)
	@touch $@
$(PHOTOSUI): $(BUILD)/fw/PhotosUI/PhotosUI.o $(BUILD)/fw/PhotosUI/PhotosUISwift.o $(FOUNDATION) $(APPKIT) | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@)
	$(MACHO_LD) -arch x86_64 -platform_version macos $(FOUNDATION_MACOS) $(FOUNDATION_MACOS) -dylib \
	    -install_name /System/Library/Frameworks/PhotosUI.framework/Versions/A/PhotosUI \
	    -L$(BUILD)/sdk -lSystem $(LIBSWIFTCORE) $(OVERLAY_LIBS) $(FOUNDATION) $(APPKIT) \
	    -o $@ $(BUILD)/fw/PhotosUI/PhotosUI.o $(BUILD)/fw/PhotosUI/PhotosUISwift.o

# ---- frameworks written in Swift ------------------------------------------
# frameworks/NAME/*.swift (SwiftUI...) is built as module NAME into
# NAME.framework/Versions/A/NAME, against the SDK, the overlays (all of
# them, built first), Foundation and AppKit. Unlike the overlays they import
# _Concurrency implicitly, as ordinary Swift code does.
SWIFT_FWS     := $(patsubst frameworks/%/,%,$(sort $(dir $(wildcard frameworks/*/*.swift))))
swift_fw_lib   = $(FW_ROOT)/System/Library/Frameworks/$(1).framework/Versions/A/$(1)
SWIFT_FW_LIBS := $(if $(and $(SWIFTC),$(HAVE_MACHO)),$(foreach f,$(SWIFT_FWS),$(call swift_fw_lib,$(f))))
FRAMEWORKS    += $(SWIFT_FW_LIBS)
all: $(SWIFT_FW_LIBS)
# Swift frameworks that import other Swift frameworks (built first, linked).
# One rule per framework: the path names the framework twice, which a
# pattern rule cannot express.
SWIFT_FW_DEPS_SwiftUI := Combine Symbols
SWIFT_FW_DEPS_Charts := Combine SwiftUI
# fileImporter takes UTTypes.
SWIFT_FW_EXTRA_SwiftUI = $(call late_swift_lib,UniformTypeIdentifiers)
# A framework can name a later deployment target, like the tests below:
# Network's NWError carries POSIXErrorCode, which moved into the _errno
# overlay in macOS 14 and is hidden from older targets.
SWIFT_FW_MACOS_Network := 14.0
# SwiftUI uses CGFloat, which moved into the CoreFoundation overlay in
# macOS 14 (the target application's own deployment target).
SWIFT_FW_MACOS_SwiftUI := 14.0
# AppIntents uses LocalizedStringResource and UTType (macOS 13 and up).
SWIFT_FW_MACOS_AppIntents := 14.0
SWIFT_FW_MACOS_Charts := 14.0
# Libraries besides frameworks a Swift framework links (the late Swift ones).
SWIFT_FW_EXTRA_AppIntents = $(call late_swift_lib,UniformTypeIdentifiers)
swift_fw_macos  = $(or $(SWIFT_FW_MACOS_$(1)),11.0)
swift_fw_target = $(if $(SWIFT_FW_MACOS_$(1)),-target x86_64-apple-macos$(SWIFT_FW_MACOS_$(1)) -runtime-compatibility-version none,$(SWIFT_TARGET))
# Combine sits below Foundation (whose Swift overlay adds its publishers and
# RunLoop's Scheduler conformance), so it is built without Foundation or
# AppKit.
SWIFT_FW_BELOW_FOUNDATION := Combine
swift_fw_base = $(if $(filter $(1),$(SWIFT_FW_BELOW_FOUNDATION)),,$(FOUNDATION) $(APPKIT))
define swift_framework
$(call swift_fw_lib,$(1)): $(wildcard frameworks/$(1)/*.swift) $(OVERLAY_LIBS) $(call swift_fw_base,$(1)) $(foreach d,$(SWIFT_FW_DEPS_$(1)),$(call swift_fw_lib,$(d))) $(SWIFT_FW_EXTRA_$(1))
	@mkdir -p $$(dir $$@) $(BUILD)/swiftfw
	$(SWIFTC) -module-name $(1) $(call swift_fw_target,$(1)) -sdk $(SDKROOT) -resource-dir $(SWIFTRES) -I $(SWIFT_MODDIR) \
	    -Xfrontend -disable-implicit-string-processing-module-import \
	    -enable-library-evolution -wmo -parse-as-library -O \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/$(1).swiftmodule \
	    -c -o $(BUILD)/swiftfw/$(1).o $(wildcard frameworks/$(1)/*.swift)
	@touch $(BUILD)/swiftfw/$(1).o
	$(MACHO_LD) -arch x86_64 -platform_version macos $(call swift_fw_macos,$(1)) $(call swift_fw_macos,$(1)) -dylib \
	    -install_name /System/Library/Frameworks/$(1).framework/Versions/A/$(1) \
	    -L$(BUILD)/sdk -lSystem $(LIBSWIFTCORE) $(OVERLAY_LIBS) $(call swift_fw_base,$(1)) \
	    $(foreach d,$(SWIFT_FW_DEPS_$(1)),$(call swift_fw_lib,$(d))) $(SWIFT_FW_EXTRA_$(1)) -o $$@ $(BUILD)/swiftfw/$(1).o
endef
$(foreach f,$(SWIFT_FWS),$(eval $(call swift_framework,$(f))))

# Programs for macOS 11 and earlier find Network's Swift API in a library of
# its own, which passes on the framework's.
LIBSWIFTNETWORK := $(if $(SWIFT_FW_LIBS),$(FW_ROOT)/usr/lib/swift/libswiftNetwork.dylib)
FRAMEWORKS += $(LIBSWIFTNETWORK)
all: $(LIBSWIFTNETWORK)
$(LIBSWIFTNETWORK): $(call swift_fw_lib,Network)
	@mkdir -p $(dir $@)
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -dylib \
	    -install_name /usr/lib/swift/libswiftNetwork.dylib -L$(BUILD)/sdk -lSystem -reexport_library $< -o $@

# Tests in ordinary Swift, against that standard library: tests/swiftlib/
# NAME.swift with a C driver NAME.c (functions exported with @_silgen_name;
# swiftcc and C agree for plain integer and pointer arguments).
TEST_SWLIB     := $(wildcard tests/swiftlib/*.swift)
TEST_SWLIBBINS := $(if $(and $(SWIFTC),$(HAVE_MACHO)),$(patsubst tests/swiftlib/%.swift,$(BUILD)/tests/swiftlib/%,$(TEST_SWLIB)))
# They import _Concurrency implicitly, as ordinary Swift code does, and can
# import the SDK's modules and overlays.
LIBCONCURRENCY := $(FW_ROOT)/usr/lib/swift/libswift_Concurrency.dylib
# A test can name a later deployment target: symbols that moved between
# dylibs (errno into _errno, the signal constants into _signal, both in
# macOS 14) are hidden from older targets by $ld$hide directives.
SWLIB_MACOS_darwin := 14.0
SWLIB_MACOS_packs := 14.0
SWLIB_MACOS_xexistential := 14.0
SWLIB_LIBS_calendar := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_MACOS_calendar := 14.0
swlib_macos = $(or $(SWLIB_MACOS_$(1)),11.0)
# Frameworks a test links besides the overlays.
SWLIB_LIBS_foundation := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_behaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_fbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_mfbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_stdbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_combinebehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_combinetime := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_combinemore := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_fsbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_sfbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_urlcbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_strbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_urlpbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_errdesc := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_uuidbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_jwbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_jdbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_jpbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_jsbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_plbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_isbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_kvo := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_oslog := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_uibehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_umbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_isobehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_sxbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_relbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_dfbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_dsbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_calarith := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_bcbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_nlbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_lcbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_rfbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_vbbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_dpbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_ivbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_dcbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_anbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_cmpbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_markdown := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_predbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_predall := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_unbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_fmbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_locbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_MACOS_locbehaviour := 14.0
SWLIB_LIBS_procbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_listformatter := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_MACOS_listformatter := 14.0
SWLIB_LIBS_nsrebehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_objcside := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_dumpbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_conc2behaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_MACOS_conc2behaviour := 15.0
SWLIB_LIBS_frtbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_dispbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_unibehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_attrbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_MACOS_attrbehaviour := 14.0
SWLIB_LIBS_langbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_MACOS_langbehaviour := 15.0
SWLIB_LIBS_databehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_collbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_numbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_codbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_filebehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_calbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_obsbehaviour := $(call overlay_lib,Observation)
SWLIB_MACOS_obsbehaviour := 14.0
SWLIB_LIBS_formats := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_coretext := $(FOUNDATION)
SWLIB_LIBS_handoff := $(FOUNDATION) $(FOUNDATION_COMBINE) $(call overlay_lib,Observation)
SWLIB_LIBS_urlrequest := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_formatters := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_MACOS_formatters := 14.0
SWLIB_LIBS_xml := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_MACOS_xml := 14.0
SWLIB_LIBS_cryptokit := $(FOUNDATION) $(call swift_fw_lib,CryptoKit)
SWLIB_LIBS_network := $(FOUNDATION) $(call swift_fw_lib,Network)
SWLIB_MACOS_network := 14.0
SWLIB_MACOS_coregraphics := 14.0
SWLIB_LIBS_uttype := $(FOUNDATION) $(call late_swift_lib,UniformTypeIdentifiers)
SWLIB_MACOS_uttype := 14.0
SWLIB_LIBS_localized := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_MACOS_localized := 14.0
SWLIB_LIBS_formatstyle := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_MACOS_formatstyle := 14.0
SWLIB_LIBS_attributed := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_MACOS_attributed := 14.0
SWLIB_LIBS_photosui := $(FOUNDATION) $(FOUNDATION_COMBINE) $(APPKIT) $(PHOTOSUI)
SWLIB_MACOS_photosui := 14.0
SWLIB_LIBS_appintents := $(FOUNDATION) $(FOUNDATION_COMBINE) $(APPKIT) $(call late_swift_lib,UniformTypeIdentifiers) $(call swift_fw_lib,AppIntents) $(LIBCONCURRENCY)
SWLIB_MACOS_appintents := 14.0
SWLIB_LIBS_smallswift := $(FOUNDATION) $(call swift_fw_lib,CryptoKit) $(call swift_fw_lib,Accessibility) $(call swift_fw_lib,Symbols)
SWLIB_LIBS_swiftui := $(FOUNDATION) $(APPKIT) $(call swift_fw_lib,Combine) $(call swift_fw_lib,SwiftUI) $(call overlay_lib,Observation)
SWLIB_LIBS_swiftuimore := $(FOUNDATION) $(APPKIT) $(call swift_fw_lib,Combine) $(call swift_fw_lib,SwiftUI) $(call overlay_lib,Observation)
SWLIB_LIBS_swiftuireg := $(FOUNDATION) $(APPKIT) $(call swift_fw_lib,Combine) $(call swift_fw_lib,SwiftUI) $(call overlay_lib,Observation)
SWLIB_LIBS_locobs := $(FOUNDATION) $(FOUNDATION_COMBINE) $(call overlay_lib,Observation)
SWLIB_LIBS_asyncbytes := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_lkbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_calsym := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_calseq := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_dffields := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_httpdate := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_dnbehaviour := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_fmmisc := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_bridging := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_difmt := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_pncomp := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_exemplar := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_LIBS_regressions := $(FOUNDATION) $(FOUNDATION_COMBINE)
SWLIB_MACOS_regressions := 14.0
SWLIB_MACOS_swiftui := 14.0
SWLIB_MACOS_swiftuimore := 14.0
SWLIB_MACOS_swiftuireg := 14.0
SWLIB_LIBS_charts := $(FOUNDATION) $(APPKIT) $(call swift_fw_lib,Combine) $(call swift_fw_lib,SwiftUI) $(call swift_fw_lib,Charts)
SWLIB_MACOS_charts := 14.0
$(BUILD)/tests/swiftlib/%: tests/swiftlib/%.swift tests/swiftlib/%.c $(LIBSWIFTCORE) $(OVERLAY_LIBS) tests/include/darwin.h $$(SWLIB_LIBS_$$*)
	@mkdir -p $(dir $@)
	$(SWIFTC) -target x86_64-apple-macos$(call swlib_macos,$*) -runtime-compatibility-version none -sdk $(SDKROOT) -resource-dir $(SWIFTRES) -I $(SWIFT_MODDIR) \
	    -module-name $(subst -,_,$*) -parse-as-library \
	    -Xfrontend -disable-implicit-string-processing-module-import \
	    -wmo $(SWIFT_FLAGS) -c -o $@.swift.o $<
	$(MACHO_CC) -target x86_64-apple-macos11 -O1 -ffreestanding -fno-builtin -fblocks -nostdinc \
	    -Itests/include -fno-stack-protector -c -o $@.o tests/swiftlib/$*.c
	$(MACHO_LD) -arch x86_64 -platform_version macos $(call swlib_macos,$*) $(call swlib_macos,$*) -e _main \
	    -L$(BUILD)/sdk -lSystem $(LIBSWIFTCORE) $(OVERLAY_LIBS) $(SWLIB_LIBS_$*) -o $@ $@.o $@.swift.o

test-bins: $(TEST_APPKITBINS) $(TEST_UNBINS) $(TEST_QCBINS) $(TEST_METALBINS) $(TEST_MEDIABINS) $(TEST_BINS) $(TEST_CXXBINS) $(TEST_OBJCBINS) $(TEST_FNDBINS) $(TEST_GOBINS) $(TEST_SWIFTBINS) $(TEST_SWLIBBINS)

check: $(BUILD)/mrun $(BUILD)/libbitten-exec.so $(FRAMEWORKS) $(METAL_TOOLS) $(TEST_APPKITBINS) $(TEST_UNBINS) $(TEST_QCBINS) $(TEST_METALBINS) $(TEST_MEDIABINS) $(TEST_BINS) $(TEST_CXXBINS) $(TEST_OBJCBINS) $(TEST_FNDBINS) $(TEST_GOBINS) $(TEST_SWIFTBINS) $(TEST_SWLIBBINS)
	tests/gen-tbd.sh
	BUILD=$(BUILD) tests/run.sh
	$(if $(HAVE_MACHO),BUILD=$(BUILD) tests/metal/staged.sh)
	$(if $(HAVE_MACHO),$(MAKE) BUILD=$(BUILD) check-export-trie check-dlopen check-classic-relocs check-secure-transport check-host-libraries)

check-export-trie: $(BUILD)/mrun $(BUILD)/sdk/libSystem.tbd
	python3 tests/loader/export_trie.py $(BUILD)/mrun "$(MACHO_CC)" "$(MACHO_LD)" $(BUILD)/sdk

check-dlopen: $(BUILD)/mrun $(BUILD)/sdk/libSystem.tbd
	python3 tests/loader/dlopen_paths.py $(BUILD)/mrun "$(MACHO_CC)" "$(MACHO_LD)" $(BUILD)/sdk

check-classic-relocs: $(BUILD)/mrun $(BUILD)/sdk/libSystem.tbd
	python3 tests/loader/classic_relocs.py $(BUILD)/mrun "$(MACHO_CC)" "$(MACHO_LD)" $(BUILD)/sdk

check-secure-transport: $(BUILD)/mrun $(BUILD)/sdk/libSystem.tbd
	python3 tests/loader/secure_transport.py $(BUILD)/mrun "$(MACHO_CC)" "$(MACHO_LD)" $(BUILD)/sdk

check-host-libraries: $(BUILD)/mrun $(BUILD)/sdk/libSystem.tbd
	python3 tests/loader/host_libraries.py $(BUILD)/mrun "$(MACHO_CC)" "$(MACHO_LD)" $(BUILD)/sdk

check-dmgx:
	python3 -m unittest discover -s tests/dmgx

check-compat:
	python3 -m unittest discover -s tests/compat

clean:
	rm -rf $(BUILD)

.PHONY: all clean check check-dmgx check-compat check-export-trie check-dlopen check-classic-relocs check-secure-transport check-host-libraries test-bins

# The display server embeds its page (page.h, generated from page.html).
$(BUILD)/obj/frameworks/display/display.o: src/frameworks/display/page.h
