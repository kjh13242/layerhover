import AppKit
import QuartzCore

// 부드러운 스크롤: 마우스 휠 한 칸을 끊기지 않는 짧은 미끄러짐으로 바꾼다. 트랙패드와 Magic Mouse는 건드리지 않는다.
//
// 2026-12-18, 사용자가 쓰던 Vorssaint의 부드러운 스크롤을 대신하려고 만들었다. 같은 느낌이 나도록 그 앱의 값을 그대로 쓴다
// (휠 한 칸 40pt, 반응 시간 상수 0.082초, 최소 속도 60pt/초, 1pt 남으면 끝). 휠 한 칸이 가는 거리는 macOS 기본과 같다
// (Chrome도 한 칸에 40pt 간다): 빨라지지 않고 부드러워지기만 한다.
//
// 동작
// - 세션 이벤트 탭(앞에 끼움)에서 휠 이벤트를 받아, 마우스 휠이면 삼키고 같은 앱(pid)에 작은 픽셀 스크롤을 화면 주기마다 보낸다.
//   우리가 보낸 이벤트는 그 앱으로 바로 가서 다른 탭(우리 것 포함)을 다시 지나지 않는다. 표시(eventSourceUserData)도 붙인다.
// - 탭과 시계는 따로 만든 스레드 하나에서 돈다: 탭이 느리면 온 시스템의 휠이 느려지므로 주 스레드와 떨어뜨린다. 잠금이 필요 없다.
// - 시계는 macOS 14부터 마우스가 있는 화면의 display link(60, 120Hz에 맞춘다), 13은 1/120초 타이머. 시간으로 나눠 계산해서
//   화면 주기가 달라도 빠르기가 같다. 미끄러짐이 끝나면 시계를 멈춘다 (가만히 있을 때 하는 일이 없다).
//
// 그대로 두는 것
// - 트랙패드, Magic Mouse: 연속 이벤트에 단계(phase)가 붙어 온다. 단계 있는 이벤트 뒤 1초 안의 단계 없는 연속 이벤트도 (관성 끝자락)
// - ⌃를 누른 채: 확대 (시스템 확대, 앱 확대)는 한 칸씩 그대로. ⌘, ⌥는 Vorssaint처럼 부드럽게 하되 그 키를 그대로 붙여 보낸다
//   (Figma에서 ⌘+휠 확대가 부드럽게 된다)
// - Layerhover 자신의 창, Dock(런치패드, 미션 컨트롤), 로그인 창, 원격 데스크톱과 가상 머신 앱, 게임
// - 다른 부드러운 스크롤 앱(Vorssaint, Mos, LinearMouse)이 보낸 이벤트
//
// 지키는 것
// - 앱마다 읽는 값이 달라 세 값을 다 나눠 보낸다: 픽셀(PointDelta, Chrome, Figma, AppKit), 줄(DeltaAxis, 옛 앱), 고정소수(FixedPt).
//   정수 값은 남는 소수를 다음 프레임으로 넘겨, 한 칸 동안 보낸 합이 원래 한 칸과 같다. 줄 값을 쓰면 다른 두 값이 바뀌므로 줄을 먼저 쓴다.
// - 미끄러지는 중에 앱, 창이 바뀌거나 마우스가 24pt 넘게 움직이거나 수정키가 바뀌면 남은 것을 버리고 새로 시작한다.
//   반대 방향 휠은 남은 것을 버린다. 같은 방향은 더한다.
// - 탭이 꺼지면(시스템이 느린 탭을 끈다) 다시 켠다. 손쉬운 사용 권한이 없어지면 탭을 걷는다 (남겨 두면 휠이 멎는다).
// - 잠자기, 화면 바뀜, 사용자 전환 때는 미끄러짐을 버린다.

