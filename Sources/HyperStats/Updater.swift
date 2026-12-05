import AppKit
import CryptoKit
import Foundation

// MARK: - Versions and releases

/// A version such as "1.2.3" or "v1.3.0-beta.1".
struct AppVersion: Comparable, CustomStringConvertible {
    let numbers: [Int]
    let prerelease: String?

    init?(_ text: String) {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.hasPrefix("v") || body.hasPrefix("V") { body.removeFirst() }
        let pieces = body.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let fields = pieces[0].split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !fields.isEmpty, fields.count <= 4, !fields.contains(nil) else { return nil }
        let parsed = fields.compactMap { $0 }
        guard parsed.allSatisfy({ $0 >= 0 }) else { return nil }
        numbers = parsed
        if pieces.count == 2 {
            guard !pieces[1].isEmpty else { return nil }
            prerelease = String(pieces[1])
        } else {
            prerelease = nil
        }
    }

    var description: String { numbers.map(String.init).joined(separator: ".") + (prerelease.map { "-\($0)" } ?? "") }

    private func number(_ i: Int) -> Int { i < numbers.count ? numbers[i] : 0 }

    static func == (a: AppVersion, b: AppVersion) -> Bool { !(a < b) && !(b < a) }

    static func < (a: AppVersion, b: AppVersion) -> Bool {
        for i in 0..<max(a.numbers.count, b.numbers.count) where a.number(i) != b.number(i) {
            return a.number(i) < b.number(i)
        }
        // Same numbers: a pre-release comes before the release itself.
        switch (a.prerelease, b.prerelease) {
        case (nil, nil), (nil, .some): return false
        case (.some, nil): return true
        case (.some(let x), .some(let y)): return x.compare(y, options: .numeric) == .orderedAscending
        }
    }
}

/// A published release, as GitHub's releases API describes it.
struct ReleaseInfo: Equatable {
    static let archiveName = "HyperStats.zip"
    static let signatureName = "HyperStats.zip.sig"

    let version: AppVersion
    let pageURL: URL
    let archiveURL: URL
    let signatureURL: URL

    /// nil for drafts, pre-releases, and releases without a signed archive.
    init?(json: [String: Any]) {
        guard json["draft"] as? Bool != true, json["prerelease"] as? Bool != true,
              let tag = json["tag_name"] as? String, let version = AppVersion(tag), version.prerelease == nil,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)),
              let assets = json["assets"] as? [[String: Any]] else { return nil }
        func asset(_ name: String) -> URL? {
            assets.first { $0["name"] as? String == name }
                .flatMap { $0["browser_download_url"] as? String }
                .flatMap(URL.init(string:))
        }
        guard let archive = asset(ReleaseInfo.archiveName), let signature = asset(ReleaseInfo.signatureName) else { return nil }
        self.version = version
        pageURL = page
        archiveURL = archive
        signatureURL = signature
    }
}

// MARK: - Updater

enum UpdateError: LocalizedError, Equatable {
    case feed(String)
    case download(String)
    case badSignature
    case badArchive(String)
    case cannotReplace(String)

    var errorDescription: String? {
        switch self {
        case .feed(let why): return "Could not check for updates: \(why)"
        case .download(let why): return "Could not download the update: \(why)"
        case .badSignature: return "The update's signature is not valid, so it was not installed."
        case .badArchive(let why): return "The update is not usable: \(why)"
        case .cannotReplace(let why): return why
        }
    }
}

/// Where updates come from and what they replace. Tests swap in their own.
struct UpdateConfig {
    /// Public half of the key that signs releases (Ed25519, base64). The private half is a
    /// secret of the release workflow; see Scripts/update-signing.swift.
    static let releasePublicKey = "63JpkMxO0Bdf+45acuV9AtwSXdwqwdBVRJveyBac574="

    var feedURL: URL
    var publicKey: String
    var bundleID: String
    var currentVersion: AppVersion
    /// The app bundle an update replaces.
    var appURL: URL

    /// The running app, or nil when this is not a released build inside an .app bundle.
    static var live: UpdateConfig? {
        let bundle = Bundle.main
        guard bundle.bundleURL.pathExtension == "app",
              let id = bundle.bundleIdentifier,
              let text = bundle.infoDictionary?["CFBundleShortVersionString"] as? String,
              let version = AppVersion(text), let zero = AppVersion("0.0.0"), version > zero,
              let feed = URL(string: "https://api.github.com/repos/M4p4/hyperstats/releases/latest") else { return nil }
        return UpdateConfig(feedURL: feed, publicKey: releasePublicKey, bundleID: id, currentVersion: version, appURL: bundle.bundleURL)
    }
}

