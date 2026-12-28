#!/bin/sh
# The compute, draw, render and compiled tests through the host's Vulkan driver, which may be
# Mesa's for the processor, with the validation layer's word on each call.
# And without a driver: the processor renderer draws them.
set -eu
cd "$(dirname "$0")/../.."
B=$(cd "${BUILD:-build}" && pwd)
export BITTEN_DISPLAY=browser BITTEN_METAL_DEBUG=1 BITTEN_METAL=vulkan
run() { out=$(timeout 120 "$B/mrun" "$B/tests/metal/$1" 2>&1) || { fail "$1"; }; echo "$out" | grep -q "^$1 ok" || fail "$1"; }
fail() { echo "FAIL tests/metal/vulkan.sh: $1"; echo "$out" | grep -v '^metal:' | sed 's/^/     /' | tail -20; exit 1; }

export VK_DRIVER_FILES=/nonexistent VK_ICD_FILENAMES=/nonexistent
run draw
! echo "$out" | grep -q 'drawing with Vulkan' || fail "a device without a driver"
unset VK_DRIVER_FILES VK_ICD_FILENAMES

export BITTEN_VULKAN_VALIDATE=1
for test in compute draw render compiled; do
    run $test
    device=$(echo "$out" | sed -n 's/^metal: drawing with Vulkan on //p')
    [ -n "$device" ] || { echo "skip tests/metal/vulkan.sh: no Vulkan device"; exit 0; }
    ! echo "$out" | grep -q '^vulkan:' || fail "$test, validation"
done
echo "ok   tests/metal/vulkan.sh ($device)"