/// 부드러운 정도 한 단계. tau: 반응 시간 상수 (클수록 길게 미끄러진다). floor: 끝자락 최소 속도 (낮을수록 끝을 오래 끈다).
/// gain: 미는 거리 배율 (1보다 크면 휠을 멈춘 뒤에도 관성으로 더 간다).
/// 2026-12-21: 예전 세 단계는 tau만 달라서, 한 칸이 10~13pt인 Logi 마우스에서는 끝나는 시간이 0.11, 0.14, 0.16초로 거의 같았다.
/// 작은 칸에서도 다르게 느껴지도록 끝자락과 관성을 단계마다 달리했다. '보통'은 Vorssaint 기본값 그대로다.
struct GlideFeel: Equatable {
    let tau: Double, floor: Double, gain: Double
    static let light = GlideFeel(tau: 0.04, floor: 80, gain: 1)       // 거의 바로 멈춘다
    static let normal = GlideFeel(tau: 0.082, floor: 60, gain: 1)     // Vorssaint 기본 (반응 65)
    static let strong = GlideFeel(tau: 0.16, floor: 50, gain: 1.3)    // 길게 감속하고 관성으로 30% 더 간다 (끝자락은 60Hz에서 프레임마다 1pt쯤: 더 느리면 한 프레임씩 건너 계단처럼 보인다)
}

/// 한 축(세로, 가로)의 남은 미끄러짐. 화면을 읽지 않는 계산이라 자동 시험으로 확인한다.
struct GlideAxis: Equatable {
    static let tau = 0.082          // 반응 시간 상수 (Vorssaint 반응 65). 부드러운 정도 '보통'
    /// 부드러운 정도 [약하게, 보통, 강하게]
    static let feels = [GlideFeel.light, .normal, .strong]
    static let minSpeed = 60.0      // pt/초: 끝자락이 기어가지 않게
    static let maxStep = 0.05       // 프레임 사이가 이보다 길어도 이만큼만 (멈췄다 온 첫 프레임이 튀지 않게)
    static let finish = 1.0         // 남은 것이 이 이하면 한 번에 보내고 끝

    var remaining = 0.0             // 아직 보내지 않은 픽셀 (부호 = 방향)
    var lines = 0.0                 // 아직 보내지 않은 줄 수
    var fixed = 0.0                 // 아직 보내지 않은 고정소수 값
    var pxCarry = 0.0, lineCarry = 0.0

    var idle: Bool { remaining == 0 && lines == 0 && fixed == 0 }

    mutating func add(px: Double, lines l: Double, fixed f: Double) {
        if px * remaining < 0 { self = GlideAxis() }     // 반대 방향: 남은 것을 버리고 새로
        remaining += px; lines += l; fixed += f
    }

    /// 한 프레임에 보낼 몫. dt = 지난 프레임에서 흐른 시간(초)
    mutating func step(_ dt: Double, feel: GlideFeel = .normal) -> (pt: Int64, line: Int64, fixed: Double) {
        guard !idle else { return (0, 0, 0) }
        let r = abs(remaining)
        let e = min(max(dt, 0), GlideAxis.maxStep)
        var d = r
        if r > GlideAxis.finish {
            d = r * (1 - exp(-e / feel.tau))
            d = min(max(d, feel.floor * e), r)
        }
        let done = d >= r
        let share = r > 0 ? d / r : 1
        let sign: Double = remaining < 0 ? -1 : 1
        let dl = done ? lines : lines * share
        let df = done ? fixed : fixed * share
        remaining = done ? 0 : remaining - sign * d
        lines -= dl; fixed -= df
        // 정수 값: 소수는 다음 프레임으로 넘기고, 마지막 프레임은 반올림한다
        let p = sign * d + pxCarry
        let pi = done ? p.rounded() : p.rounded(.towardZero)
        pxCarry = done ? 0 : p - pi
        let l = dl + lineCarry
        let li = done ? l.rounded() : l.rounded(.towardZero)
        lineCarry = done ? 0 : l - li
        if done { self = GlideAxis() }
        return (Int64(pi), Int64(li), df)
    }
}

