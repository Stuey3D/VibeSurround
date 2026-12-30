#!/bin/bash
# Builds the Dolby Atmos decoder, OpenJOC (Apache 2.0), as a library for VibeSurround. Usage: openjoc-build.sh <empty output folder>   Needs Rust and the network.
# Their exact commit with our three small fixes (openjoc.patch); without its headphone data, which we do not use: VibeSurround has its own room.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); mkdir -p "$1"; OUT=$(cd "$1" && pwd); BASE=c83d102
git clone -q "${OPENJOC:-https://github.com/chyinan/OpenJOC.git}" "$OUT/src"; cd "$OUT/src"; git checkout -q $BASE; git apply "$HERE/openjoc.patch"
MACOSX_DEPLOYMENT_TARGET=13.0 nice cargo build --release --locked -p openjoc-capi --no-default-features > "$OUT/build.log" 2>&1 || { tail -20 "$OUT/build.log"; exit 1; }
cp target/release/libopenjoc_capi.a "$OUT/"; cmp -s crates/openjoc-capi/include/openjoc.h "$HERE/openjoc.h" || { echo "openjoc.h is not the one we have"; exit 1; }; echo "built $OUT/libopenjoc_capi.a"
