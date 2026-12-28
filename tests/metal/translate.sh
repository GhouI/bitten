#!/bin/sh
# The shaders of the compute and draw tests, translated to SPIR-V for a
# graphics card. spirv-val checks each result where it is installed.
set -eu
cd "$(dirname "$0")/../.."
B=$(cd "${BUILD:-build}" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
val=$(command -v spirv-val || true)
fail() { echo "FAIL tests/metal/translate.sh: $1"; [ ! -s "$2" ] || sed 's/^/     /' "$2" | tail -20; exit 1; }
n=0
for test in compute draw; do
    mkdir "$t/$test"
    BITTEN_DISPLAY=browser BITTEN_METAL_DUMP="$t/$test" timeout 120 "$B/mrun" "$B/tests/metal/$test" >"$t/log" 2>&1 || fail "$test" "$t/log"
    for source in "$t/$test"/*.metal; do
        # one of them is there for its error
        ! grep -q 'float x = nothing;' "$source" || continue
        out="$t/out-$test-$(basename "$source" .metal)"
        python3 tools/metal/source.py --gpu -DVALUE=7 "$source" "$out" "$t" "${BITTEN_CLANG:-clang}" >"$t/log" 2>&1 || fail "$source" "$out/error.txt"
        ls "$out"/*.spv >/dev/null 2>&1 || fail "nothing from $source" "$t/log"
        for spv in "$out"/*.spv; do
            [ -z "$val" ] || "$val" --target-env vulkan1.3 --scalar-block-layout "$spv" >"$t/log" 2>&1 || fail "$(basename "$spv")" "$t/log"
            n=$((n+1))
        done
    done
done
echo "ok   tests/metal/translate.sh ($n shaders${val:+, valid})"
