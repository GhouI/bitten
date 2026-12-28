#!/bin/sh
# Metal on this machine's graphics card: is it right, and how fast?
#
#     tests/metal/card.sh [part of the card's name]
#
# Runs the Metal tests on the card, with the validation layer when there is
# one, and then times full passes on the card and on the processor renderer.
# `make` builds what it needs; BUILD is the build directory.
set -u
cd "$(dirname "$0")/../.."
B=$(cd "${BUILD:-build}" && pwd)
card=${1:-vulkan}
export BITTEN_DISPLAY=browser
ok=0
run() { BITTEN_METAL=$card "$@" "$B/mrun" "$B/tests/metal/$test" 2>&1; }

for test in compute draw render compiled; do
    [ -f "$B/tests/metal/$test" ] || { echo "make $B/tests/metal/$test first"; exit 2; }
    out=$(run env BITTEN_METAL_DEBUG=1 BITTEN_VULKAN_VALIDATE=1)
    device=$(echo "$out" | sed -n 's/^metal: drawing with Vulkan on //p')
    if [ -z "$device" ]; then           # perhaps for want of the validation layer
        out=$(run env BITTEN_METAL_DEBUG=1)
        device=$(echo "$out" | sed -n 's/^metal: drawing with Vulkan on //p')
        layer=" (no validation layer)"
    fi
    if [ -z "$device" ]; then
        echo "no card that Metal can draw with:"
        echo "$out" | grep '^metal: Vulkan device' || echo "  no Vulkan driver"
        exit 1
    fi
    [ "$test" = compute ] && echo "card: $device${layer-}"
    if echo "$out" | grep -q "^$test ok" && ! echo "$out" | grep -q '^vulkan:'; then echo "ok   $test"; continue; fi
    echo "FAIL $test"
    echo "$out" | grep -v '^metal:' | head -20 | sed 's/^/     /'
    ok=1
done

test=render
for card in "$card" software; do
    for i in 1 2 3; do run env; done | sed -n 's/^render: a \(.*\) pass takes \(.*\) ms$/\2 \1/p' | sort -n | head -1 |
        while read -r ms size; do echo "$size pass: $ms ms ($card)"; done
done
exit $ok
