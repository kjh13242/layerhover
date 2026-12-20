// Chrome 북마크바: 평소엔 숨겨 두고, 탭이나 주소창 줄에 마우스를 올리면 펼친다. 바 아래 페이지로 내려가면 잠깐 기다렸다 접는다.
// 패널의 '북마크바' 칸(동그라미 = 켜고 끄기, 이름 = 기다리는 시간)과 설정 창의 '북마크바' 칸에서 정한다.
//
// 동작
// - Chrome이 앞에 있을 때만 마우스가 움직일 때마다 바로 본다 (멈춰 있을 때는 0.016초마다).
// - 펼치기: 창 맨 위부터 주소창 줄 아래 끝까지(탭, 주소창)에서
//     바로 = 닿자마자, 짧게(기본) = 마우스가 느려지거나 0.12초 머물면, 길게 = 0.4초 머물면.
//   짧게는 빠르게 스쳐 지나가는 경우(메뉴 막대로 올라가는 길)에는 펼치지 않는다.
// - 접기: 펼친 바 아래 끝에서 3pt 넘게 내려가면 바로 = 0.04초, 짧게(기본) = 0.3초, 길게 = 0.8초 뒤 접는다.
//   그 안에 바나 주소창 줄로 돌아오면 그대로 둔다. 창 밖으로 나가면 기다리기를 멈춘다.
//   Chrome은 바를 펼치면 페이지를 34pt 밀어 내리므로, 너무 오래 두면 접히며 페이지가 올라가는 순간이 클릭과 겹친다.
// - 펼치고 접기는 Chrome 보기 메뉴의 '북마크바 항상 표시'(⇧⌘B) 항목을 손쉬운 사용 API로 누른다.
//   메뉴 이름은 언어마다 달라서 단축키(⇧⌘B)로 찾는다. 다른 앱이 앞에 있어도 Chrome에만 간다.
// - 떠 있는 창(폴더 메뉴, 우클릭 메뉴, 주소창 제안) 위에 있을 때와 마우스 버튼을 누르고 있을 때는 바꾸지 않는다 (놓은 뒤에 한다).
// - 사용자가 ⇧⌘B로 직접 켠 바는 고정한 것으로 보고 접지 않는다. 새 탭 페이지는 Chrome이 늘 바를 보여 주므로 건드리지 않는다.
// - 켤 때 '항상 표시'가 켜져 있었으면 끄고, 기능을 끄거나 Layerhover를 끝내면 되돌린다.
//   업데이트나 언어 바꾸기로 곧 다시 열릴 때는 되돌리지 않는다 (keepOnQuit). Chrome이 꺼져 있어 못 되돌렸으면 다음에 Chrome이 앞으로 올 때 한다.
// - 웹 페이지 안쪽은 읽지 않는다 (창 위쪽 도구 막대와, 주소창이 비었는지만 본다). 기록에 주소나 제목을 남기지 않는다.
import AppKit
import ApplicationServices

