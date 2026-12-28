// SPDX-License-Identifier: Apache-2.0
import AppKit

struct OfficeResolver {
    struct Installation {
        let url: URL
        let version: String?
        let hasMASReceipt: Bool
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    // Absence is normal for a host the user hasn't installed. Broken installs
    // need a separate, actionable setup status.
    static func resolve(_ host: OfficeHost) throws -> Installation? {
        let candidate = NSRunningApplication.runningApplications(withBundleIdentifier:host.bundle).first?.bundleURL
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier:host.bundle)
        return try inspect(host, candidate:candidate, applications:URL(fileURLWithPath:"/Applications"))
    }

    static func inspect(_ host: OfficeHost, candidate: URL?, applications: URL) throws -> Installation? {
        let fm = FileManager.default
        let standard = applications.appendingPathComponent("Microsoft \(host.name).app")
        var url = candidate ?? standard
        if !fm.fileExists(atPath:url.path) {
            if fm.fileExists(atPath:standard.path) { url = standard }
            else if candidate == nil { return nil }
        }
        let marker = url.appendingPathComponent("Contents/Resources/real_app_path.txt")
        if fm.fileExists(atPath:marker.path) {
            guard let path = try? String(contentsOf:marker,encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines),
                  path.hasPrefix("/") else {
                throw Failure(message:"Repair the AppPorts shortcut for \(host.name) at \(url.path).")
            }
            url = URL(fileURLWithPath:path)
        }
        url = url.resolvingSymlinksInPath()
        guard fm.fileExists(atPath:url.path) else {
            throw Failure(message:"\(host.name) is missing at \(url.path). Mount the volume or repair the AppPorts shortcut, then retry.")
        }
        let plist = url.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf:plist),
              let info = try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],
              info["CFBundleIdentifier"] as? String == host.bundle,
              let executable = info["CFBundleExecutable"] as? String, !executable.isEmpty,
              !executable.contains("/"), executable != ".", executable != ".." else {
            throw Failure(message:"Invalid \(host.name) bundle at \(url.path). Repair the shortcut or reinstall Microsoft \(host.name).")
        }
        let binary = url.appendingPathComponent("Contents/MacOS/\(executable)")
        guard fm.isExecutableFile(atPath:binary.path),
              (try? binary.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true else {
            throw Failure(message:"Missing or unusable executable at \(binary.path). Reinstall Microsoft \(host.name).")
        }
        return Installation(url:url,version:info["CFBundleShortVersionString"] as? String,
                            hasMASReceipt:fm.fileExists(atPath:url.appendingPathComponent("Contents/_MASReceipt/receipt").path))
    }
}
