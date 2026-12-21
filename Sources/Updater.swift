// 자동 업데이트: GitHub 최신 릴리스를 하루 한 번 확인하고, 새 버전이면 받아서 바꿔 끼운 뒤 다시 시작한다.
//
// 안전장치
//  - 받은 앱은 지금 앱과 같은 인증서로 서명되어 있어야만 설치한다 (지금 앱의 designated requirement 로 검사).
//    그래서 임시(ad-hoc) 서명으로 빌드한 앱은 스스로 업데이트하지 않는다.
//  - 같은 인증서라 macOS가 같은 앱으로 알아봐 손쉬운 사용 권한이 그대로 남는다.
//  - Figma를 앞에 두고 쓰는 중이면 바꿔 끼우지 않고 기다린다.
//  - 바꿔 끼울 수 없는 자리(격리된 채 연 앱, 쓸 수 없는 폴더)면 받지 않고 그 까닭을 설정에 보인다.
//  - 바꿔 끼우다 실패하면 지금 앱을 그대로 되돌려 둔다 (지우지 않는다). 옛 버전으로 다시 켜졌으면
//    그 버전은 하루 동안 다시 자동 설치하지 않는다 (끝없이 다시 시작하지 않게).
//    받은 앱의 서명이나 버전이 맞지 않을 때도 그 버전은 하루 동안 다시 받지 않는다.
//  - 확인에 실패하면 1시간 뒤에 다시 확인한다. 잠자기에서 깨어나면 확인할 때가 됐는지 본다.
//  - 보내는 것은 GitHub에 최신 릴리스를 묻는 요청뿐이다 (사용자 정보 없음).
//    GitHub API는 같은 IP에서 시간당 60번까지라 회사처럼 여럿이 한 IP를 쓰면 막힐 수 있다:
//    그러면 릴리스 페이지(github.com/…/releases/latest)가 넘겨 주는 주소에서 최신 버전을 읽는다.
//
// 두 갈래 (2026-12-21)
//  - 사용 버전: 1.9.12 처럼 숫자 셋. GitHub 정식 릴리스와 Homebrew로 모아서 가끔 낸다. …/releases/latest 는
//    프리릴리스를 돌려주지 않으므로 사용 버전은 테스트 버전을 절대 받지 않는다.
//  - 테스트 버전: 1.9.12.1 처럼 숫자 넷 (다음 사용 버전 1.9.13 보다 항상 낮다). GitHub 프리릴리스로만 낸다.
//    테스트 버전을 한 번 켜면 그 Mac은 테스트 갈래에 남아, 릴리스 목록에서 테스트와 사용 버전 중 가장 새것을 받는다.
//    사용 버전을 직접 설치하면(업데이트가 바꿔 끼운 것이 아니면) 사용 갈래로 돌아간다.

import AppKit
import Security

/// lasting: 다시 받아도 똑같이 실패할 까닭 (서명, 버전이 맞지 않음 등)
struct UpdateFailure: Error { let why: String; let lasting: Bool; init(_ w: String, lasting: Bool = false) { why = w; self.lasting = lasting } }

final class Updater {
    static let shared = Updater()

    /// LAYERHOVER_UPDATE_URL, LAYERHOVER_UPDATE_WEB 은 시험용 (로컬 서버로 업데이트 과정을 끝까지 돌려 볼 때).
    /// API 주소만 바꾸면 웹 주소로 넘어가지 않는다 (시험이 GitHub에 닿지 않게).
    private static let env = ProcessInfo.processInfo.environment
    static let latestURL = URL(string: env["LAYERHOVER_UPDATE_URL"] ?? "https://api.github.com/repos/kjh13242/layerhover/releases/latest")!
    static let webLatestURL: URL? = env["LAYERHOVER_UPDATE_WEB"].flatMap(URL.init(string:))
        ?? (env["LAYERHOVER_UPDATE_URL"] == nil ? URL(string: "https://github.com/kjh13242/layerhover/releases/latest") : nil)
    /// 테스트 갈래가 묻는 릴리스 목록 (프리릴리스 포함, 새것부터)
    static let listURL = URL(string: env["LAYERHOVER_UPDATE_LIST_URL"] ?? "https://api.github.com/repos/kjh13242/layerhover/releases?per_page=50")!
    static let assetName = "Layerhover.zip"
    private static var testing: Bool { env["LAYERHOVER_UPDATE_URL"] != nil || env["LAYERHOVER_UPDATE_WEB"] != nil || env["LAYERHOVER_UPDATE_LIST_URL"] != nil }

