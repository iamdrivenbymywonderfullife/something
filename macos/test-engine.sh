#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [ ! -f build/Resources/catalog.json ]; then python3 prepare.py build/Resources; fi
xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos12.0" Sources/{Library,Motion,Pointers,Stage}.swift Tests/Engine.swift -o build/check-engine
./build/check-engine build/Resources