enum SmoothScrollRules {
    /// 휠 한 칸이 가는 픽셀 (Vorssaint 기본 40, macOS 기본과 같다)
    static let step = 40.0
    /// 단계 있는 이벤트(트랙패드) 뒤 이 시간 안의 연속 이벤트는 트랙패드로 본다
    static let gestureGrace = 1.0
    /// 미끄러지는 중 마우스가 이만큼 넘게 움직이면 새로 시작한다
    static let drift = 24.0
    /// 다른 부드러운 스크롤 앱이 보낸 이벤트 표시 (Vorssaint VORS, VORH, Mos, LinearMouse)
    static let foreignMarks: Set<Int64> = [0x564F_5253, 0x564F_5248, 0x4D4F_5353_4D4F_4F54, 0x534D_4F4F_5448]
    /// 우리 표시 ("LHSCRL")
    static let mark: Int64 = 0x4C48_5343_524C
    /// 건드리지 않는 앱
    static let excludedIDs: Set<String> = [
        "com.apple.dock", "com.apple.loginwindow", "com.apple.ScreenSharing", "com.apple.RemoteDesktop",
        "com.microsoft.rdc.macos", "com.microsoft.rdc.macos.beta", "com.microsoft.WindowsApp",
        "com.teamviewer.TeamViewer", "com.anydesk.anydesk", "com.parsec.www", "com.realvnc.vncviewer",
        "com.parallels.desktop.console", "com.vmware.fusion", "com.utmapp.UTM", "com.citrix.receiver.icaviewer.mac",
    ]

    enum Kind: Equatable { case notch, fineWheel, gesture }

    /// 이벤트 종류: 연속이 아니면 휠 한 칸. 단계가 있으면 트랙패드 손짓. 단계 없는 연속은 고해상도 휠
    /// (단, 손짓 바로 뒤 1초 안에 scrollCount가 붙어 오면 트랙패드 끝자락)
    static func kind(continuous: Bool, phase: Int64, momentum: Int64, scrollCount: Int64, sinceGesture: Double) -> Kind {
        if !continuous { return .notch }
        if phase != 0 || momentum != 0 { return .gesture }
        if scrollCount != 0 && sinceGesture < gestureGrace { return .gesture }
        return .fineWheel
    }

    /// 다른 프로그램이 휠 칸을 그대로 다시 보낸 것 (Logi Options+ 같은 마우스 앱): 연속 표시가 붙어도 줄 수가 있고
    /// 고정소수 값이 딱 떨어진다. 이미 부드럽게 나눈 이벤트는 고정소수 값이 소수로 쪼개져 온다.
    static func repostedNotch(line: Double, fixed: Double) -> Bool {
        line != 0 && abs(fixed) >= 1 && abs(fixed - fixed.rounded()) < 0.001
    }

    /// 한 축의 픽셀 거리. 휠 한 칸: 고정소수 값(가속이 들어 있다, 없으면 줄 수) × 40. 고해상도 휠: 픽셀 값 그대로 (없으면 고정소수 × 10)
    static func pixels(kind: Kind, line: Double, fixed: Double, point: Double) -> Double {
        switch kind {
        case .notch: return (fixed != 0 ? fixed : line) * step
        case .fineWheel: return point != 0 ? point * step / 40 : fixed * 10 * step / 40
        case .gesture: return 0
        }
    }

    /// ⇧를 누른 채 세로로만 온 값은 가로로 옮긴다 (시스템이 다 옮기지 않는 경우가 있다)
    static func axes(vertical v: Double, horizontal h: Double, shift: Bool) -> (v: Double, h: Double) {
        shift && h == 0 && v != 0 ? (0, v) : (v, h)
    }
}

final class SmoothScroll: NSObject {
    static let shared = SmoothScroll()

    /// 사용자가 켜 둔 상태 (권한이 없거나 사용자 전환 중이면 탭은 잠시 걷혀 있어도 이 값은 그대로)
    private(set) var wanted = false
    /// 지금 탭이 깔려 있다 (시험, 로그용)
    var active: Bool { tap != nil }