    static let testChannelKey = "updateTestChannel"
    private static let lastRunKey = "updateLastRunVersion"
    /// 이 Mac이 테스트 갈래인지 (테스트 버전을 켠 적이 있고, 그 뒤로 사용 버전을 직접 설치하지 않았다)
    var onTestChannel: Bool { defaults.bool(forKey: Self.testChannelKey) || Self.isTestVersion(currentVersion) }

    /// 숫자가 넷 이상이면 테스트 버전 (1.9.12.1)
    static func isTestVersion(_ v: String) -> Bool { v.split(separator: ".").count >= 4 }

    /// 켜질 때 갈래를 정한다. 테스트 버전이면 테스트 갈래, 버전이 바뀌었는데 업데이트가 바꿔 끼운 것이 아닌
    /// 사용 버전이면(직접 설치) 사용 갈래, 그 밖에는(같은 버전으로 다시 켜짐, 테스트 갈래가 받은 사용 버전) 그대로.
    static func testChannel(was: Bool, current: String, versionChanged: Bool, selfUpdated: Bool) -> Bool {
        if isTestVersion(current) { return true }
        if versionChanged && !selfUpdated { return false }
        return was
    }

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(String)
        case installing(String)
        case failed(String)
    }

    private(set) var state: State = .idle { didSet { onChange?() } }
    private(set) var lastChecked: Date?
    /// 이번에 켜지기 직전에 스스로 업데이트해 이 버전이 됐으면 그 버전 (설정에 '…으로 업데이트했어요')
    private(set) var justUpdated: String?
    var onChange: (() -> Void)?
    private var timer: Timer?
    private var pending: (version: String, url: URL)?
    private var waitTimer: Timer?
    /// 받아서 확인까지 마쳤지만, 그동안 Figma로 돌아와 아직 바꿔 끼우지 않은 앱 (임시 폴더에 있다)
    private var ready: (version: String, app: URL)?

    private let defaults = UserDefaults.standard
    var autoInstall: Bool {
        get { defaults.object(forKey: "autoUpdate") as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: "autoUpdate")
            if newValue, let p = pending { install(p.version, p.url) }
            if !newValue { stopWaitingForFigma() }   // 끄면 Figma가 비키길 기다리던 자동 설치도 그만둔다
        }
    }

    var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// 앱이 켜지면 1분 뒤 한 번 확인한다. 그 뒤로는 1시간마다 살펴서 마지막 확인이 하루(실패했으면 1시간) 넘었으면 다시 확인한다.
    func start() {
        guard timer == nil else { return }
        noteRelaunchResult()
        let last = defaults.string(forKey: Self.lastRunKey)
        let test = Self.testChannel(was: defaults.bool(forKey: Self.testChannelKey), current: currentVersion,
                                    versionChanged: last != nil && last != currentVersion, selfUpdated: justUpdated != nil)
        if test != defaults.bool(forKey: Self.testChannelKey) { log("update: \(test ? "test" : "release") channel") }
        defaults.set(test, forKey: Self.testChannelKey)
        defaults.set(currentVersion, forKey: Self.lastRunKey)
        DispatchQueue.global(qos: .utility).async { Self.removeLeftovers() }
        DispatchQueue.main.asyncAfter(deadline: .now() + (Self.testing ? 3 : 60)) { [weak self] in self?.check() }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.checkIfDue() }
        // 잠자기에서 깨어나면 (네트워크가 돌아올 때까지 잠깐 기다렸다가) 확인할 때가 됐는지 본다
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { self?.checkIfDue() }
        }
    }

    private func checkIfDue() {
        let last = defaults.object(forKey: "updateLastCheck") as? Date ?? .distantPast
        var failed = false
        if case .failed = state { failed = true }
        if Date().timeIntervalSince(last) > (failed ? 3600 : 23 * 3600) - 60 { check() }
    }

    func check() {
        if case .installing = state { return }
        if state == .checking { return }
        state = .checking
        (onTestChannel ? fetchNewestFromList : fetchFromAPI) { [weak self] api in
            guard let self else { return }
            if let api { self.found(api.version, api.url); return }
            // API가 막혔으면(시간당 사용량 제한 등) 릴리스 페이지가 넘겨 주는 주소에서 버전을 읽는다
            guard let web = Self.webLatestURL else { self.checkFailed(); return }
            Self.fetchFromWeb(web) { r in
                if let r { log("update: latest \(r.version) via release page"); self.found(r.version, r.url) } else { self.checkFailed() }
            }
        }
    }

    private func checkFailed() {
        markChecked()
        state = .failed(L("업데이트를 확인하지 못했어요", "Couldn't check for updates"))
    }

    private func markChecked() {
        lastChecked = Date()
        defaults.set(Date(), forKey: "updateLastCheck")
    }

    /// 확인 결과: 최신 버전과 그 zip 주소 (최신 릴리스에 zip이 아직 없으면 nil)
    private func found(_ version: String, _ url: URL?) {
        markChecked()
        stopWaitingForFigma()   // 기다리던 것은 (더 새 버전이 나왔을 수도 있으니) 아래에서 다시 정한다
        guard Self.isNewer(version, than: currentVersion), let url else { state = .upToDate; return }
        log("update: \(version) available")
        pending = (version, url)
        state = .available(version)
        if autoInstall {
            if recentlyFailed(version) {
                log("update: \(version) failed recently; waiting")
                state = .failed(L("업데이트를 설치하지 못했어요", "Couldn't install the update"))
                return
            }
            install(version, url)
        }
    }

    /// GitHub API로 최신 릴리스를 묻는다. 답이 릴리스가 아니면(사용량 제한 403, 서버 오류 등) nil
    private func fetchFromAPI(_ done: @escaping ((version: String, url: URL?)?) -> Void) {
        var req = URLRequest(url: Self.latestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Layerhover", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, error in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            var result: (version: String, url: URL?)?
            if let json, let tag = json["tag_name"] as? String, let version = Self.version(fromTag: tag) {
                let assets = json["assets"] as? [[String: Any]] ?? []
                let s = assets.first(where: { ($0["name"] as? String) == Self.assetName })?["browser_download_url"] as? String
                result = (version, s.flatMap(URL.init(string:)))
            } else {
                log("update: api check failed http=\((response as? HTTPURLResponse)?.statusCode ?? 0) err=\(error.map { ($0 as NSError).code } ?? 0)")
            }
            DispatchQueue.main.async { done(result) }
        }.resume()
    }

    /// 테스트 갈래: 릴리스 목록(프리릴리스 포함)에서 zip이 있는 가장 새 버전. 목록을 못 읽으면 nil (그러면 사용 버전 최신을 본다)
    private func fetchNewestFromList(_ done: @escaping ((version: String, url: URL?)?) -> Void) {
        var req = URLRequest(url: Self.listURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Layerhover", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, error in
            let list = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] }
            let result = list.flatMap(Self.newest(fromList:))
            if result == nil { log("update: list check failed http=\((response as? HTTPURLResponse)?.statusCode ?? 0) err=\(error.map { ($0 as NSError).code } ?? 0)") }
            DispatchQueue.main.async { done(result) }
        }.resume()
    }

    /// 릴리스 목록에서 zip이 있는 가장 새 버전 (초안은 뺀다, 프리릴리스는 넣는다)
    static func newest(fromList list: [[String: Any]]) -> (version: String, url: URL?)? {
        var best: (version: String, url: URL?)?
        for r in list where (r["draft"] as? Bool) != true {
            guard let tag = r["tag_name"] as? String, let v = version(fromTag: tag) else { continue }
            let assets = r["assets"] as? [[String: Any]] ?? []
            guard let s = assets.first(where: { ($0["name"] as? String) == assetName })?["browser_download_url"] as? String,
                  let url = URL(string: s) else { continue }
            if best.map({ isNewer(v, than: $0.version) }) ?? true { best = (v, url) }
        }
        return best
    }

    /// 릴리스 페이지 주소로 최신 버전을 알아낸다 (API 사용량 제한을 받지 않는다):
    /// …/releases/latest 는 …/releases/tag/v1.9.0 으로 넘어가고, zip은 …/releases/download/v1.9.0/Layerhover.zip 에 있다.
    static func fetchFromWeb(_ latest: URL, _ done: @escaping ((version: String, url: URL)?) -> Void) {
        var req = URLRequest(url: latest, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.httpMethod = "HEAD"
        req.setValue("Layerhover", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { _, response, error in
            var result: (version: String, url: URL)?
            if let final = response?.url, (response as? HTTPURLResponse)?.statusCode == 200 {
                result = releaseFromTagPage(final)
            }
            if result == nil { log("update: release page check failed http=\((response as? HTTPURLResponse)?.statusCode ?? 0) err=\(error.map { ($0 as NSError).code } ?? 0)") }
            DispatchQueue.main.async { done(result) }
        }.resume()
    }

    /// …/releases/tag/v1.9.0 → (1.9.0, …/releases/download/v1.9.0/Layerhover.zip)
    static func releaseFromTagPage(_ url: URL) -> (version: String, url: URL)? {
        let parts = url.pathComponents
        guard parts.count >= 3, parts[parts.count - 2] == "tag", let version = version(fromTag: parts[parts.count - 1]) else { return nil }
        let base = url.deletingLastPathComponent().deletingLastPathComponent()
        return (version, base.appendingPathComponent("download").appendingPathComponent(parts[parts.count - 1]).appendingPathComponent(assetName))
    }

    /// "v1.9.0" → "1.9.0". 숫자와 점이 아니면 nil
    static func version(fromTag tag: String) -> String? {
        let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard !v.isEmpty, v.allSatisfy({ $0.isNumber || $0 == "." }), v.first?.isNumber == true else { return nil }
        return v
    }

    /// 바꿔 끼우기 직전에 적어 둔 버전이 있으면, 다시 켜진 지금 정말 그 버전이 됐는지 본다
    private func noteRelaunchResult() {
        guard let tried = defaults.dictionary(forKey: "updateTried"), let v = tried["version"] as? String else { return }
        defaults.removeObject(forKey: "updateTried")
        if Self.isNewer(v, than: currentVersion) {
            log("update: \(v) did not take; still \(currentVersion)")
            defaults.set(["version": v, "at": Date()], forKey: "updateFailed")
            state = .failed(L("업데이트를 설치하지 못했어요", "Couldn't install the update"))
        } else {
            log("update: now \(currentVersion)")
            justUpdated = currentVersion
            defaults.removeObject(forKey: "updateFailed")
        }
    }

    /// 이 버전으로 바꿔 끼우다 실패한 지 하루가 안 됐는지 (그동안은 저절로 다시 시도하지 않는다. '설치' 단추는 된다)
    private func recentlyFailed(_ version: String) -> Bool {
        guard let f = defaults.dictionary(forKey: "updateFailed"), f["version"] as? String == version,
              let at = f["at"] as? Date else { return false }
        return Date().timeIntervalSince(at) < 24 * 3600
    }

    /// 이 앱을 바꿔 끼울 수 없는 까닭 (없으면 nil)
    static func cannotReplaceReason() -> String? {
        let app = Bundle.main.bundleURL
        // 격리 표시가 남은 채 내려받은 자리에서 연 앱은 macOS가 읽기 전용 임시 자리에서 돌린다
        if app.path.contains("/AppTranslocation/") {
            return L("응용 프로그램 폴더로 옮기면 자동으로 업데이트돼요", "Move Layerhover to Applications to update automatically")
        }
        if !FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) {
            return L("이 폴더에는 업데이트를 쓸 수 없어요", "Can't write the update to this folder")
        }
        return nil
    }

    /// 패널, 설정의 "설치" 단추
    func installNow() {
        if let p = pending { install(p.version, p.url, force: true) }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    private func install(_ version: String, _ url: URL, force: Bool = false) {
        if case .installing = state { return }
        // 임시(ad-hoc) 서명 앱은 받은 앱의 서명이 절대 맞지 않는다: 저절로 받지 않는다 (직접 누른 경우는 해 본다)
        if !force, Self.adhocSigned {
            log("update: ad-hoc signed; not installing \(version) on its own")
            return
        }
        if let why = Self.cannotReplaceReason() {
            log("update: cannot replace \(Bundle.main.bundleURL.path)")
            state = .failed(why)
            return
        }
        // Figma를 쓰는 중이면 끼어들지 않는다 (직접 누른 경우는 바로)
        if !force, Self.figmaFront {
            waitForFigma { [weak self] in self?.install(version, url) }
            return
        }
        stopWaitingForFigma()
        state = .installing(version)
        let held = ready?.version == version ? ready?.app : nil
        if let r = ready, held == nil { Self.discard(r.app) }
        ready = nil
        let finish: (Result<URL, UpdateFailure>) -> Void = { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let app):
                    // 받는 동안 Figma로 돌아왔으면 (또는 자동 업데이트를 껐으면) 지금 끝내지 않고, 받아 둔 채 기다린다
                    if !force, Self.figmaFront || !self.autoInstall {
                        log("update: \(version) ready; waiting")
                        self.ready = (version, app)
                        self.state = .available(version)
                        if self.autoInstall { self.waitForFigma { [weak self] in self?.install(version, url) } }
                        return
                    }
                    self.replaceAndRelaunch(with: app, version: version)
                case .failure(let why):
                    log("update: install failed: \(why.why)")
                    // 다시 받아도 똑같이 실패할 까닭이면 하루 동안 저절로 다시 받지 않는다 ('설치' 단추는 된다)
                    if why.lasting { self.defaults.set(["version": version, "at": Date()], forKey: "updateFailed") }
                    self.state = .failed(L("업데이트를 설치하지 못했어요", "Couldn't install the update"))
                }
            }
        }
        guard let held else { Self.download(url, version, finish); return }
        // 받아 둔 앱은 다시 확인한다 (임시 폴더는 macOS가 비울 수 있다). 온전하지 않으면 새로 받는다
        DispatchQueue.global(qos: .utility).async {
            if Self.verify(held, version: version) == nil { finish(.success(held)) } else { Self.discard(held); Self.download(url, version, finish) }
        }
    }

    private static var figmaFront: Bool { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == figmaBundleID }

    /// Figma를 쓰는 중이라 자동 설치를 미뤄 둔 동안 (설정에 '받는 중'이 아니라 '새 버전이 있어요'를 보인다)
    private var waitingForFigma: Bool { waitTimer != nil }

    /// 5분 뒤에 다시 해 본다. 그때 자동 업데이트가 꺼져 있으면 그만둔다.
    private func waitForFigma(_ retry: @escaping () -> Void) {
        let was = waitingForFigma
        waitTimer?.invalidate()
        waitTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.stopWaitingForFigma()
            if self.autoInstall { retry() }
        }
        if !was { onChange?() }
    }

    private func stopWaitingForFigma() {
        guard let t = waitTimer else { return }
        t.invalidate()
        waitTimer = nil
        onChange?()
    }

    /// 지금 앱이 임시(ad-hoc) 서명인지 (요구 조건이 cdhash 라 어떤 새 빌드도 sameSigner 를 통과하지 못한다)
    private static let adhocSigned: Bool = {
        var me: SecCode?, meStatic: SecStaticCode?, info: CFDictionary?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &meStatic) == errSecSuccess, let meStatic,
              SecCodeCopySigningInformation(meStatic, [], &info) == errSecSuccess,
              let flags = ((info as? [String: Any])?[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value else { return false }
        return flags & SecCodeSignatureFlags.adhoc.rawValue != 0
    }()

    /// zip을 받아 풀고 확인한다. 답이 200이 아니면 (없는 주소의 404 페이지 등) 풀지 않는다
    private static func download(_ url: URL, _ version: String, _ done: @escaping (Result<URL, UpdateFailure>) -> Void) {
        URLSession.shared.downloadTask(with: url) { file, response, error in
            let code = (response as? HTTPURLResponse)?.statusCode
            if let file, code == nil || code == 200 { done(prepare(zip: file, version: version)) }
            else { done(.failure(UpdateFailure("download http=\(code ?? 0) err=\((error as NSError?)?.code ?? 0)"))) }
        }.resume()
    }

    /// 받은 zip을 풀고, 안의 앱이 이 앱과 같은 인증서로 서명된 그 버전인지 확인한다.
    private static func prepare(zip: URL, version: String) -> Result<URL, UpdateFailure> {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("layerhover-update-\(UUID().uuidString)")
        do { try fm.createDirectory(at: dir, withIntermediateDirectories: true) } catch { return .failure(UpdateFailure("mkdir")) }
        var ok = false
        defer { if !ok { try? fm.removeItem(at: dir) } }   // 실패하면 푼 것을 남기지 않는다
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, dir.path]
        do { try p.run(); p.waitUntilExit() } catch { return .failure(UpdateFailure("ditto")) }
        guard p.terminationStatus == 0 else { return .failure(UpdateFailure("unzip")) }
        let candidates = [dir.appendingPathComponent("Layerhover/Layerhover.app"), dir.appendingPathComponent("Layerhover.app")]
        guard let app = candidates.first(where: { fm.fileExists(atPath: $0.path) }) else { return .failure(UpdateFailure("no app in zip", lasting: true)) }
        if let why = verify(app, version: version) { return .failure(why) }
        ok = true
        return .success(app)
    }

    /// 앱이 이 앱과 같은 인증서로 서명된 그 버전인지. 아니면 그 까닭
    private static func verify(_ app: URL, version: String) -> UpdateFailure? {
        guard Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version else { return UpdateFailure("version mismatch", lasting: true) }
        guard sameSigner(app) else { return UpdateFailure("signature does not match", lasting: true) }
        return nil
    }

    /// 받은 앱이 든 임시 폴더 (layerhover-update-…). 그런 폴더 안이 아니면 nil
    static func updateFolder(of app: URL) -> URL? {
        var d = app
        while d.pathComponents.count > 2, !d.lastPathComponent.hasPrefix("layerhover-update-") { d = d.deletingLastPathComponent() }
        return d.lastPathComponent.hasPrefix("layerhover-update-") ? d : nil
    }

    /// 받은 앱을 든 임시 폴더째 지운다
    private static func discard(_ app: URL) {
        if let d = updateFolder(of: app) { try? FileManager.default.removeItem(at: d) }
    }

    /// 지난번에 받다 남은 임시 폴더를 지운다 (바꿔 끼우고 남은 빈 폴더, 받아 두고 끝내 쓰지 않은 앱)
    private static func removeLeftovers() {
        let fm = FileManager.default, tmp = fm.temporaryDirectory
        for name in (try? fm.contentsOfDirectory(atPath: tmp.path)) ?? [] where name.hasPrefix("layerhover-update-") {
            try? fm.removeItem(at: tmp.appendingPathComponent(name))
        }
    }

    /// 받은 앱이 지금 앱의 designated requirement(같은 번들 ID + 같은 인증서)를 만족하는지
    static func sameSigner(_ app: URL) -> Bool {
        var me: SecCode?, meStatic: SecStaticCode?, req: SecRequirement?, other: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &meStatic) == errSecSuccess, let meStatic,
              SecCodeCopyDesignatedRequirement(meStatic, [], &req) == errSecSuccess, let req,
              SecStaticCodeCreateWithPath(app as CFURL, [], &other) == errSecSuccess, let other else { return false }
        // 임시(ad-hoc) 서명 앱은 요구 조건이 cdhash 라 새 빌드가 절대 맞지 않는다 → 업데이트하지 않음
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(other, flags, req) == errSecSuccess
    }

    /// 이 앱이 끝나기를 기다렸다가 새 앱으로 바꿔 끼우고 다시 여는 작은 스크립트를 띄운 뒤 끝낸다.
    /// 지금 앱은 새 앱이 제자리에 들어간 뒤에만 지운다: 어느 단계에서 실패해도 지금 앱이 그대로 남아 다시 열린다.
    private func replaceAndRelaunch(with newApp: URL, version: String) {
        let target = Bundle.main.bundleURL.path
        defaults.set(["version": version, "at": Date()], forKey: "updateTried")
        let script = """
        while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
        rm -rf "$2.old"
        if mv "$2" "$2.old"; then
          if mv "$3" "$2"; then rm -rf "$2.old"; else mv "$2.old" "$2"; fi
        fi
        xattr -dr com.apple.quarantine "$2" 2>/dev/null
        open "$2" --args --relaunch
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "sh", String(ProcessInfo.processInfo.processIdentifier), target, newApp.path]
        do {
            try p.run()
            log("update: relaunching into new version")
            ChromeBar.keepOnQuit = true
            NSApp.terminate(nil)
        } catch {
            log("update: could not start installer")
            defaults.removeObject(forKey: "updateTried")
            state = .failed(L("업데이트를 설치하지 못했어요", "Couldn't install the update"))
        }
    }

    /// 설정, 패널에 보여 줄 한 줄
    var statusLine: String {
        switch state {
        // 아무 일도 없을 때는 비워 둔다: 설정 창은 설명이 아니라 결과만 보여 준다
        case .idle: return justUpdated.map { L("\($0)\(Self.ro($0)) 업데이트했어요", "Updated to \($0)") } ?? ""
        case .checking: return L("확인하는 중…", "Checking…")
        case .upToDate: return justUpdated.map { L("\($0)\(Self.ro($0)) 업데이트했어요", "Updated to \($0)") } ?? L("최신 버전이에요", "You're up to date")
        // Figma가 비키길 기다리는 동안이나 저절로 받지 않는 앱이면 받는 중이 아니다
        case .available(let v): return autoInstall && !waitingForFigma && !Self.adhocSigned ? L("\(v) 받는 중…", "Getting \(v)…") : L("새 버전 \(v)\(Self.iGa(v)) 있어요", "Version \(v) is available")
        case .installing(let v): return L("\(v) 설치하는 중… 곧 다시 시작해요", "Installing \(v)… restarting soon")
        case .failed(let why): return why
        }
    }

    /// 버전 뒤에 붙는 조사: 끝 숫자를 읽은 소리에 맞춘다 (0 영, 3 삼, 6 육은 받침 → '으로', '이', 1 일, 7 칠, 8 팔은 ㄹ 받침 → '로', '이')
    static func ro(_ v: String) -> String { "036".contains(v.last ?? "1") ? "으로" : "로" }
    static func iGa(_ v: String) -> String { "013678".contains(v.last ?? "2") ? "이" : "가" }

    /// 설정의 '설치' 단추에 쓸 새 버전: 받을 수 있는 새 버전이 있거나, 설치에 실패했지만 다시 해 볼 수 있을 때
    var availableVersion: String? {
        if case .available(let v) = state { return v }
        if case .failed = state, let p = pending, Self.cannotReplaceReason() == nil { return p.version }
        return nil
    }
}