/// Finds, verifies and installs updates. An update is installed only if its archive is
/// signed with the release key, holds this app at exactly the advertised newer version, and
/// passes `codesign --verify`.
enum Updater {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 300
        return URLSession(configuration: c)
    }()

    /// The latest release if it is newer than the running version, else nil.
    static func newerRelease(config: UpdateConfig, session: URLSession = Updater.session) async throws -> ReleaseInfo? {
        var request = URLRequest(url: config.feedURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let data: Data
        do {
            let (body, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw UpdateError.feed(http.statusCode == 403 || http.statusCode == 429 ? "GitHub is rate limiting, try again later" : "GitHub answered \(http.statusCode)")
            }
            data = body
        } catch let error as UpdateError {
            throw error
        } catch {
            throw UpdateError.feed(error.localizedDescription)
        }
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw UpdateError.feed("unexpected answer from GitHub")
        }
        guard let release = ReleaseInfo(json: json), release.version > config.currentVersion else { return nil }
        return release
    }

    static func isValid(signature: String, of data: Data, publicKey: String) -> Bool {
        guard let keyData = Data(base64Encoded: publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
              let sig = Data(base64Encoded: signature.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        return key.isValidSignature(sig, for: data)
    }

    /// Downloads `release`, checks it and puts it in place of the app at `config.appURL`.
    /// The caller relaunches afterwards.
    static func install(_ release: ReleaseInfo, config: UpdateConfig, session: URLSession = Updater.session) async throws {
        let fm = FileManager.default
        try checkReplaceable(config.appURL)

        let archive: Data, signatureData: Data
        do {
            archive = try await fetch(release.archiveURL, session: session)
            signatureData = try await fetch(release.signatureURL, session: session)
        } catch let error as UpdateError {
            throw error
        } catch {
            throw UpdateError.download(error.localizedDescription)
        }
        guard let signature = String(data: signatureData, encoding: .utf8),
              isValid(signature: signature, of: archive, publicKey: config.publicKey) else { throw UpdateError.badSignature }

        // Unpack next to the app, so the final swap is a rename on the same volume.
        let work: URL
        do {
            work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: config.appURL, create: true)
        } catch {
            throw UpdateError.cannotReplace("HyperStats cannot write next to itself (\(error.localizedDescription)). Move it to the Applications folder and try again.")
        }
        defer { try? fm.removeItem(at: work) }
        let zip = work.appendingPathComponent(ReleaseInfo.archiveName)
        let unpacked = work.appendingPathComponent("unpacked", isDirectory: true)
        do {
            try archive.write(to: zip)
        } catch {
            throw UpdateError.download(error.localizedDescription)
        }
        guard run("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path]) else { throw UpdateError.badArchive("it could not be unpacked") }

        let newApp = unpacked.appendingPathComponent(config.appURL.lastPathComponent, isDirectory: true)
        try validate(newApp, is: release.version, config: config)
        _ = run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", newApp.path])

        do {
            _ = try fm.replaceItemAt(config.appURL, withItemAt: newApp)
        } catch {
            throw UpdateError.cannotReplace("The update could not be put in place: \(error.localizedDescription)")
        }
    }

    /// The unpacked bundle must be this app, at the advertised version, newer than the
    /// running one, and intact.
    static func validate(_ app: URL, is version: AppVersion, config: UpdateConfig) throws {
        let plist = app.appendingPathComponent("Contents/Info.plist")
        guard let info = NSDictionary(contentsOf: plist) as? [String: Any] else { throw UpdateError.badArchive("it does not contain \(app.lastPathComponent)") }
        guard info["CFBundleIdentifier"] as? String == config.bundleID else { throw UpdateError.badArchive("it is a different app") }
        guard let found = (info["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init), found == version else {
            throw UpdateError.badArchive("its version does not match the release")
        }
        guard found > config.currentVersion else { throw UpdateError.badArchive("it is not newer than this version") }
        guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]) else { throw UpdateError.badArchive("its code signature is broken") }
    }

    static func checkReplaceable(_ app: URL) throws {
        let path = app.path
        if path.contains("/AppTranslocation/") || path.hasPrefix("/Volumes/") {
            throw UpdateError.cannotReplace("Move HyperStats to the Applications folder and open it from there, then update.")
        }
        guard FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            throw UpdateError.cannotReplace("HyperStats cannot replace itself in \(app.deletingLastPathComponent().path). Download the new version instead.")
        }
    }

    private static func fetch(_ url: URL, session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw UpdateError.download("the server answered \(http.statusCode)")
        }
        return data
    }

    @discardableResult
    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return false
        }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// Opens the app at `appURL` again once this process has exited, then quits.
    @MainActor
    static func relaunch(_ appURL: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // The pid and path are passed as arguments, never spliced into the script.
        process.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$2\"",
                             "sh", String(ProcessInfo.processInfo.processIdentifier), appURL.path]
        try? process.run()
        NSApp.terminate(nil)
    }
}

