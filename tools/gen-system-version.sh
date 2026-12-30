#!/bin/sh
# Emit /System/Library/CoreServices/SystemVersion.plist for the macOS version
# src/libsystem/sys.c presents.
set -eu
defined() { sed -n "s/^#define $1 \"\(.*\)\"$/\1/p" "$2"; }
version=$(defined OS_PRODUCT_VERSION "$1")
build=$(defined OS_BUILD "$1")
test -n "$version" && test -n "$build"
cat <<END
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>ProductBuildVersion</key>
	<string>$build</string>
	<key>ProductName</key>
	<string>macOS</string>
	<key>ProductUserVisibleVersion</key>
	<string>$version</string>
	<key>ProductVersion</key>
	<string>$version</string>
</dict>
</plist>
END
