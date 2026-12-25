#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]]; then
  echo "The iOS app build requires macOS and Xcode 26. Use WSL for protocol tests." >&2
  exit 1
fi
for tool in python3 git rustup cargo xcodegen xcodebuild; do
  command -v "$tool" >/dev/null || { echo "Missing build tool: $tool" >&2; exit 1; }
done
# Drain all output: grep -q can close the pipe before xcodebuild writes its
# build-number line, which makes xcodebuild crash under pipefail.
xcodebuild -version | grep -E '^Xcode 26(\.|$)' >/dev/null || { echo 'Select Xcode 26 with xcode-select.' >&2; exit 1; }
# Modified to test the replay practice additions before the device build.
bash Scripts/test-royale.sh
python3 Scripts/test-bootstrap.py
python3 Scripts/bootstrap.py
# Adapt deployment declarations in this disposable CI checkout only.
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  sed -i '' 's/27/26/g;s/rg -q/grep -Eq/g' .build/devicehub/Scripts/{build,verify}-protocol-xcframework.sh
  sed -i '' 's/"27.0"/"26.0"/g' project.yml Runtime/Package.swift
  sed -i '' 's/swift-tools-version: 6.4/swift-tools-version: 6.2/;s/\.iOS(\.v27)/.iOS(.v26)/' .build/devicehub/Packages/DeviceHubKit/Package.swift
  # Older Swift compilers need an explicit typed throw on the default closure.
  sed -i '' 's/throws(NativeSessionFailure) -> Void = { _ in/throws(NativeSessionFailure) -> Void = { (_: NativeRemoteSessionRequest) async throws(NativeSessionFailure) -> Void in/' .build/devicehub/Packages/DeviceHubKit/Sources/DeviceHubTransport/NativeSessionLifecycle.swift
fi
export RUSTUP_TOOLCHAIN=1.95.0
rustup toolchain install "$RUSTUP_TOOLCHAIN" --profile minimal
rustup target add --toolchain "$RUSTUP_TOOLCHAIN" aarch64-apple-ios aarch64-apple-ios-sim
bash Scripts/build-glide-pairing.sh
xcodegen generate --spec project.yml
xcodebuild -resolvePackageDependencies -project CellUseDemo.xcodeproj -scheme CellUseDemo
# This compiles the actual device target without importing any signing credentials.
xcodebuild -project CellUseDemo.xcodeproj -scheme CellUseDemo \
  -skipMacroValidation -continueBuildingAfterErrors \
  -configuration Debug -destination 'generic/platform=iOS' \
  -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
echo 'Unsigned device app: .build/DerivedData/Build/Products/Debug-iphoneos/CellUseDemo.app'
python3 Scripts/package-unsigned.py
echo 'For installation, open CellUseDemo.xcodeproj and select your signing team and connected iPhone.'
# Run integration tests after packaging so a failed host-only diagnostic can be
# investigated on the phone. Failure still fails this script and the CI job.
swift test
swift test --package-path Runtime