final class ChromeBar {
    static let chromeID = "com.google.Chrome"
    /// 다루는 브라우저. 모두 Chrome 바탕(Chromium)이라 보기 메뉴에 '북마크바 항상 표시'(⇧⌘B)가 있고 창 위쪽 생김새가 같다.
    /// 브라우저마다 ChromeBar를 하나씩 두어, 펼친 바와 켜기 전 상태를 따로 기억한다.
    static let browsers: [(id: String, name: String)] = [(chromeID, "Chrome"), ("at.studio.AsideBrowser", "Aside")]
    /// 이 Mac에 깔린 것들의 이름 (패널의 '북마크바' 칸 아래 줄).
    static let installedNames: [String] = browsers
        .filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.id) != nil }.map(\.name)
    static var installed: Bool { !installedNames.isEmpty }
    /// 곧 다시 열린다 (업데이트, 언어 바꾸기, 권한을 받은 뒤): 끝날 때 바를 되돌리지 않는다. 다시 열린 쪽이 그대로 이어 간다.
    static var keepOnQuit = false

    let bundleID: String
    /// 기록 앞머리: chrome, aside (Chrome 기록은 예전 그대로).
    private var tag: String { (ChromeBar.browsers.first { $0.id == bundleID }?.name ?? bundleID).lowercased() }
    /// Chrome은 예전 이름 그대로 둔다 (업데이트 전에 저장한 '항상 표시였다'를 이어받게).
    private let pinnedKey: String
    init(bundleID: String = ChromeBar.chromeID) {
        self.bundleID = bundleID
        pinnedKey = bundleID == ChromeBar.chromeID ? "chromeBarWasPinned" : "chromeBarWasPinned." + bundleID
    }

    // MARK: 자리 나누기와 판단 (화면을 읽지 않는 부분이라 자동 시험으로 확인한다)

    /// Chrome 창 위쪽의 생김새. 좌표는 화면 왼쪽 위 기준 (손쉬운 사용 API와 같은 좌표).
    struct Geometry: Equatable {
        var window: CGRect
        var toolbarBottom: CGFloat     // 주소창 줄 아래 끝
        var barBottom: CGFloat?        // 북마크바 아래 끝. 바가 없으면 nil
        var onNewTab: Bool             // 새 탭 페이지 (Chrome이 설정과 상관없이 바를 보여 준다)
        var barVisible: Bool { barBottom != nil }
    }

    enum Zone: Equatable { case top, bar, page, outside }

    /// top: 탭과 주소창 줄. bar: 펼친 북마크바와 그 아래 margin. page: 그 아래 페이지. outside: 창 밖.
    static func zone(_ p: CGPoint, _ g: Geometry, margin: CGFloat) -> Zone {
        let w = g.window
        guard p.x >= w.minX, p.x < w.maxX, p.y >= w.minY, p.y < w.maxY else { return .outside }
        if p.y < g.toolbarBottom { return .top }
        if let b = g.barBottom, p.y < b + margin { return .bar }
        return .page
    }

    enum Action: Equatable { case none, show, hide }

    /// 머문 시간과 마우스 빠르기로 펼칠지 접을지 정한다.
    struct Decider {
        var minDwell: TimeInterval = 0.01     // 위쪽에서 느려지면 이만큼만 지나도 펼친다
        var maxDwell: TimeInterval = 0.12     // 빠르게 움직이는 중이어도 이만큼 머물면 펼친다
        var hoverSpeed: CGFloat = 350         // 이보다 느리면 (pt/초) 멈춘 것, 곧 올려 둔 것으로 본다
        var hideDelay: TimeInterval = 0.3     // 페이지로 내려간 뒤 접기까지
        private(set) var topSince: TimeInterval?
        private(set) var pageSince: TimeInterval?

        mutating func reset() { topSince = nil; pageSince = nil }

        /// speed: 최근 0.025초 동안의 마우스 빠르기 (pt/초). 모르면 아주 큰 값.
        /// shown: 바가 보이는가. ours: 이 앱이 펼친 바인가 (직접 켠 바, 새 탭의 바는 접지 않는다).
        /// buttons: 마우스 버튼을 누르고 있는가 (끌거나 고르는 중에는 바꾸지 않고, 놓은 뒤에 한다).
        mutating func step(_ z: Zone, now: TimeInterval, speed: CGFloat, shown: Bool, ours: Bool, buttons: Bool) -> Action {
            switch z {
            case .top:
                pageSince = nil
                guard !shown else { topSince = nil; return .none }
                let since = topSince ?? now
                topSince = since
                let stay = now - since
                if !buttons && (stay >= maxDwell || (stay >= minDwell && speed < hoverSpeed)) { topSince = nil; return .show }
            case .page:
                topSince = nil
                guard shown && ours else { pageSince = nil; return .none }
                let since = pageSince ?? now
                pageSince = since
                if !buttons && now - since >= hideDelay { pageSince = nil; return .hide }
            case .bar, .outside:
                reset()
            }
            return .none
        }
    }

    /// 펼치기 전 [바로|짧게|길게]: (minDwell, maxDwell, hoverSpeed)
    enum ShowSpeed: Int, CaseIterable {
        case instant, quick, relaxed
        var values: (TimeInterval, TimeInterval, CGFloat) {
            switch self {
            case .instant: return (0, 0, .greatestFiniteMagnitude)
            case .quick: return (0.01, 0.12, 350)
            case .relaxed: return (0.4, 0.4, 0)
            }
        }
    }

    /// 접기 전 [바로|짧게|길게]
    enum HideSpeed: Int, CaseIterable {
        case instant, quick, relaxed
        var delay: TimeInterval { [0.04, 0.3, 0.8][rawValue] }
    }

    // MARK: 엔진

    var decider = Decider()
    let leaveMargin: CGFloat = 3
    /// Chrome이 바를 펼치거나 접는 움직임(0.12~0.15초)이 끝났다고 보는 시간. 그동안은 반쯤 움직인 바를 읽지 않는다.
    let settle: TimeInterval = 0.18
    /// 마우스 위치 (화면 왼쪽 위 기준). 시연 때는 정해 둔 경로로 바꾼다.
    var pointer: () -> CGPoint = ChromeBar.mouse
    var buttonsDown: () -> Bool = { NSEvent.pressedMouseButtons != 0 }
    /// false면 Chrome이 앞에 없어도 돈다 (시연용).
    var requireFront = true
    /// 켜기 전 상태를 저장해 둘지 (시연 때는 저장하지 않는다).
    var remember = true
    var fixedTarget: NSRunningApplication?
    var onPress: ((Action) -> Void)?

    private(set) var running = false
    private var trusted = false
    private var timer: Timer?
    private var monitor: Any?
    private var activation: NSObjectProtocol?
    private var restorePending = false     // Chrome이 꺼져 있어 못 되돌렸다: Chrome이 앞으로 오면 한다
    private var samples: [(t: TimeInterval, p: CGPoint)] = []   // 빠르기를 재려고 최근 0.1초 위치를 둔다
    private var barHeight: CGFloat = 34    // 마지막으로 잰 북마크바 높이. 펼친 직후 바로 그 높이로 본다
    private var cooldownUntil: TimeInterval = 0
    private var skipLogged = false
    private var pid: pid_t = 0
    private var app: AXUIElement?
    private var item: AXUIElement?
    private(set) var geometry: Geometry?
    private var geometryAt: TimeInterval = -10
    private var ours = false               // 이 앱이 펼친 바
    private var prefOn: Bool?              // '항상 표시'가 켜져 있다고 믿는 값
    private var checked = false            // 켜기 전 상태(항상 표시였는지)를 확인했는가
    private var busyUntil: TimeInterval = 0
    private var lastPress: (action: Action, at: TimeInterval)?
    private var pinnedInMemory = false

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// 켜기 전에 '항상 표시'였는가. 끌 때 되돌린다. 앱이 갑자기 끝나도 남도록 저장한다.
    private var wasPinned: Bool {
        get { remember ? UserDefaults.standard.bool(forKey: pinnedKey) : pinnedInMemory }
        set { if remember { UserDefaults.standard.set(newValue, forKey: pinnedKey) } else { pinnedInMemory = newValue } }
    }

    static func mouse() -> CGPoint {
        let m = NSEvent.mouseLocation
        return CGPoint(x: m.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - m.y)
    }

    /// 시작할 때: 켜 두었으면 켜고, 꺼 두었는데 되돌릴 일이 남았으면(지난번에 Chrome이 꺼져 있었다) Chrome이 앞으로 올 때 한다.
    func setup(enabled: Bool) {
        if enabled { start() } else if wasPinned { restorePending = true; observeActivation() }
    }

    func start() {
        guard !running else { return }
        running = true; checked = false; restorePending = false
        log("\(tag): on")
        observeActivation()
        frontChanged()
    }

    /// 끈다. restore면 켜기 전 상태로 되돌린다.
    func stop(restore: Bool = true) {
        guard running else { return }
        running = false
        unwatch()
        if restore { self.restore() } else { ours = false; checked = false; lastPress = nil }
        if !restorePending, let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation); self.activation = nil }
        log("\(tag): off")
    }

    private func observeActivation() {
        guard activation == nil else { return }
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.frontChanged()
        }
    }

    /// Chrome이 앞에 있을 때만 본다. 마우스가 움직이면 그때마다 바로, 멈춰 있으면 0.016초마다 (머문 시간을 재려고).
    func frontChanged() {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID
        if restorePending && !running && front {
            restore()
            if !restorePending, let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation); self.activation = nil }
            return
        }
        if running { trusted = AXIsProcessTrusted() }
        let want = running && trusted && (front || !requireFront)
        if want, timer == nil {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common); timer = t
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged,
                                                                   .otherMouseDragged, .leftMouseUp, .rightMouseUp]) { [weak self] _ in self?.tick() }
        } else if !want {
            unwatch()
        }
    }

    private func unwatch() {
        timer?.invalidate(); timer = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil; samples.removeAll(); decider.reset()
    }

    private func target() -> NSRunningApplication? {
        if let fixedTarget { return fixedTarget.isTerminated ? nil : fixedTarget }
        let f = NSWorkspace.shared.frontmostApplication
        return f?.bundleIdentifier == bundleID ? f : nil
    }

    private func tick() {
        guard trusted, let chrome = target() else { decider.reset(); return }
        attach(chrome.processIdentifier)
        let now = ChromeBar.now
        let p = pointer()
        let speed = track(p, now)
        guard now >= busyUntil else { return }
        if needsGeometry(p, now) {
            geometry = readGeometry(); geometryAt = now
            if let g = geometry, let b = g.barBottom, (20...80).contains(b - g.toolbarBottom) { barHeight = b - g.toolbarBottom }
            sync(now)
        }
        guard let g = geometry else { decider.reset(); return }
        let z = ChromeBar.zone(p, g, margin: leaveMargin)
        let a = decider.step(z, now: now, speed: speed, shown: g.barVisible, ours: ours, buttons: buttonsDown())
        guard a != .none, now >= cooldownUntil else { return }
        guard browserWindowIsUnder(p, g) else {
            // 메뉴나 주소창 제안 위: 잠깐 쉬었다 다시 본다. 기록은 한 번만.
            if !skipLogged { log("\(tag): \(a) skipped, another window is under the pointer"); skipLogged = true }
            cooldownUntil = now + 0.08
            return
        }
        skipLogged = false
        press(a, now)
    }

    /// 최근 0.025초 동안의 마우스 빠르기 (pt/초). 잰 기록이 모자라면 아주 큰 값 (빠르게 움직이는 것으로 본다).
    private func track(_ p: CGPoint, _ now: TimeInterval) -> CGFloat {
        samples.append((now, p))
        while samples.count > 64 || (samples.first.map { now - $0.t > 0.1 } ?? false) { samples.removeFirst() }
        guard let ref = samples.last(where: { now - $0.t >= 0.025 }) ?? samples.first, now - ref.t >= 0.008 else {
            return .greatestFiniteMagnitude
        }
        return hypot(p.x - ref.p.x, p.y - ref.p.y) / CGFloat(now - ref.t)
    }

    func attach(_ p: pid_t) {
        guard p != pid else { return }
        pid = p
        let a = AXUIElementCreateApplication(p)
        AXUIElementSetMessagingTimeout(a, 0.3)   // Chrome이 바쁠 때 Layerhover까지 멈추지 않게
        app = a; item = nil; geometry = nil; geometryAt = -10; decider.reset()
        _ = menuItem()   // 처음 찾을 때 60ms쯤 걸려서 미리 찾아 둔다
    }

    private func needsGeometry(_ p: CGPoint, _ now: TimeInterval) -> Bool {
        if let last = lastPress {
            if now - last.at < settle { return false }             // 바가 움직이는 중에는 읽지 않는다 (반쯤 펼친 바를 읽지 않게)
            if geometryAt < last.at + settle { return true }       // 움직임이 끝나면 한 번은 바로 다시 읽는다
        }
        guard let g = geometry else { return now - geometryAt >= 0.25 }
        let nearTop = g.window.insetBy(dx: -40, dy: -40).contains(p) && p.y < (g.barBottom ?? g.toolbarBottom) + 160
        return now - geometryAt >= (nearTop ? 0.25 : 1.5)
    }

    /// 앞 창 위쪽에서 도구 막대만 찾는다. 웹 페이지 쪽으로는 내려가지 않는다.
    func readGeometry() -> Geometry? {
        guard let app, let win = app.element(kAXMainWindowAttribute) else { return nil }
        let wv = win.values([kAXSubroleAttribute, kAXPositionAttribute, kAXSizeAttribute])
        guard (wv[0] as? String) == "AXStandardWindow", let wf = axRect(wv[1], wv[2]) else { return nil }
        var bars: [(el: AXUIElement, f: CGRect)] = []
        var queue = [win], visits = 0
        while !queue.isEmpty && visits < 60 {
            let e = queue.removeFirst(); visits += 1
            for c in e.children {
                let v = c.values([kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute])
                guard let role = v[0] as? String, let f = axRect(v[1], v[2]) else { continue }
                if role == "AXToolbar" { bars.append((c, f)) }
                else if role == "AXGroup" && f.minY - wf.minY <= 60 && f.height >= 30 { queue.append(c) }
            }
        }
        bars.sort { $0.f.minY < $1.f.minY }
        guard let main = bars.first(where: { $0.f.height >= 30 && $0.f.minY >= wf.minY && $0.f.minY - wf.minY <= 80 }) else { return nil }
        let bar = bars.first { $0.f.height > 1 && abs($0.f.minY - main.f.maxY) <= 2 }
        return Geometry(window: wf, toolbarBottom: main.f.maxY, barBottom: bar.map { $0.f.maxY }, onNewTab: omniboxIsEmpty(main.el))
    }

    /// 주소창이 비었으면 새 탭 페이지로 본다. 주소는 비었는지만 보고 남기지 않는다.
    private func omniboxIsEmpty(_ toolbar: AXUIElement) -> Bool {
        var queue = [toolbar], visits = 0
        while !queue.isEmpty && visits < 12 {
            let e = queue.removeFirst(); visits += 1
            for c in e.children {
                let role = c.role
                if role == "AXTextField" { return ((c.value(kAXValueAttribute) as? String) ?? "").isEmpty }
                if role == "AXGroup" { queue.append(c) }
            }
        }
        return false
    }

    /// 바가 실제로 보이는지로 믿는 값을 맞춘다. 새 탭 페이지는 설정과 상관없이 바가 보이므로 건너뛴다.
    private func sync(_ now: TimeInterval) {
        guard let g = geometry, !g.onNewTab else { return }
        if let last = lastPress {
            guard now - last.at >= 0.5 else { return }   // 펼치고 접는 움직임이 끝날 때까지 기다린다
            lastPress = nil
            if last.action == .hide && g.barVisible { ours = true; log("\(tag): hide did not take, will retry") }
            if last.action == .show && !g.barVisible { ours = false; log("\(tag): show did not take") }
        }
        if !checked { checkPinned(g, now); return }
        if ours && !g.barVisible { ours = false; log("\(tag): hidden from Chrome") }
        if !ours && g.barVisible && prefOn == false { log("\(tag): pinned from Chrome") }
        prefOn = g.barVisible
    }

    /// 켤 때 '항상 표시'였으면 끈다 (끌 때 되돌린다).
    private func checkPinned(_ g: Geometry, _ now: TimeInterval) {
        checked = true
        if g.barVisible {
            wasPinned = true
            log("\(tag): was pinned, hiding (restores when turned off)")
            press(.hide, now)
        } else {
            prefOn = false
        }
    }

    private func press(_ a: Action, _ now: TimeInterval) {
        guard let it = menuItem() else { log("\(tag): menu item not found"); return }
        var r = AXUIElementPerformAction(it, kAXPressAction as CFString)
        if r != .success, let again = menuItem(fresh: true) { r = AXUIElementPerformAction(again, kAXPressAction as CFString) }
        guard r == .success else { log("\(tag): press failed (\(r.rawValue))"); return }
        ours = a == .show
        prefOn = a == .show
        lastPress = (a, now)
        busyUntil = now + 0.05   // 같은 순간 두 번 누르지 않게만 잠깐 쉰다
        decider.reset()
        // Chrome이 바를 다 밀어낼 때까지 기다리지 않고 바로 그 상태로 보고 판단을 이어 간다. 움직임이 끝나면 실제 모양을 다시 읽는다.
        if var g = geometry { g.barBottom = a == .show ? g.toolbarBottom + barHeight : nil; geometry = g }
        log("\(tag): " + (a == .show ? "show" : "hide"))
        onPress?(a)
    }

    /// 보기 메뉴의 '북마크바 항상 표시'. 메뉴 이름은 언어마다 달라서 단축키 ⇧⌘B로 찾는다 (수정키 값 1 = ⇧).
    private func menuItem(fresh: Bool = false) -> AXUIElement? {
        if let item, !fresh { return item }
        item = nil
        guard let bar = app?.element(kAXMenuBarAttribute) else { return nil }
        for top in bar.children { for menu in top.children { for it in menu.children {
            let v = it.values(["AXMenuItemCmdChar", "AXMenuItemCmdModifiers"])
            if (v[0] as? String)?.uppercased() == "B", (v[1] as? NSNumber)?.intValue == 1 { item = it; return it }
        } } }
        return nil
    }

    /// 마우스 아래 맨 앞 창이 이 Chrome 창인가 (메뉴, 폴더, 주소창 제안 같은 떠 있는 창이나 다른 앱 창 위가 아닌가).
    func browserWindowIsUnder(_ p: CGPoint, _ g: Geometry) -> Bool {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let n = NSWindow.windowNumber(at: NSPoint(x: p.x, y: top - p.y), belowWindowWithWindowNumber: 0)
        guard n > 0, let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(n)) as? [[String: Any]])?.first,
              (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
              let d = info[kCGWindowBounds as String] as? NSDictionary,
              let b = CGRect(dictionaryRepresentation: d as CFDictionary) else { return false }
        let w = g.window
        return abs(b.minX - w.minX) < 3 && abs(b.minY - w.minY) < 3 && abs(b.width - w.width) < 3 && abs(b.height - w.height) < 3
    }

    /// 켜기 전 상태로 되돌린다: '항상 표시'였으면 다시 켜고, 이 앱이 펼쳐 둔 바는 접는다.
    /// 이번에 건드린 적이 없으면(checked 아님) 지난번에 못 다 한 '다시 켜기'만 한다. 보이는 바는 사용자의 것이다.
    private func restore() {
        let touched = checked
        defer { ours = false; checked = false; lastPress = nil; busyUntil = 0 }
        let want = wasPinned
        guard touched || want else { restorePending = false; return }
        guard AXIsProcessTrusted(),
              let chrome = fixedTarget ?? NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            restorePending = want; return
        }
        attach(chrome.processIdentifier)
        var on = touched ? prefOn : nil
        // 방금 눌렀으면 바가 아직 움직이는 중이라 읽은 모양을 믿지 않는다 (방금 누른 대로 믿는다)
        let moving = lastPress.map { ChromeBar.now - $0.at < 0.5 } ?? false
        if !moving, let g = readGeometry(), !g.onNewTab { on = g.barVisible }
        guard let on else { restorePending = want; return }       // 모양을 못 읽었다 (창이 없거나 새 탭): 다음에
        if on != want { press(want ? .show : .hide, ChromeBar.now) }
        wasPinned = false
        restorePending = false
        log("\(tag): " + (want ? "restored, pinned" : "restored, hidden"))
    }
}