// MARK: - Model for the UI

/// What the window and the menu show about updates, and the background check.
@MainActor
final class UpdateModel: ObservableObject {
    static let shared = UpdateModel()

    enum State: Equatable {
        case idle
        case checking
        case upToDate(Date)
        case available(ReleaseInfo)
        case installing(ReleaseInfo)
        case failed(String, ReleaseInfo?)
    }

    @Published private(set) var state: State = .idle
    /// The version whose banner was dismissed with "Later"; it stays away until the next launch.
    @Published private(set) var dismissed: AppVersion?

    /// Set to bring the Updates section into view the next time Settings is shown.
    @Published var revealInSettings = false

    let config = UpdateConfig.live
    private weak var store: AppStore?
    private var loop: Task<Void, Never>?

    /// False for development builds, which have nothing to update from.
    var supported: Bool { config != nil }

    var currentVersion: String {
        config?.currentVersion.description ?? (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")
    }

    /// The release to offer in the banner, if any.
    var offered: ReleaseInfo? {
        switch state {
        case .available(let r), .installing(let r): return r.version == dismissed ? nil : r
        case .failed(_, let r?): return r
        default: return nil
        }
    }

    /// Starts the background check: shortly after launch, then every six hours.
    func start(store: AppStore) {
        self.store = store
        guard supported, loop == nil else { return }
        loop = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            while !Task.isCancelled {
                if let self, self.store?.settings.autoCheckUpdates == true {
                    await self.check(manual: false)
                }
                try? await Task.sleep(nanoseconds: 6 * 3600 * 1_000_000_000)
            }
        }
    }

    /// `manual` checks report "up to date" and errors; background ones stay quiet.
    func check(manual: Bool) async {
        guard let config else { return }
        if case .checking = state { return }
        if case .installing = state { return }
        let before = state
        state = .checking
        do {
            if let release = try await Updater.newerRelease(config: config) {
                if manual { dismissed = nil }
                state = .available(release)
                if !manual, store?.settings.autoInstallUpdates == true, store?.popoverVisible == false {
                    await install()
                }
            } else {
                state = .upToDate(Date())
            }
        } catch {
            // A failed background check must not hide an update that was already found.
            if manual {
                state = .failed(error.localizedDescription, nil)
            } else if case .available = before {
                state = before
            } else {
                state = .idle
            }
        }
    }

    func install() async {
        guard let config, case .available(let release) = state else { return }
        state = .installing(release)
        do {
            try await Updater.install(release, config: config)
            Updater.relaunch(config.appURL)
        } catch {
            state = .failed(error.localizedDescription, release)
        }
    }

    /// Used by the `--snapshot` developer mode: pretend `version` is waiting to be installed.
    func debugOffer(version: String) {
        let json: [String: Any] = [
            "tag_name": "v\(version)", "html_url": "https://github.com/M4p4/hyperstats/releases",
            "assets": [ReleaseInfo.archiveName, ReleaseInfo.signatureName].map { ["name": $0, "browser_download_url": "https://github.com/M4p4/hyperstats/releases"] },
        ]
        if let release = ReleaseInfo(json: json) { state = .available(release) }
    }

    /// After a failed install: offer the same release again.
    func retry() {
        if case .failed(_, let release?) = state { state = .available(release) }
    }

    func later() {
        if let release = offered { dismissed = release.version }
        if case .failed(_, let release?) = state { state = .available(release) }
    }
}
