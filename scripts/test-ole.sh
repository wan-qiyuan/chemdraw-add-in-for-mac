#!/bin/zsh
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
PROJECT_DIR="${0:A:h:h}"
mkdir -p "$PROJECT_DIR/build"
export CLANG_MODULE_CACHE_PATH="$PROJECT_DIR/build/module-cache"
export TMPDIR="$PROJECT_DIR/build/"
VFS=($(zsh "$PROJECT_DIR/scripts/swift-vfs.sh"))
xcrun swiftc -O "${VFS[@]}" "$PROJECT_DIR/src/NativeLocalization.swift" "$PROJECT_DIR/src/NativeStrings.swift" "$PROJECT_DIR/src/OfficeHost.swift" "$PROJECT_DIR/src/NativeExcelSelection.swift" "$PROJECT_DIR/src/NativeCore.swift" "$PROJECT_DIR/src/NativeOLE.swift" "$PROJECT_DIR/src/PhysicalGeometry.swift" "$PROJECT_DIR/src/WindowsOLEProfiles.swift" "$PROJECT_DIR/src/VectorScene.swift" "$PROJECT_DIR/src/NativeEMF.swift" "$PROJECT_DIR/tests/native/EMFChecks.swift" "$PROJECT_DIR/tests/native/OLETests.swift" -o "$PROJECT_DIR/build/test-ole" -framework Cocoa
cd "$PROJECT_DIR"
"$PROJECT_DIR/build/test-ole"
[[ "${CFM_PURE_SWIFT:-0}" == 1 ]] && exit 0
/usr/bin/osacompile -o "$PROJECT_DIR/build/powerpoint-ole-adapter.scpt" "$PROJECT_DIR/office/powerpoint/adapter.applescript"
