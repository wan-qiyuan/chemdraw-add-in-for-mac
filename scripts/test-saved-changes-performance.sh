#!/bin/zsh
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p build
VFS=($(zsh "scripts/swift-vfs.sh"))
xcrun swiftc "${VFS[@]}" -O src/{NativeLocalization,OfficeHost,NativeExcelSelection,NativeStrings,NativePaths,NativeCore,NativeOLE,PhysicalGeometry,WindowsOLEProfiles}.swift \
    "${CFM_OBSERVER_SOURCE:-src/NativeSavedChanges.swift}" tests/native/SavedChangesPerformance.swift \
    -framework Cocoa -o build/test-saved-changes-performance
build/test-saved-changes-performance
