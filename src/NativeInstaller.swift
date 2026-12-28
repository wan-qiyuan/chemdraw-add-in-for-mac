// SPDX-License-Identifier: Apache-2.0
import Foundation

class NativeInstaller {
    let root: URL
    let home: URL
    let hosts: [String]
    private(set) var installationIssues = [String]()
    private(set) var hostIssues = [String:String]()
    private(set) var deniedHosts = Set<String>()
    var copy: (URL,URL) throws -> Void = { source,target in
        // Replace only this manifest; retain every unrelated add-in.
        try Data(contentsOf:source).write(to:target,options:.atomic)
    }
    var verifyDirectory: (URL) throws -> Void = NativeInstaller.verifyDirectoryAccess
    static func verifyDirectoryAccess(_ directory:URL) throws {
        let probe = directory.appendingPathComponent(".setup-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at:probe) }
        let data = Data("ChemDraw Add-in for Mac setup".utf8)
        try data.write(to:probe,options:.atomic)
        try require(try Data(contentsOf:probe) == data,L("native.231",directory.path))
    }
    static func isAccessDenied(_ error:Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain && [NSFileReadNoPermissionError,NSFileWriteNoPermissionError].contains(error.code) { return true }
        if error.domain == NSPOSIXErrorDomain && [Int(EPERM),Int(EACCES)].contains(error.code) { return true }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError { return isAccessDenied(underlying) }
        return false
    }
    static func resetOfficeFileAccess(bundleIdentifier:String, run:(String,[String]) throws -> Void = { _ = try command($0,$1) }) throws {
        try require(!bundleIdentifier.isEmpty,L("native.232"))
        do { try run("/usr/bin/tccutil",["reset","SystemPolicyAppDataDetailed",bundleIdentifier]) }
        catch { throw ChemOfficeError(L("native.233",error.localizedDescription)) }
    }
    init(root:URL,home:URL = FileManager.default.homeDirectoryForCurrentUser,hosts:[String] = OfficeHost.names) {
        self.root = root; self.home = home; self.hosts = hosts.filter { NativePaths.officeBundles[$0] != nil }
    }
    func certificateTrusted(_ cert:URL) -> Bool {
        (try? command("/usr/bin/security",["verify-cert","-q","-c",cert.path,"-p","ssl","-s","localhost"])) != nil
    }
    func trustCertificate(_ cert:URL) throws {
        guard NativeParityConfig.installTrustRootEnabled else { return }
        try command("/usr/bin/security",["add-trusted-cert","-r","trustRoot","-p","ssl","-s","localhost","-k",home.appendingPathComponent("Library/Keychains/login.keychain-db").path,cert.path],timeout:300)
        try require(certificateTrusted(cert),L("native.234"))
    }
    func prepareTLS() throws -> URL {
        try require(NativeParityConfig.officeJsPanelEnabled,"Office.js panel is disabled.")
        let directory = NativePaths.work(root:root,home:home).appendingPathComponent("tls"), fm = FileManager.default
        try fm.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:directory.deletingLastPathComponent().path)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:directory.path)
        let cert = directory.appendingPathComponent("localhost.pem"), key = directory.appendingPathComponent("localhost-key.pem")
        if fm.fileExists(atPath:cert.path) && fm.fileExists(atPath:key.path) { return cert }
        let config = directory.appendingPathComponent("openssl.cnf")
        try """
        [req]
        distinguished_name=dn
        x509_extensions=ext
        prompt=no
        [dn]
        CN=ChemDraw Add-in for Mac Localhost
        O=ChemDraw Add-in for Mac Local Preview
        [ext]
        subjectAltName=DNS:localhost,IP:127.0.0.1
        basicConstraints=critical,CA:FALSE
        keyUsage=critical,digitalSignature,keyEncipherment
        extendedKeyUsage=serverAuth
        """.write(to:config,atomically:true,encoding:.utf8)
        try command("/usr/bin/openssl",["req","-x509","-newkey","rsa:2048","-nodes","-days","365","-keyout",key.path,"-out",cert.path,"-config",config.path])
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:key.path)
        try fm.setAttributes([.posixPermissions:0o644],ofItemAtPath:cert.path)
        return cert
    }
    func destinations() -> [URL] {
        hosts.map { home.appendingPathComponent("Library/Containers/\(NativePaths.officeBundles[$0]!)/Data/Documents/wef/chemoffice-for-mac.xml") }
    }
    private func manifest() throws -> Data? {
        guard NativeParityConfig.officeJsPanelEnabled else { return nil }
        return try NativeLocalization.officeManifest(Data(contentsOf:root.appendingPathComponent("office/addin/manifest.xml")))
    }
    private func isCurrent(_ host:String,_ target:URL,_ expected:Data?) -> Bool {
        let fm = FileManager.default
        if let expected {
            guard (try? Data(contentsOf:target)) == expected,
                  fm.isWritableFile(atPath:target.deletingLastPathComponent().path) else { return false }
        }
        guard let previews = try? NativePaths.officePreviews(host,home:home),
              (try? previews.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true,
              fm.isWritableFile(atPath:previews.path) else { return false }
        return true
    }
    func needsInstallation(version:String, installedVersion:String?) -> Bool {
        guard installedVersion == version else { return true }
        do {
            let expected = try manifest()
            return zip(hosts,destinations()).contains { !isCurrent($0,$1,expected) }
        } catch { return true }
    }
    func install(report:Bool = true, verifiedHosts:Set<String> = []) throws -> Bool {
        installationIssues.removeAll()
        hostIssues.removeAll()
        deniedHosts.removeAll()
        let expected = try manifest()
        let work = NativePaths.work(root:root,home:home)
        let source = work.appendingPathComponent("install/chemoffice-for-mac.xml")
        // Only reuse a successful write/read probe from this running app.
        let pending = zip(hosts,destinations()).filter { !verifiedHosts.contains($0) || !isCurrent($0,$1,expected) }
        if let expected {
            _ = try prepareTLS()
            if pending.isEmpty && !verifiedHosts.isEmpty { return true }
            try FileManager.default.createDirectory(at:source.deletingLastPathComponent(),withIntermediateDirectories:true)
            if (try? Data(contentsOf:source)) != expected { try expected.write(to:source,options:.atomic) }
        }
        for (host,target) in pending {
            var location = target
            do {
                if let expected {
                    try FileManager.default.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
                    try verifyDirectory(target.deletingLastPathComponent())
                    if (try? Data(contentsOf:target)) != expected { try copy(source,target) }
                    try require(try Data(contentsOf:target) == expected,L("native.235"))
                }
                // Prepare the sandbox exchange folder during setup, before any
                // synchronous Office insertion could open a permission dialog.
                let previews = try NativePaths.officePreviews(host,home:home)
                location = previews
                try FileManager.default.createDirectory(at:previews,withIntermediateDirectories:true)
                try verifyDirectory(previews)
                if report { print(expected == nil ? previews.path : L("native.236",target.path)) }
            } catch {
                let issue = "\(host): \(location.path) — \(error.localizedDescription)"
                hostIssues[host] = error.localizedDescription
                if Self.isAccessDenied(error) { deniedHosts.insert(host) }
                installationIssues.append(issue)
                if report { print(L("native.237",issue)) }
            }
        }
        if report {
            if !installationIssues.isEmpty { print(L("native.238")) }
        }
        return installationIssues.isEmpty
    }
    func check() {
        for target in NativeParityConfig.officeJsPanelEnabled ? destinations() : [] {
            do {
                let actual = try Data(contentsOf:target), expected = try NativeLocalization.officeManifest(Data(contentsOf:root.appendingPathComponent("office/addin/manifest.xml")))
                print(L("native.manifestResult",actual == expected ? L("native.manifestVerified") : L("native.manifestInvalid"),target.path))
            }
            catch let error as NSError where error.domain == NSCocoaErrorDomain && [NSFileReadNoPermissionError,NSFileWriteNoPermissionError].contains(error.code) { print(L("native.240",target.path)) }
            catch { print(L("native.241",target.path,error.localizedDescription)) }
        }
        for host in OfficeHost.allCases {
            do {
                guard let app = try OfficeResolver.resolve(host) else { continue }
                print(L("native.officeVersion",host.name,app.version ?? L("native.unknown")),app.url.path)
                if app.hasMASReceipt { print(L("native.243",host.name)) }
            } catch { print(error.localizedDescription); continue }
            if let previews = try? NativePaths.officePreviews(host.rawValue,home:home) {
                print(L("native.cacheResult",previews.path,FileManager.default.isWritableFile(atPath:previews.path) ? "" : L("native.cacheUnavailable")))
            }
        }
        if let app = ChemDrawApplication.installed().first { print(L("native.244",app.version,app.path)) }
        else { print(L("native.245")) }
        guard NativeParityConfig.officeJsPanelEnabled else { return }
        let cert = NativePaths.work(root:root,home:home).appendingPathComponent("tls/localhost.pem")
        if FileManager.default.fileExists(atPath:cert.path) {
            print(L("native.246") + (certificateTrusted(cert) ? L("native.247") : L("native.248")))
            print(L("native.249") + ((try? command("/usr/bin/curl",["--noproxy","*","--silent","--fail","--max-time","3","--cacert",cert.path,"https://localhost:17524/api/status"])) != nil ? L("native.running") : L("native.250")))
        }
    }
}