    // 아래는 모두 스크롤 스레드에서만 만진다
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var runLoop: CFRunLoop?
    private var y = GlideAxis(), x = GlideAxis()
    private var template: CGEvent?
    private var latch: (pid: pid_t, window: Int64, flags: UInt64, at: CGPoint)?
    private var lastGesture: Double = -100
    private var running = false
    private var lastFrame: CFTimeInterval = 0
    private var link: AnyObject?                  // CADisplayLink (macOS 14+)
    private var timer: CFRunLoopTimer?
    private var excluded: Set<pid_t> = []         // 주 스레드가 앱 목록으로 만들어 넘긴다 (탭 안에서는 찾아보지 않는다)
    private var liveTap: CFMachPort?              // 탭이 꺼졌을 때 다시 켜는 데 쓰는, 스크롤 스레드 것
    private var health: Timer?
    private var restarts: [TimeInterval] = []
    private var observers: [NSObjectProtocol] = []
    private var sessionActive = true
    private var feel = GlideFeel.normal          // 스크롤 스레드 것

    /// 부드러운 정도 0 약하게, 1 보통, 2 강하게
    func setFeel(_ i: Int) {
        let f = GlideAxis.feels[min(max(i, 0), GlideAxis.feels.count - 1)]
        if runLoop == nil { feel = f } else { perform { self.feel = f } }
    }

    // MARK: 켜고 끄기 (주 스레드)

