#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
python3 prepare.py build/Resources
flags=(-swift-version 5 -parse-as-library)
if [[ "${1:-}" = "--test" ]]; then
    echo "Swift compile $(uname -m)"
    xcrun swiftc "${flags[@]}" -D STUDIO_TEST -target "$(uname -m)-apple-macos12.0" Sources/*.swift Tests/Window.swift -o build/check-window
    echo "Swift compilation complete"
    python3 -u Tests/check_window.py
    exit 0
fi
base="build/动态鼠标.app"
mkdir -p "$base/Contents/MacOS" "$base/Contents/Resources"
cp Info.plist "$base/Contents/Info.plist"
plutil -lint "$base/Contents/Info.plist"
ditto build/Resources "$base/Contents/Resources"
for arch in arm64 x86_64; do
    echo "Compiling $arch"
    xcrun swiftc "${flags[@]}" -O -whole-module-optimization -target "$arch-apple-macos12.0" Sources/*.swift -o "build/Pointer-$arch"
done
exe="$base/Contents/MacOS/AnimatedPointer"
xcrun lipo -create build/Pointer-arm64 build/Pointer-x86_64 -output "$exe"
chmod 755 "$exe"
xcrun lipo "$exe" -verify_arch arm64 x86_64
xcrun lipo -info "$exe"
codesign --force --sign - --timestamp=none "$base"
codesign --verify --deep --strict --verbose=2 "$base"
zip="build/animated-pointer-macos-1.0.0.zip"
ditto -c -k --norsrc --keepParent "$base" "$zip"
mkdir -p build/unpacked
ditto -x -k "$zip" build/unpacked
codesign --verify --deep --strict "build/unpacked/动态鼠标.app"
test -x "build/unpacked/动态鼠标.app/Contents/MacOS/AnimatedPointer"
if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
    xcrun swiftc -swift-version 5 -parse-as-library Tests/Launch.swift -o build/check-launch
    ./build/check-launch "build/unpacked/动态鼠标.app/Contents/MacOS/AnimatedPointer"
fi
(cd build && shasum -a 256 animated-pointer-macos-1.0.0.zip > macOS-SHA256.txt)
echo "Universal app $(xcrun lipo -archs "$exe") signed ad hoc and verified. $(cat build/macOS-SHA256.txt)"
