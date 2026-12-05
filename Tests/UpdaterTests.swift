import CryptoKit
import Foundation

@discardableResult
private func sh(_ tool: String, _ arguments: [String]) -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return false }
    process.waitUntilExit()
    return process.terminationStatus == 0
}

/// A throwaway world for the updater: an "installed" app, and a release (archive, signature
/// and feed) served from file URLs. Nothing here touches the network or the real app.
private struct UpdateFixture {
    let root: URL
    let installed: URL
    let key = Curve25519.Signing.PrivateKey()
    let bundleID = "com.example.hyperstats-tests"

    init() {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("hyperstats-update-tests-\(UUID().uuidString)", isDirectory: true)
        installed = root.appendingPathComponent("installed/HyperStats.app", isDirectory: true)
        makeApp(at: installed, version: "1.0.0")
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }

    var config: UpdateConfig {
        UpdateConfig(feedURL: root.appendingPathComponent("feed.json"), publicKey: key.publicKey.rawRepresentation.base64EncodedString(),
                     bundleID: bundleID, currentVersion: AppVersion("1.0.0")!, appURL: installed)
    }

    /// A minimal signed app bundle whose executable is a copy of this test binary.
    func makeApp(at app: URL, version: String, bundleID id: String? = nil, sign: Bool = true) {
        let fm = FileManager.default
        try? fm.createDirectory(at: app.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        let info: [String: Any] = ["CFBundleIdentifier": id ?? bundleID, "CFBundleShortVersionString": version,
                                   "CFBundleExecutable": "HyperStats", "CFBundlePackageType": "APPL", "CFBundleName": "HyperStats"]
        (info as NSDictionary).write(to: app.appendingPathComponent("Contents/Info.plist"), atomically: true)
        try? fm.copyItem(atPath: CommandLine.arguments[0], toPath: app.appendingPathComponent("Contents/MacOS/HyperStats").path)
        if sign { sh("/usr/bin/codesign", ["--force", "--sign", "-", app.path]) }
    }

    /// Publishes a release advertising `tag`. The other parameters build the ways it can be wrong.
    func publish(tag: String, appVersion: String? = nil, bundleID id: String? = nil, signWith signer: Curve25519.Signing.PrivateKey? = nil,
                 tamper: Bool = false, breakCodeSignature: Bool = false, prerelease: Bool = false, withSignature: Bool = true) -> ReleaseInfo? {
        let fm = FileManager.default
        let stage = root.appendingPathComponent("stage-\(UUID().uuidString)", isDirectory: true)
        let app = stage.appendingPathComponent("HyperStats.app", isDirectory: true)
        makeApp(at: app, version: appVersion ?? String(tag.dropFirst()), bundleID: id)
        if breakCodeSignature {
            try? Data("changed after signing".utf8).write(to: app.appendingPathComponent("Contents/Info.plist"))
            (["CFBundleIdentifier": id ?? bundleID, "CFBundleShortVersionString": appVersion ?? String(tag.dropFirst()),
              "CFBundleExecutable": "HyperStats", "CFBundlePackageType": "APPL", "CFBundleName": "Changed"] as NSDictionary)
                .write(to: app.appendingPathComponent("Contents/Info.plist"), atomically: true)
        }
        let release = root.appendingPathComponent("release-\(tag)", isDirectory: true)
        try? fm.removeItem(at: release)
        try? fm.createDirectory(at: release, withIntermediateDirectories: true)
        let zip = release.appendingPathComponent(ReleaseInfo.archiveName)
        sh("/usr/bin/ditto", ["-c", "-k", "--keepParent", app.path, zip.path])
        var archive = (try? Data(contentsOf: zip)) ?? Data()
        let signature = (try? (signer ?? key).signature(for: archive))?.base64EncodedString() ?? ""
        if tamper {
            archive.append(0)
            try? archive.write(to: zip)
        }
        let sig = release.appendingPathComponent(ReleaseInfo.signatureName)
        try? Data((signature + "\n").utf8).write(to: sig)

        var assets: [[String: Any]] = [["name": ReleaseInfo.archiveName, "browser_download_url": zip.absoluteString],
                                       ["name": "HyperStats.dmg", "browser_download_url": "https://example.com/HyperStats.dmg"]]
        if withSignature { assets.append(["name": ReleaseInfo.signatureName, "browser_download_url": sig.absoluteString]) }
        let json: [String: Any] = ["tag_name": tag, "html_url": "https://example.com/releases/\(tag)", "draft": false,
                                   "prerelease": prerelease, "assets": assets]
        try? JSONSerialization.data(withJSONObject: json).write(to: config.feedURL)
        return ReleaseInfo(json: json)
    }

    var installedVersion: String? {
        (NSDictionary(contentsOf: installed.appendingPathComponent("Contents/Info.plist")) as? [String: Any])?["CFBundleShortVersionString"] as? String
    }
}

private func failure(_ body: () async throws -> Void) async -> UpdateError? {
    do {
        try await body()
        return nil
    } catch {
        return error as? UpdateError
    }
}

private func isBadArchive(_ error: UpdateError?) -> Bool {
    if case .badArchive = error { return true }
    return false
}

@MainActor
func updaterTests() async {
    updaterLogicTests()
    await updaterInstallTests()
}

@MainActor
private func updaterLogicTests() {
    Expect.suite("apps that cannot replace themselves say so") {
        for path in ["/private/var/folders/x/AppTranslocation/ABC/d/HyperStats.app", "/Volumes/HyperStats/HyperStats.app"] {
            do {
                try Updater.checkReplaceable(URL(fileURLWithPath: path))
                Expect.yes(false, "\(path) should not be replaceable")
            } catch {
                if case .cannotReplace = error as? UpdateError {} else { Expect.yes(false, "wrong error for \(path)") }
            }
        }
    }

    Expect.suite("update settings default on for checks and off for installs") {
        Expect.equal(AppSettings().autoCheckUpdates, true)
        Expect.equal(AppSettings().autoInstallUpdates, false)
        let old = try? JSONDecoder().decode(AppSettings.self, from: Data(#"{"wallet":""}"#.utf8))
        Expect.equal(old?.autoCheckUpdates, true)
        Expect.equal(old?.autoInstallUpdates, false)
    }

    Expect.suite("versions parse and compare") {
        Expect.equal(AppVersion("1.2.3")?.numbers, [1, 2, 3])
        Expect.equal(AppVersion("v1.2.3")?.description, "1.2.3")
        Expect.equal(AppVersion(" 2.0 \n")?.numbers, [2, 0])
        Expect.equal(AppVersion("v1.3.0-beta.1")?.prerelease, "beta.1")
        for bad in ["", "v", "abc", "1..2", "1.x", "1.2.3.4.5", "1.2-", "-1.2", "1.-2"] {
            Expect.yes(AppVersion(bad) == nil, "\(bad) should not parse")
        }
        func v(_ s: String) -> AppVersion { AppVersion(s)! }
        Expect.yes(v("1.0.0") < v("1.0.1"))
        Expect.yes(v("1.9.0") < v("1.10.0"))
        Expect.yes(v("1.2") < v("1.2.1"))
        Expect.yes(v("1.2") == v("1.2.0"))
        Expect.yes(v("2.0.0") > v("1.99.99"))
        Expect.yes(v("1.3.0-beta.1") < v("1.3.0"))
        Expect.yes(v("1.3.0-beta.2") < v("1.3.0-beta.10"))
        Expect.yes(v("1.3.0-beta.1") > v("1.2.9"))
        let one = v("1.0.0"), alsoOne = v("v1.0.0")
        Expect.yes(!(one < alsoOne) && !(alsoOne < one) && one == alsoOne)
    }

    Expect.suite("release parsing wants a stable release with a signed archive") {
        let fixture = UpdateFixture()
        defer { fixture.cleanUp() }
        let release = fixture.publish(tag: "v1.2.0")
        Expect.equal(release?.version.description, "1.2.0")
        Expect.equal(release?.pageURL.absoluteString, "https://example.com/releases/v1.2.0")
        Expect.equal(release?.archiveURL.lastPathComponent, "HyperStats.zip")
        Expect.equal(release?.signatureURL.lastPathComponent, "HyperStats.zip.sig")
        Expect.yes(fixture.publish(tag: "v1.2.0", prerelease: true) == nil)
        Expect.yes(fixture.publish(tag: "v1.2.0-beta.1") == nil)
        Expect.yes(fixture.publish(tag: "v1.2.0", withSignature: false) == nil)
        Expect.yes(fixture.publish(tag: "nightly") == nil)
        Expect.yes(ReleaseInfo(json: [:]) == nil)
    }

    Expect.suite("signatures") {
        let key = Curve25519.Signing.PrivateKey(), other = Curve25519.Signing.PrivateKey()
        let data = Data("HyperStats".utf8)
        let publicKey = key.publicKey.rawRepresentation.base64EncodedString()
        let signature = (try? key.signature(for: data))?.base64EncodedString() ?? ""
        Expect.yes(Updater.isValid(signature: signature, of: data, publicKey: publicKey))
        Expect.yes(Updater.isValid(signature: signature + "\n", of: data, publicKey: publicKey))
        Expect.yes(!Updater.isValid(signature: signature, of: Data("HyperStatz".utf8), publicKey: publicKey))
        Expect.yes(!Updater.isValid(signature: signature, of: data, publicKey: other.publicKey.rawRepresentation.base64EncodedString()))
        Expect.yes(!Updater.isValid(signature: "", of: data, publicKey: publicKey))
        Expect.yes(!Updater.isValid(signature: "not base64!", of: data, publicKey: publicKey))
        Expect.yes(!Updater.isValid(signature: signature, of: data, publicKey: "short"))
        // The key compiled into the app must be a real Ed25519 public key.
        Expect.equal(Data(base64Encoded: UpdateConfig.releasePublicKey)?.count, 32)
    }

}

/// Runs the real pipeline (feed, download, verify, unpack, swap) against the fixture.
@MainActor
private func updaterInstallTests() async {
    let fixture = UpdateFixture()
    defer { fixture.cleanUp() }

    let newer = fixture.publish(tag: "v1.2.0")
    let found = try? await Updater.newerRelease(config: fixture.config)
    var same = fixture.config
    same.currentVersion = AppVersion("1.2.0")!
    let notNewer = try? await Updater.newerRelease(config: same)
    var missing = fixture.config
    missing.feedURL = fixture.root.appendingPathComponent("nope.json")
    let feedError = await failure { _ = try await Updater.newerRelease(config: missing) }
    Expect.suite("the feed offers only a newer release") {
        Expect.yes(newer != nil && found == newer, "expected the published release")
        Expect.yes(notNewer == .some(nil), "the running version must not be offered")
        if case .feed = feedError {} else { Expect.yes(false, "a missing feed should be a feed error, got \(String(describing: feedError))") }
    }

    // Each of these must leave the installed app untouched.
    var rejected: [(String, UpdateError?, String?)] = []
    func attempt(_ name: String, _ release: ReleaseInfo?, config: UpdateConfig? = nil) async {
        guard let release else { return rejected.append((name, nil, "release did not parse")) }
        let error = await failure { try await Updater.install(release, config: config ?? fixture.config) }
        rejected.append((name, error, fixture.installedVersion))
    }
    await attempt("tampered archive", fixture.publish(tag: "v1.2.0", tamper: true))
    await attempt("signed with another key", fixture.publish(tag: "v1.2.0", signWith: Curve25519.Signing.PrivateKey()))
    await attempt("a different app", fixture.publish(tag: "v1.2.0", bundleID: "com.example.other"))
    await attempt("version does not match the release", fixture.publish(tag: "v1.2.0", appVersion: "1.1.0"))
    await attempt("broken code signature", fixture.publish(tag: "v1.2.0", breakCodeSignature: true))
    var ahead = fixture.config
    ahead.currentVersion = AppVersion("1.5.0")!
    await attempt("older than the running version", fixture.publish(tag: "v1.2.0"), config: ahead)
    Expect.suite("bad updates are refused and nothing is replaced") {
        Expect.equal(rejected.count, 6)
        for (name, error, version) in rejected {
            Expect.yes(error != nil, "\(name): install should have failed")
            Expect.equal(version, "1.0.0")
        }
        Expect.equal(rejected[0].1, .badSignature)
        Expect.equal(rejected[1].1, .badSignature)
        Expect.yes(isBadArchive(rejected[2].1), "a different app should be a bad archive, got \(String(describing: rejected[2].1))")
        Expect.yes(isBadArchive(rejected[3].1), "a version mismatch should be a bad archive, got \(String(describing: rejected[3].1))")
        Expect.yes(isBadArchive(rejected[4].1), "a broken signature should be a bad archive, got \(String(describing: rejected[4].1))")
        Expect.yes(isBadArchive(rejected[5].1), "a downgrade should be a bad archive, got \(String(describing: rejected[5].1))")
    }

    let good = fixture.publish(tag: "v1.2.0")
    let installError = await failure { if let good { try await Updater.install(good, config: fixture.config) } }
    let valid = sh("/usr/bin/codesign", ["--verify", "--deep", "--strict", fixture.installed.path])
    Expect.suite("a good update replaces the installed app") {
        Expect.yes(good != nil, "release did not parse")
        Expect.yes(installError == nil, "install failed: \(installError?.errorDescription ?? "")")
        Expect.equal(fixture.installedVersion, "1.2.0")
        Expect.yes(valid, "the installed app's code signature should verify")
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: fixture.installed.deletingLastPathComponent().path)) ?? []
        Expect.equal(leftovers, ["HyperStats.app"])
    }
}
