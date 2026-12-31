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
# Everything built on the Mach-O side; each section below adds what it builds.
FRAMEWORKS := $(if $(HAVE_MACHO),$(FOUNDATION))

# Mach-O links, for the macOS version $(1): the library installed as $(2),
# and a program. Objects, libraries and -o follow.
macho_dylib = $(MACHO_LD) -arch x86_64 -platform_version macos $(1) $(1) -dylib -install_name $(2) -L$(BUILD)/sdk -lSystem
macho_program = $(MACHO_LD) -arch x86_64 -platform_version macos $(1) $(1) -e _main -L$(BUILD)/sdk -lSystem

all: $(BUILD)/mrun $(BUILD)/libbitten-exec.so

# The version, for programs that read it from its file.
SYSTEM_VERSION := $(FW_ROOT)/System/Library/CoreServices/SystemVersion.plist
$(SYSTEM_VERSION): src/libsystem/sys.c tools/gen-system-version.sh
	@mkdir -p $(dir $@)
	sh tools/gen-system-version.sh $< > $@.tmp && mv $@.tmp $@
FRAMEWORKS += $(SYSTEM_VERSION)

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

# Numerics: sums may be reordered to use vectors, and complex products need
# no care for infinities.
$(BUILD)/obj/frameworks/accelerate/blas.o $(BUILD)/obj/frameworks/accelerate/lapack.o $(BUILD)/obj/frameworks/accelerate/vdsp.o: \
    CFLAGS += -O3 -fcx-fortran-rules -fno-math-errno -fno-trapping-math -fno-signed-zeros -fassociative-math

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

# The display server embeds its page (page.h, generated from page.html).
$(BUILD)/obj/frameworks/display/display.o: src/frameworks/display/page.h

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
# SQLite and libxml2 are the host's, which the stub libSystem does not list.
LIBS_regressions := tests/include/libsqlite3.tbd tests/include/libxml2.tbd
$(BUILD)/tests/c/%: tests/c/%.c tests/include/darwin.h | $(LIBCXX) $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@)
	$(MACHO_CC) -target x86_64-apple-macos11 -O1 -ffreestanding -fno-builtin -fblocks -nostdinc \
	    -Itests/include -fno-stack-protector -c -o $@.o $<
	$(MACHO_LD) -arch x86_64 -platform_version macos 11.0 11.0 -e _main \
	    $(if $(filter $(CXX_USERS),$*),$(LIBCXX)) $(LIBS_$*) -L$(BUILD)/sdk -lSystem -o $@ $@.o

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
LIBCXX_CFLAGS := -target x86_64-apple-macos11 -x c++ -std=c++20 -O2 -ffreestanding -nostdinc++ -nostdlibinc \
                 -Isdk/include -fno-stack-protector -Drestrict=__restrict -Wall -Wno-unused-parameter \
                 -Wno-undefined-var-template -Wno-unused-private-field
