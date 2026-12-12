#!/bin/bash
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../MealMirror.swiftpm"
if [[ $# == 1 && "$1" == --prepare-only ]]; then
    exec python3 -B "$here/pin-test.py" --prepare-only
elif [[ $# != 0 ]]; then
    echo "Usage: bash checks/practice/run.sh [--prepare-only]" >&2
    exit 2
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/MealMirror-Amount.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
/usr/bin/xcrun --sdk macosx swiftc -j1 -parse-as-library \
    "$app/MealCore/CheckedAmount.swift" \
    "$app/MealCore/PhotoNamePolicy.swift" \
    "$app/PhotoNameReview.swift" \
    "$here/AmountSafety58.swift" -o "$work/AmountSafety58"
"$work/AmountSafety58"
python3 -B "$here/pin-test.py"