    func setEnabled(_ on: Bool) {
        guard on != wanted else { return }
        wanted = on
        if on {
            startThread()
            observe()
            health = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.checkHealth() }
            install()
        } else {
            health?.invalidate(); health = nil
            observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0); NotificationCenter.default.removeObserver($0) }
            observers = []
            uninstall()
        }
        log("scroll: \(on ? "on" : "off")\(on && !active ? " (waiting for permission)" : "")")
    }

    private func startThread() {
        guard runLoop == nil else { return }
        let ready = DispatchSemaphore(value: 0)
        let t = Thread { [weak self] in
            self?.runLoop = CFRunLoopGetCurrent()
            ready.signal()
            // 할 일이 없어도 돌림판이 멈추지 않게 빈 포트를 하나 건다
            RunLoop.current.add(NSMachPort(), forMode: .common)
            while true { RunLoop.current.run(mode: .default, before: .distantFuture) }
        }
        t.name = "layerhover.smooth-scroll"
        t.qualityOfService = .userInteractive
        t.start()
        ready.wait()
    }

    private func perform(_ block: @escaping () -> Void) {
        guard let rl = runLoop else { return }
        CFRunLoopPerformBlock(rl, CFRunLoopMode.commonModes.rawValue, block)
        CFRunLoopWakeUp(rl)
    }

    /// 탭을 깐다. 권한이 없거나 사용자 전환 중이면 깔지 않고, 건강 확인이 나중에 다시 깐다.
    private func install() {
        guard wanted, tap == nil, sessionActive, AXIsProcessTrusted() else { return }
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue) | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        // 앞에 끼운다: 다른 부드러운 스크롤 앱(Vorssaint 등)이 함께 켜져 있어도 우리가 먼저 받아 한 번만 부드럽게 한다
        guard let t = CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: SmoothScroll.callback,
                                        userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            log("scroll: tap not created"); return
        }
        tap = t
        let src = CFMachPortCreateRunLoopSource(nil, t, 0)
        source = src
        perform {
            if let rl = self.runLoop { CFRunLoopAddSource(rl, src, .commonModes) }
            self.liveTap = t
            CGEvent.tapEnable(tap: t, enable: true)
        }
        refreshExcluded()
        rebindClock()
    }

    private func uninstall() {
        guard let t = tap else { return }
        tap = nil
        let src = source; source = nil
        perform {
            self.cancel()
            self.liveTap = nil
            CGEvent.tapEnable(tap: t, enable: false)
            if let src, let rl = self.runLoop { CFRunLoopRemoveSource(rl, src, .commonModes) }
            CFMachPortInvalidate(t)
            if #available(macOS 14.0, *) { (self.link as? CADisplayLink)?.invalidate() }
            self.link = nil
        }
    }

    /// 2초마다: 꺼진 탭 다시 켜기 (1분에 3번까지: 주 스레드가 막혀 있으면 되풀이해 온 입력을 멈추게 할 수 있다),
    /// 권한이 없어지면 걷기, 권한이 돌아오면 다시 깔기
    private func checkHealth() {
        guard wanted else { return }
        let trusted = AXIsProcessTrusted()
        if !trusted, tap != nil { log("scroll: permission lost, tap removed"); uninstall(); return }
        if tap == nil { if trusted && sessionActive { install(); if tap != nil { log("scroll: tap installed") } }; return }
        guard let t = tap, !CGEvent.tapIsEnabled(tap: t) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        restarts = restarts.filter { now - $0 < 60 }
        guard restarts.count < 3 else { return }
        restarts.append(now)
        perform { self.cancel() }
        CGEvent.tapEnable(tap: t, enable: true)
        log("scroll: tap re-enabled")
    }

    private func observe() {
        guard observers.isEmpty else { return }
        let ws = NSWorkspace.shared.notificationCenter
        let drop: (Notification) -> Void = { [weak self] _ in self?.perform { self?.cancel() } }
        observers.append(ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main, using: drop))
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observers.append(ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.rebindClock() })
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.rebindClock() })
        observers.append(ws.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.sessionActive = false; self?.uninstall()
        })
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.refreshExcluded() })
        }
        observers.append(ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.sessionActive = true; self?.install()
        })
    }

    /// 마우스가 있는 화면의 display link로 시계를 다시 묶는다 (주 스레드)
    private func rebindClock() {
        guard tap != nil else { return }
        guard #available(macOS 14.0, *) else { perform { self.cancel() }; return }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        let l = screen.displayLink(target: self, selector: #selector(linkFired(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.isPaused = true
        perform {
            self.cancel()
            (self.link as? CADisplayLink)?.invalidate()
            l.add(to: .current, forMode: .common)
            self.link = l
        }
    }

    // MARK: 탭 (스크롤 스레드)

    private static let callback: CGEventTapCallBack = { _, type, event, info in
        guard let info else { return Unmanaged.passUnretained(event) }
        let me = Unmanaged<SmoothScroll>.fromOpaque(info).takeUnretainedValue()
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            me.cancel()
            if let t = me.liveTap { CGEvent.tapEnable(tap: t, enable: true) }
        case .flagsChanged:
            if event.flags.contains(.maskControl) { me.cancel() }
        case .scrollWheel:
            if me.absorb(event) { return nil }
        default: break
        }
        return Unmanaged.passUnretained(event)
    }

    private static let windowField = CGEventField(rawValue: 91)!     // kCGMouseEventWindowUnderMousePointer

    /// true = 원래 이벤트를 삼켰다 (부드럽게 다시 보낸다)
    private func absorb(_ e: CGEvent) -> Bool {
        let marker = e.getIntegerValueField(.eventSourceUserData)
        if marker == SmoothScrollRules.mark || SmoothScrollRules.foreignMarks.contains(marker) { return false }
        let now = CACurrentMediaTime()
        stampUnits(e.timestamp)
        let phase = e.getIntegerValueField(.scrollWheelEventScrollPhase)
        let momentum = e.getIntegerValueField(.scrollWheelEventMomentumPhase)
        let kind = SmoothScrollRules.kind(continuous: e.getIntegerValueField(.scrollWheelEventIsContinuous) != 0,
                                          phase: phase, momentum: momentum,
                                          scrollCount: e.getIntegerValueField(.scrollWheelEventScrollCount),
                                          sinceGesture: now - lastGesture)
        if kind == .gesture {
            if phase != 0 || momentum != 0 { lastGesture = now }
            cancel(); return false
        }
        if e.flags.contains(.maskControl) { cancel(); return false }
        let pid = pid_t(truncatingIfNeeded: e.getIntegerValueField(.eventTargetUnixProcessID))
        if pid == getpid() || excluded.contains(pid) { cancel(); return false }
        let ly = Double(e.getIntegerValueField(.scrollWheelEventDeltaAxis1))
        let lx = Double(e.getIntegerValueField(.scrollWheelEventDeltaAxis2))
        let fy = e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        let fx = e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
        // 다른 프로그램이 만든 고해상도 휠 이벤트: 휠 칸을 그대로 다시 보낸 것(마우스 앱)은 그 픽셀 거리 그대로 부드럽게 하고,
        // 이미 잘게 나눈 것(화면 공유, 다른 부드러운 스크롤 앱)은 그대로 둔다.
        // 거리는 마우스 앱이 정한 것(Logi Options+는 한 칸에 10~13pt, 빨리 돌리면 더 크게)을 따른다: Vorssaint도 그렇다.
        // (1.9.10은 한 칸을 40pt로 바꿔 Logi 마우스에서 4~5배 멀리, 빠르게 갔다. 2026-12-21 같은 입력으로 Vorssaint와 재어 고쳤다.)
        if kind == .fineWheel, e.getIntegerValueField(.eventSourceUnixProcessID) != 0,
           !SmoothScrollRules.repostedNotch(line: ly, fixed: fy), !SmoothScrollRules.repostedNotch(line: lx, fixed: fx) {
            cancel(); return false
        }
        let py = Double(e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1))
        let px = Double(e.getIntegerValueField(.scrollWheelEventPointDeltaAxis2))
        let shift = e.flags.contains(.maskShift)
        let pv = SmoothScrollRules.pixels(kind: kind, line: ly, fixed: fy, point: py)
        let ph = SmoothScrollRules.pixels(kind: kind, line: lx, fixed: fx, point: px)
        let moved = SmoothScrollRules.axes(vertical: pv, horizontal: ph, shift: shift)
        let swap = moved.h != ph
        guard moved.v != 0 || moved.h != 0 else { return false }

        // 같은 앱, 같은 창, 같은 자리, 같은 수정키일 때만 이어 간다
        let window = e.getIntegerValueField(SmoothScroll.windowField)
        let flags = e.flags.rawValue & (CGEventFlags.maskShift.rawValue | CGEventFlags.maskCommand.rawValue | CGEventFlags.maskAlternate.rawValue)
        let at = e.location
        if let l = latch, l.pid != pid || l.window != window || l.flags != flags || hypot(at.x - l.at.x, at.y - l.at.y) > SmoothScrollRules.drift {
            cancel()
        }
        latch = (pid, window, flags, at)          // 움직임은 바로 앞 칸에서부터 잰다 (굴리며 마우스를 옮겨도 끊기지 않게)
        template = e.copy()
        y.add(px: moved.v * feel.gain, lines: swap ? 0 : ly, fixed: swap ? 0 : fy)
        x.add(px: moved.h * feel.gain, lines: swap ? ly : lx, fixed: swap ? fy : fx)
        startClock()
        return true
    }

    /// 이벤트 시각의 단위 (Apple 실리콘은 mach 시각, 그 밖은 나노초인 경우가 있다): 원래 이벤트 시각과 가까운 쪽으로 정해
    /// 우리가 보내는 프레임에도 같은 단위로 지금 시각을 붙인다 (앱이 빠르기를 시각으로 계산한다). 모르면 붙이지 않는다.
    private var stampIsMach: Bool?
    private func stampUnits(_ t: CGEventTimestamp) {
        guard stampIsMach == nil, t > 0 else { return }
        let mach = mach_absolute_time(), ns = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        stampIsMach = (mach > t ? mach - t : t - mach) < (ns > t ? ns - t : t - ns)
    }

    /// 건드리지 않을 앱(Dock, 원격 데스크톱, 가상 머신, 게임)의 pid 목록. 앱이 켜지고 꺼질 때마다 주 스레드에서 다시 만든다.
    private var gameCache: [URL: Bool] = [:]       // 주 스레드 것
    private func refreshExcluded() {
        guard tap != nil else { return }
        var set: Set<pid_t> = []
        for app in NSWorkspace.shared.runningApplications {
            if SmoothScrollRules.excludedIDs.contains(app.bundleIdentifier ?? "") { set.insert(app.processIdentifier); continue }
            guard app.activationPolicy == .regular, let url = app.bundleURL else { continue }
            let game = gameCache[url] ?? {
                let cat = Bundle(url: url)?.infoDictionary?["LSApplicationCategoryType"] as? String ?? ""
                let g = cat.hasSuffix("games"); gameCache[url] = g; return g
            }()
            if game { set.insert(app.processIdentifier) }
        }
        perform { self.excluded = set }
    }

    // MARK: 시계 (스크롤 스레드)

    private func startClock() {
        guard !running else { return }
        running = true
        lastFrame = CACurrentMediaTime() - 1.0 / 60        // 첫 프레임은 바로, 1/60초만큼
        frame(CACurrentMediaTime())
        guard running else { return }
        if #available(macOS 14.0, *), let l = link as? CADisplayLink { l.isPaused = false; return }
        let t = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + 1.0 / 120, 1.0 / 120, 0, 0) { [weak self] _ in
            self?.frame(CACurrentMediaTime())
        }
        if let rl = runLoop { CFRunLoopAddTimer(rl, t, .commonModes) }
        timer = t
    }

    private func stopClock() {
        running = false
        if #available(macOS 14.0, *), let l = link as? CADisplayLink { l.isPaused = true }
        if let t = timer { CFRunLoopTimerInvalidate(t); timer = nil }
    }

    @available(macOS 14.0, *)
    @objc private func linkFired(_ l: CADisplayLink) { frame(CACurrentMediaTime()) }

    private func frame(_ now: CFTimeInterval) {
        guard running else { return }
        let dt = now - lastFrame
        lastFrame = now
        let fy = y.step(dt, feel: feel), fx = x.step(dt, feel: feel)
        if fy.pt != 0 || fx.pt != 0 || fy.line != 0 || fx.line != 0 {
            post(fy, fx)
        } else if !y.idle || !x.idle {
            y.fixed += fy.fixed; x.fixed += fx.fixed        // 보내지 않은 프레임의 고정소수 몫은 남겨 둔다
        }
        if y.idle && x.idle { stopClock(); template = nil; latch = nil }
    }

    private func post(_ fy: (pt: Int64, line: Int64, fixed: Double), _ fx: (pt: Int64, line: Int64, fixed: Double)) {
        guard let e = template?.copy(), let pid = latch?.pid else { return }
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        e.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
        e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
        e.setIntegerValueField(.scrollWheelEventScrollCount, value: 0)
        // 순서가 중요하다: 줄 값을 쓰면 픽셀, 고정소수 값이 다시 계산된다
        e.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: fy.line)
        e.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: fx.line)
        e.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: fy.pt)
        e.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: fx.pt)
        e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: fy.fixed)
        e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: fx.fixed)
        e.setIntegerValueField(.eventSourceUserData, value: SmoothScrollRules.mark)
        if let mach = stampIsMach { e.timestamp = mach ? mach_absolute_time() : clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
        if pid > 0 { e.postToPid(pid) } else { e.post(tap: .cgSessionEventTap) }
    }

    /// 남은 미끄러짐을 버린다 (스크롤 스레드)
    private func cancel() {
        y = GlideAxis(); x = GlideAxis(); template = nil; latch = nil
        if running { stopClock() }
    }

    // MARK: 시험용 (화면, 이벤트 없이 미끄러짐만 계산)

    /// 휠 한 칸들을 times(초)에 넣고 fps로 돌렸을 때 프레임마다 보내는 픽셀. 자동 시험이 쓴다.
    static func simulate(notches: [(at: Double, px: Double)], fps: Double, until end: Double, feel: GlideFeel = .normal) -> [(t: Double, pt: Int64)] {
        var axis = GlideAxis()
        var out: [(Double, Int64)] = []
        var pending = notches.sorted { $0.at < $1.at }
        var t = 0.0, last = -1.0 / 60, running = false
        let dt = 1.0 / fps
        while t <= end {
            while let n = pending.first, n.at <= t + 1e-9 {
                pending.removeFirst()
                axis.add(px: n.px * feel.gain, lines: n.px > 0 ? 1 : -1, fixed: n.px > 0 ? 1 : -1)
                if !running { running = true; last = t - 1.0 / 60 }
            }
            if running {
                let s = axis.step(t - last, feel: feel); last = t
                if s.pt != 0 { out.append((t, s.pt)) }
                if axis.idle { running = false }
            }
            t += dt
        }
        return out
    }
}
