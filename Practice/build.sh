#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
src=../Examples/CellUseDemo
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
target=arm64-apple-ios26.0
app=Payload/ReplayPractice.app
mkdir -p "$app"
xcrun clang -target "$target" -isysroot "$sdk" -O2 -c "$src/RoyaleVision.c" -o vision.o
xcrun swiftc -sdk "$sdk" -target "$target" -swift-version 6 -parse-as-library \
  -import-objc-header "$src/RoyaleVision.h" -module-name ReplayPractice \
  PracticeApp.swift "$src"/{RoyalePractice,RoyaleSettings,PracticeRecording,SkydiveRenderer}.swift \
  vision.o -o "$app/ReplayPractice"
cp ../LICENSE ../NOTICE "$app/"
xcrun actool "$src/App.xcassets" --compile "$app" --platform iphoneos --target-device iphone \
  --app-icon AppIcon --minimum-deployment-target 26.0 --output-partial-info-plist icons.plist
python3 - <<'PY'
import plistlib
with open('icons.plist','rb') as f:
    info=plistlib.load(f)
info.update(CFBundleIdentifier='local.skydive.replaypractice', CFBundleName='ReplayPractice',
    CFBundleDisplayName='Replay Practice', CFBundleExecutable='ReplayPractice',
    CFBundleVersion='1',CFBundleShortVersionString='1.0',CFBundlePackageType='APPL',
    CFBundleInfoDictionaryVersion='6.0',CFBundleSupportedPlatforms=['iPhoneOS'],
    LSRequiresIPhoneOS=True, DTPlatformName='iphoneos',MinimumOSVersion='26.0',
    UIDeviceFamily=[1],UILaunchScreen={},UISupportedInterfaceOrientations=['UIInterfaceOrientationPortrait'],
    UIApplicationSceneManifest={'UIApplicationSupportsMultipleScenes':False,'UISceneConfigurations':{}})
with open('Payload/ReplayPractice.app/Info.plist','wb') as f:
    plistlib.dump(info,f)
PY
zip -qry Replay-Practice-unsigned.ipa Payload
unzip -tq Replay-Practice-unsigned.ipa
