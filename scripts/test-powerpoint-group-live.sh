#!/bin/zsh
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
PROJECT_DIR="${0:A:h:h}"
cd "$PROJECT_DIR"
VFS=($(zsh "$PROJECT_DIR/scripts/swift-vfs.sh"))
xcrun swiftc "${VFS[@]}" -O -whole-module-optimization src/NativeLocalization.swift src/NativeStrings.swift src/OfficeHost.swift src/NativeExcelSelection.swift src/NativePaths.swift src/NativeCore.swift src/NativeOLE.swift src/PhysicalGeometry.swift src/WindowsOLEProfiles.swift src/ChemDrawDiscovery.swift src/VectorScene.swift src/NativeEMF.swift src/NativePDFVector.swift src/NativeAutomation.swift src/NativeBridge.swift src/NativeSavedChanges.swift tests/native/PowerPointGroupLiveTests.swift -o build/test-powerpoint-group-live -framework Cocoa
build/test-powerpoint-group-live "$@"
