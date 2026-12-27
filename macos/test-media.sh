#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
python3 prepare.py build/Resources
xcrun swiftc -parse-as-library -swift-version 5 Tests/CheckArt.swift -o build/check-art
./build/check-art build/Resources