// MARK: - 시연 (--chrome-demo)

extension ChromeBar {
    /// 실제 Chrome 창에서 정해 둔 마우스 경로로 펼치고 접기를 해 보고 걸린 시간을 잰다.
    /// 진짜 마우스는 움직이지 않고, 가짜 위치를 엔진에 준다. 끝나면 시작 전 상태로 되돌린다. 손쉬운 사용 권한이 있는 곳에서 실행한다.
    static func runDemo(bundleID: String = chromeID) {
        guard AXIsProcessTrusted() else { print("손쉬운 사용 권한이 없어요"); exit(1) }
        guard let chrome = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { print("\(bundleID) 가 꺼져 있어요"); exit(1) }
        let e = ChromeBar(bundleID: bundleID)
        e.requireFront = false; e.remember = false; e.fixedTarget = chrome
        e.attach(chrome.processIdentifier)
        guard let g0 = e.readGeometry() else { print("Chrome 창 위쪽을 못 읽었어요"); exit(1) }
        if g0.onNewTab { print("새 탭 페이지예요. 다른 페이지에서 해 주세요"); exit(1) }
        let hide = e.decider.hideDelay
        let barH = g0.barBottom.map { $0 - g0.toolbarBottom } ?? 34
        let w = g0.window
        let tb = g0.toolbarBottom, barBottom = tb + barH
        let topY = tb - 18, barY = tb + barH / 2, pageY = barBottom + 80, dipY = barBottom + 30, tabY = w.minY + 14, aboveY = w.minY - 12
        print("주소창 줄 아래 끝 \(Int(tb - w.minY))pt, 바 \(g0.barVisible ? "보임" : "숨김") (높이 \(Int(barH))pt), 접기 전 \(hide)초")

        // 모든 높이에서 맨 앞 창이 이 Chrome 창인 가로 위치를 찾는다 (다른 창에 가려 있으면 엔진이 건너뛰므로)
        var found: CGFloat?
        search: for dx in stride(from: CGFloat(0), through: w.width / 2 - 60, by: 40) {
            for cx in [w.midX + dx, w.midX - dx] where [topY, barY, pageY, dipY, tabY].allSatisfy({ e.browserWindowIsUnder(CGPoint(x: cx, y: $0), g0) }) {
                found = cx; break search
            }
        }
        guard let x = found else { print("Chrome 창 위쪽이 다른 창에 가려 있어요"); exit(1) }

        // 가짜 마우스: from에서 to까지 일정한 빠르기로 곧게 움직이고 멈춘다
        var from = CGPoint(x: x, y: pageY), to = from, moveStart = now, moveDur: TimeInterval = 0
        func position(_ t: TimeInterval) -> CGPoint {
            let k = moveDur > 0 ? min(1, max(0, (t - moveStart) / moveDur)) : 1
            return CGPoint(x: from.x + (to.x - from.x) * CGFloat(k), y: from.y + (to.y - from.y) * CGFloat(k))
        }
        e.pointer = { position(now) }
        e.buttonsDown = { false }

        enum Ref { case none, arrival, enterTop, crossBar }
        struct Step { let name: String; let y: CGFloat; let speed: CGFloat; let hold: TimeInterval; let expect: Bool; let ref: Ref; let slide: Bool }
        let steps = [
            Step(name: "페이지에서 시작", y: pageY, speed: 0, hold: 0.6, expect: false, ref: .none, slide: false),
            Step(name: "탭 줄을 빠르게 지나 창 위로 (1500pt/초)", y: aboveY, speed: 1500, hold: 0.25, expect: false, ref: .none, slide: false),
            Step(name: "다시 빠르게 페이지로 (1500pt/초)", y: pageY, speed: 1500, hold: 0.3, expect: false, ref: .none, slide: false),
            Step(name: "주소창 줄로 올라가 멈춤 (900pt/초)", y: topY, speed: 900, hold: 0.55, expect: true, ref: .arrival, slide: true),
            Step(name: "펼친 바 위로 내려옴", y: barY, speed: 300, hold: 0.3, expect: true, ref: .none, slide: false),
            Step(name: "바 아래로 살짝 지나침 (900pt/초)", y: dipY, speed: 900, hold: 0.1, expect: true, ref: .none, slide: false),
            Step(name: "바로 돌아옴: 그대로 둔다", y: barY, speed: 900, hold: hide + 0.3, expect: true, ref: .none, slide: false),
            Step(name: "바 아래 페이지로 내려감 (900pt/초)", y: pageY, speed: 900, hold: hide + 0.4, expect: false, ref: .crossBar, slide: true),
            Step(name: "탭 줄로 천천히 올라감 (250pt/초)", y: tabY, speed: 250, hold: 0.3, expect: true, ref: .enterTop, slide: false),
            Step(name: "페이지로 빠르게 내려감 (1500pt/초)", y: pageY, speed: 1500, hold: hide + 0.4, expect: false, ref: .crossBar, slide: false),
        ]

        var passed = 0, refTime: TimeInterval?, refLabel = ""
        var latencies: [String] = []
        var slideWanted = false

        /// Chrome이 바를 미는 움직임: 누른 뒤 바 높이를 0.008초마다 잰다.
        func sampleSlide(_ a: Action, start: TimeInterval) {
            var done: TimeInterval?
            func sample(_ k: Int) {
                let h = e.readGeometry().map { g in g.barBottom.map { $0 - g.toolbarBottom } ?? 0 } ?? -1
                let t = now - start
                if done == nil && (a == .show ? h >= barH - 0.5 : h <= 0.5) { done = t }
                if done == nil && k < 40 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { sample(k + 1) } }
                else { print(String(format: "      Chrome이 바를 %@ 데 %.3f초", a == .show ? "다 펼치는" : "다 접는", done ?? t)) }
            }
            sample(0)
        }
        e.onPress = { a in
            let t = now
            if let refTime {
                let line = String(format: "%@ 뒤 %.3f초", refLabel, t - refTime)
                print("      → \(a == .show ? "펼침" : "접음") (\(line))")
                latencies.append("\(a == .show ? "펼침" : "접음"): \(line)")
            } else {
                print("      → \(a == .show ? "펼침" : "접음")")
            }
            if slideWanted { slideWanted = false; sampleSlide(a, start: t) }
        }

