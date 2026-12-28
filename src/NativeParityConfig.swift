// SPDX-License-Identifier: Apache-2.0
import Foundation

enum NativeParityConfig {
    static let officeJsPanelEnabled = ProcessInfo.processInfo.environment["CFM_ENABLE_OFFICE_JS"] == "1"
    static let autoUpdatesEnabled = ProcessInfo.processInfo.environment["CFM_ENABLE_AUTO_UPDATE"] == "1"
    static let installTrustRootEnabled = officeJsPanelEnabled
    static let updatesDisabled = "Disabled in local Windows-Parity build"
}