LIBCXX_OBJS := $(patsubst frameworks/libcxx/%.cpp,$(BUILD)/fw/libcxx/%.o,$(wildcard frameworks/libcxx/*.cpp))
$(BUILD)/fw/libcxx/%.o: frameworks/libcxx/%.cpp $(wildcard frameworks/libcxx/*.h sdk/include/*.h)
	@mkdir -p $(dir $@)
	$(MACHO_CC) $(LIBCXX_CFLAGS) -c -o $@ $<
$(LIBCXX): $(LIBCXX_OBJS) | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@)
	$(call macho_dylib,11.0,/usr/lib/libc++.1.dylib) -o $@ $(LIBCXX_OBJS)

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
	$(call macho_dylib,$(FOUNDATION_MACOS),/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation) -o $@ $(FOUNDATION_OBJS) $(FOUNDATION_SWIFT_LINK)

# ---- AppKit ----------------------------------------------------------------
# Objective-C like Foundation. The class skeleton and the exported
# constants are generated from the table in tools/gen-appkit.py (which also
# writes sdk/include/AppKit/AppKitClasses.h); behaviour is hand-written in
# frameworks/AppKit/*.m.
APPKIT := $(FW_ROOT)/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit
FRAMEWORKS += $(if $(HAVE_MACHO),$(APPKIT))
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
	$(call macho_dylib,$(if $(APPKIT_SWIFT_OBJ),$(FOUNDATION_MACOS),11.0),/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit) $(FOUNDATION) -o $@ $(APPKIT_OBJS) $(APPKIT_SWIFT_LINK)

# ---- Objective-C frameworks ------------------------------------------------------
# Each of OBJC_FWS is frameworks/NAME/*.m over Foundation, built into
# NAME.framework/Versions/A/NAME. QuartzCore's Swift overlay
# (frameworks/QuartzCore/swift) is with the Swift libraries above Foundation.
# MEDIA_FWS are the ones tests/media links.
MEDIA_FWS := CoreImage AVFAudio ScreenCaptureKit WebKit QuickLook QuickLookUI QuickLookThumbnailing Quartz MediaPlayer AVFoundation StoreKit JavaScriptCore ScriptingBridge \
             CoreAudioKit CoreML Vision CoreWLAN OpenDirectory CryptoTokenKit ServiceManagement CoreBluetooth CoreHaptics GameController \
             ImageCaptureCore IOBluetooth AuthenticationServices SafariServices
# SERVICE_FWS are the ones tests/services links.
SERVICE_FWS := LocalAuthentication SecurityInterface FinderSync OSAKit
OBJC_FWS := UserNotifications Metal QuartzCore $(MEDIA_FWS) $(SERVICE_FWS)
objc_fw_lib = $(FW_ROOT)/System/Library/Frameworks/$(1).framework/Versions/A/$(1)
USERNOTIFICATIONS := $(call objc_fw_lib,UserNotifications)
METAL := $(call objc_fw_lib,Metal)
QUARTZCORE := $(call objc_fw_lib,QuartzCore)
# The compiler and the renderer in src/frameworks/metal share these headers.
OBJC_FW_DEPS_Metal := $(wildcard src/frameworks/metal/render.h tools/metal/*.h)
# What else one links (WebKit's views are AppKit views).
OBJC_FW_EXTRA_WebKit = $(APPKIT)
OBJC_FW_EXTRA_CoreAudioKit = $(APPKIT)
OBJC_FW_EXTRA_QuickLook = $(APPKIT)
OBJC_FW_EXTRA_QuickLookUI = $(APPKIT) $(call objc_fw_lib,QuickLook)
OBJC_FW_EXTRA_QuickLookThumbnailing = $(APPKIT) $(call objc_fw_lib,QuickLook)
OBJC_FW_DEPS_QuickLookUI = frameworks/QuickLook/QLHost.h
OBJC_FW_DEPS_QuickLookThumbnailing = frameworks/QuickLook/QLHost.h
OBJC_FW_EXTRA_MediaPlayer = $(APPKIT)
OBJC_FW_EXTRA_SecurityInterface = $(APPKIT)
OBJC_FW_EXTRA_FinderSync = $(APPKIT)
OBJC_FW_EXTRA_AVFoundation = $(call objc_fw_lib,AVFAudio) $(call objc_fw_lib,QuartzCore)
# AVFoundation is also how programs link the audio classes.
OBJC_FW_FLAGS_AVFoundation = -reexport_library $(call objc_fw_lib,AVFAudio)
# Quartz is an umbrella; of what it covers, the preview panel is here.
OBJC_FW_EXTRA_Quartz = $(call objc_fw_lib,QuickLookUI)
OBJC_FW_FLAGS_Quartz = -reexport_library $(call objc_fw_lib,QuickLookUI)
objc_fw_objs = $(patsubst frameworks/$(1)/%.m,$(BUILD)/fw/$(1)/%.o,$(wildcard frameworks/$(1)/*.m))
FRAMEWORKS += $(if $(HAVE_MACHO),$(foreach f,$(OBJC_FWS),$(call objc_fw_lib,$(f))))
define objc_framework
$(BUILD)/fw/$(1)/%.o: frameworks/$(1)/%.m $(wildcard frameworks/$(1)/*.h sdk/include/*/*.h sdk/include/*.h) $(OBJC_FW_DEPS_$(1))
	@mkdir -p $$(dir $$@)
	$(MACHO_CC) $(FW_CFLAGS) -c -o $$@ $$<
$(call objc_fw_lib,$(1)): $(call objc_fw_objs,$(1)) $(FOUNDATION) $(OBJC_FW_EXTRA_$(1)) | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $$(dir $$@)
	$(call macho_dylib,11.0,/System/Library/Frameworks/$(1).framework/Versions/A/$(1)) $(FOUNDATION) $(OBJC_FW_EXTRA_$(1)) $(OBJC_FW_FLAGS_$(1)) -o $$@ $(call objc_fw_objs,$(1))
endef
$(foreach f,$(filter-out StoreKit,$(OBJC_FWS)),$(eval $(call objc_framework,$(f))))

# ---- Metal ---------------------------------------------------------------------
# The shader compiler, next to mrun as root/ is (find_tool in
# src/frameworks/metal/metal.c), so a build tree away from the sources
# (the Docker image's /out) compiles Metal libraries too.
METAL_TOOLS := $(patsubst tools/%,$(BUILD)/tools/%,tools/metal-compile.py tools/metal-runtime.c $(wildcard tools/metal/*.h tools/metal/*.py))
all: $(METAL_TOOLS)
$(BUILD)/tools/%: tools/%
	@mkdir -p $(dir $@)
	cp $< $@

# The render test's shaders: AIR written by hand, packed into a metallib.
$(BUILD)/tests/metal/render.metallib: $(wildcard tests/metal/shaders/*.ll) tools/metal-pack.py
	@mkdir -p $(dir $@)
	python3 tools/metal-pack.py $@ $(MACHO_CC) $(wildcard tests/metal/shaders/*.ll)
$(BUILD)/tests/metal/render: $(BUILD)/tests/metal/render.metallib
$(BUILD)/tests/metal/compiled.metallib: $(wildcard tests/metal/compiled/*.ll) tools/metal-pack.py
	@mkdir -p $(dir $@)
	python3 tools/metal-pack.py $@ $(MACHO_CC) $(wildcard tests/metal/compiled/*.ll)
$(BUILD)/tests/metal/compiled: $(BUILD)/tests/metal/compiled.metallib

# ---- Objective-C test programs -------------------------------------------------
# tests/DIR/*.m against the SDK headers in sdk/include, linked with Foundation
# and OBJC_TEST_LIBS_DIR.
OBJC_TESTS := foundation appkit usernotifications quartzcore metal media services display
OBJC_TEST_LIBS_appkit := $(APPKIT)
OBJC_TEST_LIBS_display := $(APPKIT)
OBJC_TEST_LIBS_usernotifications := $(USERNOTIFICATIONS)
OBJC_TEST_LIBS_quartzcore := $(QUARTZCORE) $(APPKIT)
OBJC_TEST_LIBS_metal := $(METAL)
OBJC_TEST_LIBS_services := $(APPKIT) $(foreach f,$(SERVICE_FWS),$(call objc_fw_lib,$(f)))
OBJC_TEST_LIBS_media := $(APPKIT) $(QUARTZCORE) $(foreach f,$(MEDIA_FWS),$(call objc_fw_lib,$(f)))
# Quartz and AVFoundation pass on other frameworks, which the linker looks up.
OBJC_TEST_FLAGS_media := -syslibroot $(FW_ROOT)
objc_test_bins = $(patsubst tests/$(1)/%.m,$(BUILD)/tests/$(1)/%,$(wildcard tests/$(1)/*.m))
TEST_FWBINS := $(if $(HAVE_MACHO),$(foreach d,$(OBJC_TESTS),$(call objc_test_bins,$(d))))
define objc_tests
$(BUILD)/tests/$(1)/%: tests/$(1)/%.m $(FOUNDATION) $(OBJC_TEST_LIBS_$(1)) $(wildcard sdk/include/*/*.h)
	@mkdir -p $$(dir $$@)
	$(MACHO_CC) $(FW_CFLAGS) -O1 -c -o $$@.o $$<
	$(call macho_program,11.0) $(OBJC_TEST_FLAGS_$(1)) $(FOUNDATION) $(OBJC_TEST_LIBS_$(1)) -o $$@ $$@.o
endef
$(foreach d,$(OBJC_TESTS),$(eval $(call objc_tests,$(d))))

# Objective-C tests (ARC, blocks), against tests/include/objc.h.
TEST_OBJC     := $(wildcard tests/objc/*.m)
TEST_OBJCBINS := $(if $(HAVE_MACHO),$(patsubst tests/objc/%.m,$(BUILD)/tests/objc/%,$(TEST_OBJC)))
$(BUILD)/tests/objc/%: tests/objc/%.m tests/include/objc.h tests/include/darwin.h | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@)
	$(MACHO_CC) -target x86_64-apple-macos11 -x objective-c -fobjc-arc -fblocks -O1 -ffreestanding \
	    -fno-builtin -nostdinc -Itests/include -fno-stack-protector -Wno-objc-root-class \
	    -Wno-unused-parameter -c -o $@.o $<
	$(call macho_program,11.0) -o $@ $@.o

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
HAVE_SWIFT := $(and $(SWIFTC),$(HAVE_MACHO))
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
TEST_SWIFTBINS := $(if $(HAVE_SWIFT),$(patsubst tests/swift/%.swift,$(BUILD)/tests/swift/%,$(TEST_SWIFT)))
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
	$(call macho_program,11.0) -o $@ $@.o $@.swift.o $(if $(call swift_lib,$*),$@.lib.o)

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
swift_target = -target x86_64-apple-macos$(1) -runtime-compatibility-version none
SWIFT_TARGET := $(call swift_target,11)
FRAMEWORKS   += $(if $(HAVE_SWIFT),$(LIBSWIFTCORE))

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
	$(call macho_dylib,11.0,/usr/lib/swift/libswiftCore.dylib) -o $@ $(BUILD)/stdlib/Swift.o $(STDLIB_COBJS)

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
SWIFT_LIBFLAGS := -enable-library-evolution -wmo -parse-as-library -O
SWIFT_TOOLRES = $(dir $(SWIFTC))../lib/swift
OVERLAYS     := $(notdir $(wildcard overlays/*))
OVERLAY_LIBS := $(if $(HAVE_SWIFT),$(foreach o,$(OVERLAYS),$(FW_ROOT)/usr/lib/swift/libswift$(o).dylib))
FRAMEWORKS   += $(OVERLAY_LIBS)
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
overlay_target = $(if $(OVERLAY_MACOS_$(1)),$(call swift_target,$(OVERLAY_MACOS_$(1))),$(SWIFT_TARGET))
overlay_lib = $(FW_ROOT)/usr/lib/swift/libswift$(1).dylib
overlay_deps = $(foreach d,$(OVERLAY_DEPS_$(1)),$(call overlay_lib,$(d)))

.SECONDEXPANSION:
# DispatchQueue is a Combine Scheduler, so Dispatch comes after Combine.
OVERLAY_FWS_Dispatch := $(FW_ROOT)/System/Library/Frameworks/Combine.framework/Versions/A/Combine
$(FW_ROOT)/usr/lib/swift/libswift%.dylib: $$(wildcard overlays/%/*.swift overlays/%/swiftc.flags) $$(call overlay_deps,$$*) $$(OVERLAY_FWS_$$*) $(LIBSWIFTCORE) $(SDKROOT)/.stamp $(SWIFTRES)/.stamp
	@mkdir -p $(dir $@) $(BUILD)/overlays
	$(SWIFTC) -module-name $* -module-link-name swift$* $(call overlay_target,$*) $(SWIFT_SDKFLAGS) \
	    $(shell cat overlays/$*/swiftc.flags 2>/dev/null) $(SWIFT_LIBFLAGS) \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/$*.swiftmodule \
	    -c -o $(BUILD)/overlays/$*.o $(wildcard overlays/$*/*.swift)
	$(call macho_dylib,$(call overlay_macos,$*),/usr/lib/swift/libswift$*.dylib) $(LIBSWIFTCORE) $(call overlay_deps,$*) $(OVERLAY_FWS_$*) -o $@ $(BUILD)/overlays/$*.o

# ---- CoreGraphics.framework ---------------------------------------------------
# CoreGraphics' C API is in the loader's export registry; on current macOS
# its Swift API lives in the framework too, so programs bind those symbols
# to CoreGraphics.framework. The framework image is empty and re-exports
# the overlay, which keeps one copy of its types in a process.
COREGRAPHICS := $(FW_ROOT)/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics
COREGRAPHICS_SWIFT := $(if $(HAVE_SWIFT),$(call overlay_lib,CoreGraphics))
FRAMEWORKS += $(if $(COREGRAPHICS_SWIFT),$(COREGRAPHICS))
$(COREGRAPHICS): $(COREGRAPHICS_SWIFT) | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $(dir $@) $(BUILD)/fw/CoreGraphics
	echo 'static int bitten_coregraphics_shim __attribute__((unused));' > $(BUILD)/fw/CoreGraphics/shim.c
	$(MACHO_CC) $(MACHO_TARGET) -c -o $(BUILD)/fw/CoreGraphics/shim.o $(BUILD)/fw/CoreGraphics/shim.c
	$(call macho_dylib,14.0,/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics) -compatibility_version 64 -current_version 2050 -reexport_library $(COREGRAPHICS_SWIFT) -o $@ $(BUILD)/fw/CoreGraphics/shim.o

# ---- Foundation's Swift overlay ---------------------------------------------
# On macOS Foundation's Swift API lives in Foundation.framework itself, so
# frameworks/Foundation/swift/*.swift is compiled as module Foundation (over
# the Clang module of the same name) and linked into the framework with the
# Objective-C objects.
FOUNDATION_SWIFT_SRCS := $(wildcard frameworks/Foundation/swift/*.swift)
FOUNDATION_SWIFT_OBJ  := $(if $(and $(HAVE_SWIFT),$(FOUNDATION_SWIFT_SRCS)),$(BUILD)/fw/Foundation/FoundationSwift.o)
# Foundation's overlay adds Combine publishers, so Combine comes first.
FOUNDATION_COMBINE    := $(FW_ROOT)/System/Library/Frameworks/Combine.framework/Versions/A/Combine
FOUNDATION_SWIFT_LINK  = $(if $(FOUNDATION_SWIFT_OBJ),$(FOUNDATION_SWIFT_OBJ) $(LIBSWIFTCORE) $(OVERLAY_LIBS) $(FOUNDATION_COMBINE))
$(FOUNDATION): $(FOUNDATION_SWIFT_OBJ)
$(BUILD)/fw/Foundation/FoundationSwift.o: $(FOUNDATION_SWIFT_SRCS) $(OVERLAY_LIBS) $(FOUNDATION_COMBINE) $(SDKROOT)/.stamp $(SWIFTRES)/.stamp
	@mkdir -p $(dir $@)
	$(SWIFTC) -module-name Foundation $(call swift_target,$(FOUNDATION_MACOS)) $(SWIFT_SDKFLAGS) \
	    $(SWIFT_LIBFLAGS) \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/Foundation.swiftmodule \
	    -c -o $@ $(FOUNDATION_SWIFT_SRCS)
	@echo '@_exported import Foundation' > $(BUILD)/fw/Foundation/FoundationEssentials.swift
	$(SWIFTC) -module-name FoundationEssentials $(call swift_target,$(FOUNDATION_MACOS)) $(SWIFT_SDKFLAGS) \
	    $(SWIFT_LIBFLAGS) \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/FoundationEssentials.swiftmodule \
	    -c -o $(BUILD)/fw/Foundation/FoundationEssentials.o $(BUILD)/fw/Foundation/FoundationEssentials.swift
	@touch $@

# frameworks/AppKit/swift/*.swift is compiled as module AppKit (over the
# Clang module of the same name) and linked in with the Objective-C
# objects, as Foundation's Swift part is.
APPKIT_SWIFT_SRCS := $(wildcard frameworks/AppKit/swift/*.swift)
APPKIT_SWIFT_OBJ  := $(if $(and $(HAVE_SWIFT),$(APPKIT_SWIFT_SRCS)),$(BUILD)/fw/AppKit/AppKitSwift.o)
# NSImageView takes symbol effects, so Symbols comes first.
APPKIT_SYMBOLS     := $(FW_ROOT)/System/Library/Frameworks/Symbols.framework/Versions/A/Symbols
APPKIT_SWIFT_LINK  = $(if $(APPKIT_SWIFT_OBJ),$(APPKIT_SWIFT_OBJ) $(LIBSWIFTCORE) $(OVERLAY_LIBS) $(APPKIT_SYMBOLS))
$(BUILD)/fw/AppKit/AppKitSwift.o: $(APPKIT_SWIFT_SRCS) $(FOUNDATION) $(OVERLAY_LIBS) $(APPKIT_SYMBOLS) $(wildcard sdk/include/AppKit/*.h) sdk/include/AppKit/AppKitClasses.h $(SDKROOT)/.stamp $(SWIFTRES)/.stamp
	@mkdir -p $(dir $@)
	$(SWIFTC) -module-name AppKit $(call swift_target,$(FOUNDATION_MACOS)) $(SWIFT_SDKFLAGS) \
	    $(SWIFT_LIBFLAGS) \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/AppKit.swiftmodule \
	    -c -o $@ $(APPKIT_SWIFT_SRCS)
	@touch $@
$(APPKIT): $(APPKIT_SWIFT_OBJ)

# ---- Swift libraries above Foundation ------------------------------------------
# Apple's Swift-only libraries that use Foundation's Swift API, so they are
# built after it (overlays/ is built before): frameworks/NAME/swift/*.swift
# as module NAME into /usr/lib/swift/libswiftNAME.dylib, for macOS 14 like
# Foundation. LATE_SWIFT_LIBS_NAME: what else it links. (AVFoundation passes on
# AVFAudio, which the linker looks up.)
LATE_SWIFT := QuartzCore CoreMedia UniformTypeIdentifiers WebKit AVFoundation
LATE_SWIFT_LIBS_QuartzCore := $(QUARTZCORE)
LATE_SWIFT_LIBS_AVFoundation = $(call objc_fw_lib,AVFoundation) $(call late_swift_lib,CoreMedia)
LATE_SWIFT_LIBS_WebKit = $(call objc_fw_lib,WebKit) $(APPKIT)
late_swift_lib = $(FW_ROOT)/usr/lib/swift/libswift$(1).dylib
LATE_SWIFT_DYLIBS := $(if $(HAVE_SWIFT),$(foreach l,$(LATE_SWIFT),$(call late_swift_lib,$(l))))
FRAMEWORKS += $(LATE_SWIFT_DYLIBS)
define late_swift
$(call late_swift_lib,$(1)): $(wildcard frameworks/$(1)/swift/*.swift) $(LATE_SWIFT_LIBS_$(1)) $(FOUNDATION) $(OVERLAY_LIBS) $(SDKROOT)/.stamp $(SWIFTRES)/.stamp
	@mkdir -p $$(dir $$@) $(BUILD)/overlays
	$(SWIFTC) -module-name $(1) -module-link-name swift$(1) $(call swift_target,$(FOUNDATION_MACOS)) $(SWIFT_SDKFLAGS) $(SWIFT_LIBFLAGS) \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/$(1).swiftmodule \
	    -c -o $(BUILD)/overlays/$(1).o $(wildcard frameworks/$(1)/swift/*.swift)
	@touch $(BUILD)/overlays/$(1).o
	$(call macho_dylib,$(FOUNDATION_MACOS),/usr/lib/swift/libswift$(1).dylib) -syslibroot $(FW_ROOT) $(LIBSWIFTCORE) $(OVERLAY_LIBS) $(FOUNDATION) $(LATE_SWIFT_LIBS_$(1)) -o $$@ $(BUILD)/overlays/$(1).o
endef
$(foreach l,$(LATE_SWIFT),$(eval $(call late_swift,$(l))))

# ---- PhotosUI and StoreKit -----------------------------------------------------
# Objective-C and Swift in one framework, like Foundation, over AppKit.
# Without a Swift compiler there is no PhotosUI, and StoreKit's Objective-C part.
PHOTOSUI := $(call objc_fw_lib,PhotosUI)
FRAMEWORKS += $(if $(HAVE_SWIFT),$(PHOTOSUI))
define mixed_framework
$(BUILD)/fw/$(1)/$(1).o: frameworks/$(1)/$(1).m $(wildcard sdk/include/$(1)/*.h sdk/include/AppKit/*.h)
	@mkdir -p $$(dir $$@)
	$(MACHO_CC) $(FW_CFLAGS) -c -o $$@ $$<
$(BUILD)/fw/$(1)/$(1)Swift.o: $(wildcard frameworks/$(1)/swift/*.swift) $(FOUNDATION) $(APPKIT) $(OVERLAY_LIBS) $(SDKROOT)/.stamp $(SWIFTRES)/.stamp
	@mkdir -p $$(dir $$@)
	$(SWIFTC) -module-name $(1) $(call swift_target,$(FOUNDATION_MACOS)) \
	    $(SWIFT_SDKFLAGS) $(SWIFT_LIBFLAGS) \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/$(1).swiftmodule \
	    -c -o $$@ $(wildcard frameworks/$(1)/swift/*.swift)
	@touch $$@
$(call objc_fw_lib,$(1)): $(BUILD)/fw/$(1)/$(1).o $(if $(HAVE_SWIFT),$(BUILD)/fw/$(1)/$(1)Swift.o) $(FOUNDATION) $(APPKIT) | $(BUILD)/sdk/libSystem.tbd
	@mkdir -p $$(dir $$@)
	$(call macho_dylib,$(if $(HAVE_SWIFT),$(FOUNDATION_MACOS),11.0),/System/Library/Frameworks/$(1).framework/Versions/A/$(1)) \
	    $(if $(HAVE_SWIFT),$(LIBSWIFTCORE) $(OVERLAY_LIBS)) $(FOUNDATION) $(APPKIT) \
	    -o $$@ $(BUILD)/fw/$(1)/$(1).o $(if $(HAVE_SWIFT),$(BUILD)/fw/$(1)/$(1)Swift.o)
endef
$(foreach f,PhotosUI StoreKit,$(eval $(call mixed_framework,$(f))))

# ---- frameworks written in Swift ------------------------------------------
# frameworks/NAME/*.swift (SwiftUI...) is built as module NAME into
# NAME.framework/Versions/A/NAME, against the SDK, the overlays (all of
# them, built first), Foundation and AppKit. Unlike the overlays they import
# _Concurrency implicitly, as ordinary Swift code does.
SWIFT_FWS     := $(patsubst frameworks/%/,%,$(sort $(dir $(wildcard frameworks/*/*.swift))))
swift_fw_lib   = $(FW_ROOT)/System/Library/Frameworks/$(1).framework/Versions/A/$(1)
SWIFT_FW_LIBS := $(if $(HAVE_SWIFT),$(foreach f,$(SWIFT_FWS),$(call swift_fw_lib,$(f))))
FRAMEWORKS    += $(SWIFT_FW_LIBS)
# Swift frameworks that import other Swift frameworks (built first, linked).
# One rule per framework: the path names the framework twice, which a
# pattern rule cannot express.
SWIFT_FW_DEPS_SwiftUI := Combine Symbols
SWIFT_FW_DEPS_Charts := Combine SwiftUI
SWIFT_FW_DEPS__QuickLook_SwiftUI := Combine SwiftUI
SWIFT_FW_EXTRA__QuickLook_SwiftUI = $(call objc_fw_lib,QuickLookUI)
SWIFT_FW_MACOS__QuickLook_SwiftUI := 14.0
# ExtensionKit's view controllers are Objective-C, its scenes SwiftUI.
EXTENSIONKIT_OBJ := $(BUILD)/fw/ExtensionKit/ExtensionKit.o
$(EXTENSIONKIT_OBJ): frameworks/ExtensionKit/ExtensionKit.m $(wildcard sdk/include/ExtensionKit/*.h sdk/include/AppKit/*.h)
	@mkdir -p $(dir $@)
	$(MACHO_CC) $(FW_CFLAGS) -c -o $@ $<
SWIFT_FW_DEPS_ExtensionKit := Combine ExtensionFoundation SwiftUI
SWIFT_FW_EXTRA_ExtensionKit := $(EXTENSIONKIT_OBJ)
SWIFT_FW_MACOS_ExtensionKit := 14.0
SWIFT_FW_MACOS_ExtensionFoundation := 14.0
SWIFT_FW_DEPS_AppIntents := ExtensionFoundation
SWIFT_FW_DEPS_TipKit := Combine SwiftUI
SWIFT_FW_MACOS_TipKit := 14.0
# fileImporter takes UTTypes.
SWIFT_FW_EXTRA_SwiftUI = $(call late_swift_lib,UniformTypeIdentifiers)
# A framework can name a later deployment target, like the tests below:
# Network's NWError carries POSIXErrorCode, which moved into the _errno
# overlay in macOS 14 and is hidden from older targets.
SWIFT_FW_MACOS_Network := 14.0
# SwiftUI uses CGFloat, which moved into the CoreFoundation overlay in
# macOS 14 (the target application's own deployment target).
SWIFT_FW_MACOS_SwiftUI := 14.0
SWIFT_FW_MACOS_VisionKit := 14.0
# AppIntents uses LocalizedStringResource and UTType (macOS 13 and up).
SWIFT_FW_MACOS_AppIntents := 14.0
SWIFT_FW_MACOS_Charts := 14.0
# CryptoKit's Secure Enclave keys take an LAContext.
SWIFT_FW_EXTRA_CryptoKit = $(call objc_fw_lib,LocalAuthentication)
# Libraries besides frameworks a Swift framework links (the late Swift ones).
SWIFT_FW_EXTRA_AppIntents = $(call late_swift_lib,UniformTypeIdentifiers)
swift_fw_macos  = $(or $(SWIFT_FW_MACOS_$(1)),11.0)
swift_fw_target = $(if $(SWIFT_FW_MACOS_$(1)),$(call swift_target,$(SWIFT_FW_MACOS_$(1))),$(SWIFT_TARGET))
# Combine sits below Foundation (whose Swift overlay adds its publishers and
# RunLoop's Scheduler conformance), and Symbols below AppKit, so they are
# built without Foundation or AppKit.
SWIFT_FW_BELOW_FOUNDATION := Combine Symbols
swift_fw_base = $(if $(filter $(1),$(SWIFT_FW_BELOW_FOUNDATION)),,$(FOUNDATION) $(APPKIT))
# Combine sits below Dispatch's overlay too (see OVERLAY_FWS_Dispatch).
swift_fw_overlays = $(if $(filter $(1),Combine),$(filter-out $(call overlay_lib,Dispatch),$(OVERLAY_LIBS)),$(OVERLAY_LIBS))
define swift_framework
$(call swift_fw_lib,$(1)): $(wildcard frameworks/$(1)/*.swift) $(call swift_fw_overlays,$(1)) $(call swift_fw_base,$(1)) $(foreach d,$(SWIFT_FW_DEPS_$(1)),$(call swift_fw_lib,$(d))) $(SWIFT_FW_EXTRA_$(1))
	@mkdir -p $$(dir $$@) $(BUILD)/swiftfw
	$(SWIFTC) -module-name $(1) $(call swift_fw_target,$(1)) -sdk $(SDKROOT) -resource-dir $(SWIFTRES) -I $(SWIFT_MODDIR) \
	    -Xfrontend -disable-implicit-string-processing-module-import \
	    $(SWIFT_LIBFLAGS) \
	    -emit-module -emit-module-path $(SWIFT_MODDIR)/$(1).swiftmodule \
	    -c -o $(BUILD)/swiftfw/$(1).o $(wildcard frameworks/$(1)/*.swift)
	@touch $(BUILD)/swiftfw/$(1).o
	$(call macho_dylib,$(call swift_fw_macos,$(1)),/System/Library/Frameworks/$(1).framework/Versions/A/$(1)) $(LIBSWIFTCORE) $(call swift_fw_overlays,$(1)) $(call swift_fw_base,$(1)) \
	    $(foreach d,$(SWIFT_FW_DEPS_$(1)),$(call swift_fw_lib,$(d))) $(SWIFT_FW_EXTRA_$(1)) -o $$@ $(BUILD)/swiftfw/$(1).o
endef
$(foreach f,$(SWIFT_FWS),$(eval $(call swift_framework,$(f))))

# Programs for macOS 11 and earlier find Network's Swift API in a library of
# its own, which passes on the framework's.
LIBSWIFTNETWORK := $(if $(SWIFT_FW_LIBS),$(FW_ROOT)/usr/lib/swift/libswiftNetwork.dylib)
FRAMEWORKS += $(LIBSWIFTNETWORK)
$(LIBSWIFTNETWORK): $(call swift_fw_lib,Network)
	@mkdir -p $(dir $@)
	$(call macho_dylib,11.0,/usr/lib/swift/libswiftNetwork.dylib) -reexport_library $< -o $@
# The same for AppKit's.
LIBSWIFTAPPKIT := $(if $(APPKIT_SWIFT_OBJ),$(FW_ROOT)/usr/lib/swift/libswiftAppKit.dylib)
FRAMEWORKS += $(LIBSWIFTAPPKIT)
$(LIBSWIFTAPPKIT): $(APPKIT)
	@mkdir -p $(dir $@)
	$(call macho_dylib,11.0,/usr/lib/swift/libswiftAppKit.dylib) -reexport_library $< -o $@

# Tests in ordinary Swift, against that standard library: tests/swiftlib/
# NAME.swift with a C driver NAME.c (functions exported with @_silgen_name;
# swiftcc and C agree for plain integer and pointer arguments).
TEST_SWLIB     := $(wildcard tests/swiftlib/*.swift)
TEST_SWLIBBINS := $(if $(HAVE_SWIFT),$(patsubst tests/swiftlib/%.swift,$(BUILD)/tests/swiftlib/%,$(TEST_SWLIB)))
# They import _Concurrency implicitly, as ordinary Swift code does, and can
# import the SDK's modules and overlays.
LIBCONCURRENCY := $(FW_ROOT)/usr/lib/swift/libswift_Concurrency.dylib
# A test can name a later deployment target: symbols that moved between
# dylibs (errno into _errno, the signal constants into _signal, both in
# macOS 14) are hidden from older targets by $ld$hide directives.
SWLIB_MACOS_14 := visionkit appintents appkititems attrbehaviour attributed calendar charts \
                  controlstyles coregraphics darwin extensions formatstyle formatters geometry gestures listformatter lists mediatimes \
                  livetext localized locbehaviour network obsbehaviour packs photosui \
                  openurl quicklook regressions scenes scrollbars shapestyles storekit swiftui swiftuiactions swiftuigaps swiftuimore swiftuireg tables textstyles tipkit toolbars uttype \
                  xexistential xml
SWLIB_MACOS_15 := conc2behaviour conc3behaviour fnd2behaviour langbehaviour std2behaviour std3behaviour
swlib_macos = $(or $(if $(filter $(1),$(SWLIB_MACOS_14)),14.0),$(if $(filter $(1),$(SWLIB_MACOS_15)),15.0),11.0)
# Besides the overlays a test links Foundation and Combine, or nothing more
# when it is about what lies below them, or what SWLIB_LIBS_NAME says.
SWLIB_BELOW_FOUNDATION := anyhashable arrays async basics cdecl codable erased \
                          collections concbehaviour coregraphics darwin \
                          describe dictionaries dispatch executors failures \
                          floats hashing keypaths multipayload numerics \
                          optionsets packs pointers printing reflbehaviour \
                          reflection regex regexbehaviour simd strings \
                          tuplecasts xexistential
SWLIB_LIBS_appintents := $(FOUNDATION) $(FOUNDATION_COMBINE) $(APPKIT) $(call late_swift_lib,UniformTypeIdentifiers) $(call swift_fw_lib,AppIntents) $(LIBCONCURRENCY)
SWLIB_LIBS_appkititems := $(FOUNDATION) $(FOUNDATION_COMBINE) $(APPKIT) $(APPKIT_SYMBOLS) $(call late_swift_lib,UniformTypeIdentifiers) $(LIBCONCURRENCY)
SWLIB_LIBS_charts := $(FOUNDATION) $(APPKIT) $(call swift_fw_lib,Combine) $(call swift_fw_lib,SwiftUI) $(call swift_fw_lib,Charts)
SWLIB_LIBS_coretext := $(FOUNDATION)
SWLIB_LIBS_cryptokit := $(FOUNDATION) $(call swift_fw_lib,CryptoKit)
SWLIB_LIBS_cryptovectors := $(SWLIB_LIBS_cryptokit)
SWLIB_LIBS_handoff := $(FOUNDATION) $(FOUNDATION_COMBINE) $(call overlay_lib,Observation)
SWLIB_LIBS_livetext := $(FOUNDATION) $(FOUNDATION_COMBINE) $(APPKIT) $(call swift_fw_lib,Accessibility) $(call swift_fw_lib,VisionKit) $(LIBCONCURRENCY)
SWLIB_LIBS_locobs := $(FOUNDATION) $(FOUNDATION_COMBINE) $(call overlay_lib,Observation)
SWLIB_LIBS_network := $(FOUNDATION) $(call swift_fw_lib,Network)
SWLIB_LIBS_obsbehaviour := $(call overlay_lib,Observation)
SWLIB_LIBS_photosui := $(FOUNDATION) $(FOUNDATION_COMBINE) $(APPKIT) $(PHOTOSUI)
SWLIB_LIBS_storekit := $(FOUNDATION) $(FOUNDATION_COMBINE) $(APPKIT) $(call objc_fw_lib,StoreKit) $(LIBCONCURRENCY)
SWLIB_LIBS_smallswift := $(FOUNDATION) $(call swift_fw_lib,CryptoKit) $(call swift_fw_lib,Accessibility) $(call swift_fw_lib,Symbols)
SWLIB_SWIFTUI := $(FOUNDATION) $(APPKIT) $(call swift_fw_lib,Combine) $(call swift_fw_lib,SwiftUI) $(call overlay_lib,Observation)
SWLIB_LIBS_scrollbars := $(SWLIB_SWIFTUI)
SWLIB_LIBS_swiftui := $(SWLIB_SWIFTUI)
SWLIB_LIBS_swiftuigaps := $(SWLIB_SWIFTUI)
SWLIB_LIBS_swiftuimore := $(SWLIB_SWIFTUI)
SWLIB_LIBS_swiftuireg := $(SWLIB_SWIFTUI)
SWLIB_LIBS_scenes := $(SWLIB_SWIFTUI)
SWLIB_LIBS_openurl := $(SWLIB_SWIFTUI)
SWLIB_LIBS_toolbars := $(SWLIB_SWIFTUI)
SWLIB_LIBS_textstyles := $(SWLIB_SWIFTUI)
SWLIB_LIBS_shapestyles := $(SWLIB_SWIFTUI)
SWLIB_LIBS_quicklook = $(SWLIB_SWIFTUI) $(call objc_fw_lib,QuickLookUI) $(call swift_fw_lib,_QuickLook_SwiftUI)
SWLIB_LIBS_swiftuiactions = $(SWLIB_SWIFTUI) $(call late_swift_lib,UniformTypeIdentifiers)
SWLIB_LIBS_lists = $(SWLIB_LIBS_swiftuiactions)
SWLIB_LIBS_gestures = $(SWLIB_LIBS_swiftuiactions)
SWLIB_LIBS_mediatimes = $(FOUNDATION) $(FOUNDATION_COMBINE) $(call objc_fw_lib,AVFoundation) $(call late_swift_lib,CoreMedia) $(call late_swift_lib,AVFoundation) $(LIBCONCURRENCY)
SWLIB_LIBS_extensions = $(SWLIB_LIBS_swiftuiactions) $(foreach f,ExtensionFoundation ExtensionKit AppIntents,$(call swift_fw_lib,$(f)))
SWLIB_LIBS_controlstyles = $(SWLIB_LIBS_swiftuiactions)
SWLIB_LIBS_tipkit = $(SWLIB_SWIFTUI) $(call swift_fw_lib,TipKit) $(LIBCONCURRENCY)
SWLIB_LIBS_tables = $(SWLIB_LIBS_swiftuiactions)
SWLIB_LIBS_visionkit := $(FOUNDATION) $(APPKIT) $(call swift_fw_lib,VisionKit) $(LIBCONCURRENCY)
SWLIB_LIBS_uttype := $(FOUNDATION) $(call late_swift_lib,UniformTypeIdentifiers)
SWLIB_LIBS_webkit := $(FOUNDATION) $(FOUNDATION_COMBINE) $(APPKIT) $(call objc_fw_lib,WebKit) $(call late_swift_lib,WebKit) $(LIBCONCURRENCY)
swlib_libs = $(if $(filter $(1),$(SWLIB_BELOW_FOUNDATION)),,$(or $(SWLIB_LIBS_$(1)),$(FOUNDATION) $(FOUNDATION_COMBINE)))
$(BUILD)/tests/swiftlib/%: tests/swiftlib/%.swift tests/swiftlib/%.c $(LIBSWIFTCORE) $(OVERLAY_LIBS) tests/include/darwin.h $$(call swlib_libs,$$*)
	@mkdir -p $(dir $@)
	$(SWIFTC) $(call swift_target,$(call swlib_macos,$*)) -sdk $(SDKROOT) -resource-dir $(SWIFTRES) -I $(SWIFT_MODDIR) \
	    -module-name $(subst -,_,$*) -parse-as-library \
	    -Xfrontend -disable-implicit-string-processing-module-import \
	    -wmo $(SWIFT_FLAGS) -c -o $@.swift.o $<
	$(MACHO_CC) -target x86_64-apple-macos11 -O1 -ffreestanding -fno-builtin -fblocks -nostdinc \
	    -Itests/include -fno-stack-protector -c -o $@.o tests/swiftlib/$*.c
	$(call macho_program,$(call swlib_macos,$*)) -syslibroot $(FW_ROOT) $(LIBSWIFTCORE) $(OVERLAY_LIBS) $(call swlib_libs,$*) -o $@ $@.o $@.swift.o

TEST_ALL := $(TEST_FWBINS) $(TEST_BINS) $(TEST_CXXBINS) $(TEST_OBJCBINS) $(TEST_GOBINS) $(TEST_SWIFTBINS) $(TEST_SWLIBBINS)
test-bins: $(TEST_ALL)

check: $(BUILD)/mrun $(BUILD)/libbitten-exec.so $(FRAMEWORKS) $(METAL_TOOLS) $(TEST_ALL)
	tests/gen-tbd.sh
	BUILD=$(BUILD) tests/run.sh
	$(if $(HAVE_MACHO),BUILD=$(BUILD) tests/metal/staged.sh)
	$(if $(HAVE_MACHO),BUILD=$(BUILD) tests/metal/translate.sh)
	$(if $(HAVE_MACHO),BUILD=$(BUILD) tests/metal/vulkan.sh)
	$(if $(HAVE_MACHO),$(MAKE) BUILD=$(BUILD) $(LOADER_CHECKS) check-window-order check-x11-pixels check-x11-moves check-x11-menu)

# Each builds Mach-O files of its own and runs them.
LOADER_CHECKS := check-export-trie check-dlopen check-classic-relocs check-secure-transport check-certificate-revocation check-host-libraries check-heard check-pulseaudio check-sound-files check-plugins check-keychain-store check-corefoundation-alone check-provider-loading check-moved-swift-names check-app-scan
check-export-trie: SCRIPT := export_trie.py
check-dlopen: SCRIPT := dlopen_paths.py
check-moved-swift-names: SCRIPT := moved_swift_names.py
check-app-scan: SCRIPT := app_scan.py
check-app-scan: $(FOUNDATION)
check-classic-relocs: SCRIPT := classic_relocs.py
check-secure-transport: SCRIPT := secure_transport.py
check-certificate-revocation: SCRIPT := certificate_revocation.py
check-host-libraries: SCRIPT := host_libraries.py
check-heard: SCRIPT := heard.py
# The same by a real PulseAudio; skipped without it.
check-pulseaudio: SCRIPT := heard_pulseaudio.py
check-sound-files: SCRIPT := sound_files.py
check-sound-files: $(BUILD)/tests/media/sound_written $(BUILD)/tests/media/aac_written $(BUILD)/tests/media/asset_writer_aac \
                   $(BUILD)/tests/media/asset_writer_passthrough
check-keychain-store: SCRIPT := keychain_store.py
check-keychain-store: $(BUILD)/tests/foundation/keychain_items
check-plugins: SCRIPT := plugins.py
check-corefoundation-alone: SCRIPT := corefoundation_alone.py
check-corefoundation-alone: $(FOUNDATION)
check-provider-loading: SCRIPT := provider_loading.py
check-provider-loading: $(FOUNDATION)
check-plugins: $(FRAMEWORKS)
check-heard check-pulseaudio: $(BUILD)/tests/media/avfoundation_sound $(BUILD)/tests/media/avfoundation_aac $(BUILD)/tests/media/audio_player $(BUILD)/tests/media/audio_queue \
             $(BUILD)/tests/media/audio_engine $(BUILD)/tests/media/engine_input $(BUILD)/tests/media/system_sound $(BUILD)/tests/media/mp3_files $(BUILD)/tests/appkit/sound
$(LOADER_CHECKS): $(BUILD)/mrun $(BUILD)/sdk/libSystem.tbd
	python3 tests/loader/$(SCRIPT) $(BUILD)/mrun "$(MACHO_CC)" "$(MACHO_LD)" $(BUILD)/sdk

# Needs Xvfb, openbox, xprop, xev and xdotool; skipped without them.
check-window-order: $(BUILD)/mrun $(BUILD)/tests/display/window_order
	BUILD=$(BUILD) python3 tests/display/window_order.py
check-x11-pixels: $(BUILD)/mrun $(BUILD)/tests/display/x11_pixels
	BUILD=$(BUILD) python3 tests/display/x11_pixels.py
check-x11-moves: $(BUILD)/mrun $(BUILD)/tests/display/x11_moves
	BUILD=$(BUILD) python3 tests/display/x11_moves.py
check-x11-menu: $(BUILD)/mrun $(BUILD)/tests/display/menu_bar
	BUILD=$(BUILD) python3 tests/display/menu_bar.py

check-dmgx:
	python3 -m unittest discover -s tests/dmgx

check-compat:
	python3 -m unittest discover -s tests/compat

# Named last: every section has added its libraries by now.
all: $(FRAMEWORKS)

clean:
	rm -rf $(BUILD)

.PHONY: all clean check check-dmgx check-compat $(LOADER_CHECKS) test-bins
