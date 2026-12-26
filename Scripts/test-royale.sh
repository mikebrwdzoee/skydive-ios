#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Check every screen, including the app lifecycle callback outside the coach.
if grep -En 'allowTaps|spokenTips|crownline[.](auto|tips)|Allow automatic taps|Speak automatic tips' Examples/CellUseDemo/*.swift; then
    echo "Unexpected switch or saved preference for automatic coaching" >&2
    exit 1
fi
echo "PASS: no coach switches or saved preference resets"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cc -std=c11 -O2 -Wall -Wextra -Werror Scripts/test-royale.c Examples/CellUseDemo/RoyaleVision.c -o "$tmp/test-royale"
"$tmp/test-royale"
if [[ $(uname -s) == Darwin ]]; then
  app=Examples/CellUseDemo
  xcrun clang -c "$app/RoyaleVision.c" -o "$tmp/vision.o"
  xcrun swiftc -swift-version 6 -parse-as-library -import-objc-header "$app/RoyaleVision.h" \
    "$app/RoyalePractice.swift" "$app/SkydiveRenderer.swift" "$app/TowerState.swift" "$app/MatchLifecycle.swift" Examples/SharedBrand/SessionNote.swift \
    "$app/PushPlan.swift" "$app/ArenaPlacement.swift" Examples/SharedBrand/ArenaCue.swift \
    Scripts/PracticeChecks.swift "$tmp/vision.o" -o "$tmp/check-practice"
  "$tmp/check-practice"
fi