        func run(_ i: Int) {
            guard i < steps.count else { finish(); return }
            let s = steps[i]
            let t = now
            from = position(t); to = CGPoint(x: x, y: s.y)
            moveDur = s.speed > 0 ? TimeInterval(abs(to.y - from.y) / s.speed) : 0
            moveStart = t
            slideWanted = s.slide
            switch s.ref {
            case .none: refTime = nil
            case .arrival: refTime = t + moveDur; refLabel = "멈춘"
            case .enterTop: refTime = t + TimeInterval((from.y - tb) / s.speed); refLabel = "주소창 줄 아래 끝을 넘은"
            case .crossBar: refTime = t + TimeInterval((barBottom + e.leaveMargin - from.y) / s.speed); refLabel = "바 아래 끝을 지난"
            }
            print(s.name)
            DispatchQueue.main.asyncAfter(deadline: .now() + moveDur + s.hold) {
                let shown = e.readGeometry()?.barVisible ?? false
                let ok = shown == s.expect
                if ok { passed += 1 }
                print("      바 \(shown ? "보임" : "숨김")  \(ok ? "맞음" : "틀림 (기대: \(s.expect ? "보임" : "숨김"))")")
                run(i + 1)
            }
        }
        func finish() {
            e.stop()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                let shown = e.readGeometry()?.barVisible ?? false
                let back = shown == g0.barVisible
                print("되돌림: 바 \(shown ? "보임" : "숨김") \(back ? "(시작 전과 같음)" : "(시작 전과 다름!)")")
                print("시연 \(steps.count)단계 중 \(passed)단계 맞음")
                latencies.forEach { print("  \($0)") }
                exit(passed == steps.count && back ? 0 : 1)
            }
        }
        e.start()
        run(0)
    }
}
