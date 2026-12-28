#!/bin/zsh
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
PROJECT_DIR="${0:A:h:h}"
cd "$PROJECT_DIR"
mkdir -p build
VFS=($(zsh "$PROJECT_DIR/scripts/swift-vfs.sh"))
xcrun swiftc "${VFS[@]}" -O src/NativeLocalization.swift src/NativeStrings.swift src/OfficeHost.swift src/NativeExcelSelection.swift src/NativePaths.swift src/NativeCore.swift src/NativeOLE.swift src/PhysicalGeometry.swift src/WindowsOLEProfiles.swift src/ChemDrawDiscovery.swift src/VectorScene.swift src/NativeEMF.swift src/NativePDFVector.swift src/NativeAutomation.swift src/NativeBridge.swift src/NativeSavedChanges.swift tests/native/ScienceOLEStressTests.swift -o build/test-science-ole-stress -framework Cocoa
build/test-science-ole-stress "$@"
