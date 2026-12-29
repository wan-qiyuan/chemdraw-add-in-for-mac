#!/bin/zsh
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p build
export CLANG_MODULE_CACHE_PATH="$PWD/build/module-cache"
VFS=($(zsh scripts/swift-vfs.sh))
xcrun swiftc -O "${VFS[@]}" src/{NativeLocalization,NativeStrings,OfficeHost,NativeExcelSelection,NativeCore,NativeOLE,PhysicalGeometry,WindowsOLEProfiles,VectorScene,NativePDFVector,NativeEMF}.swift tests/native/EMFChecks.swift tests/native/PDFTestSupport.swift tools/emf-spike.swift -o build/emf-spike -framework Cocoa
