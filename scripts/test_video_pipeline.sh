#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
for src in desktop/common/tests/latest_frame_test.cpp desktop/macos/tests/annex_b_test.cpp; do
    "${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror -fsanitize=address,undefined \
        -Idesktop/common/include "$src" -o "$build/test"
    "$build/test"
    echo "PASS $src"
done
