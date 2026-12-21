import AppKit
import IOKit.pwr_mgt
import IOKit.ps

// 잠자기 막기: 정한 시간 동안 Mac과 화면이 저절로 잠들지 않게 한다.
//
// 2026-12-18, 사용자가 쓰던 Vorssaint의 Keep Awake를 대신하려고 만들었다. 그 앱에서 쓰던 값에 맞춘다:
// 기본 1시간, 화면도 켜 둔다(시스템 잠자기와 화면 잠자기를 둘 다 막는다), 배터리로 돌고 10% 이하면 스스로 끝낸다.
//
// - 켜고 끄는 세션이다: 다른 칸과 달리 처음엔 꺼져 있다 (켜 둔 채 시작하면 Mac이 잠들지 않는다).
// - 끝나는 시각을 벽시계로 적어 둔다: 잠자기, 업데이트로 다시 켜져도 남은 시간을 이어 간다. 시간이 지났으면 끝낸다.
// - 뚜껑을 닫으면 잠드는 것은 막지 않는다 (macOS 기본 그대로, 관리자 권한이 필요한 방식은 쓰지 않는다).
// - 막는 요청(assertion)을 만들지 못하면 만든 것을 다 풀고 꺼진 것으로 둔다.

enum KeepAwakeRules {
    /// 고를 수 있는 시간 (분). 0 = 끌 때까지
    static let choices = [30, 60, 120, 0]
    static let defaultMinutes = 60
    static let batteryFloor = 10

    /// 패널 칸 아래 줄: 남은 시간. 끌 때까지면 '계속'
    static func note(remaining: TimeInterval?, forever: Bool) -> String {
        if forever { return L("계속", "On") }
        guard let r = remaining else { return L("끔", "Off") }
        let m = max(1, Int((r / 60).rounded(.up)))
        if m < 60 { return L("\(m)분 남음", "\(m) min left") }
        let h = m / 60, rest = m % 60
        return rest == 0 ? L("\(h)시간 남음", "\(h) h left") : L("\(h)시간 \(rest)분", "\(h) h \(rest) min")
    }

    /// 시간 고르기 이름
    static func label(_ minutes: Int) -> String {
        switch minutes {
        case 0: return L("계속", "Always")
        case let m where m % 60 == 0: return L("\(m / 60)시간", "\(m / 60) h")
        default: return L("\(minutes)분", "\(minutes) min")
        }
    }

    /// 저장해 둔 끝나는 시각을 이어 갈지. -1 = 끌 때까지, 0 = 꺼짐
    static func resume(savedEnd: Double, now: Date) -> Date? {
        if savedEnd < 0 { return .distantFuture }
        if savedEnd == 0 { return nil }
        let end = Date(timeIntervalSince1970: savedEnd)
        return end > now ? end : nil
    }

    /// 배터리로 돌고 이만큼 이하면 끝낸다
    static func shouldStopForBattery(onBattery: Bool, percent: Int?) -> Bool {
        guard onBattery, let p = percent else { return false }
        return p <= batteryFloor
    }
}

final class KeepAwake {
    static let shared = KeepAwake()
    private let defaults = UserDefaults.standard
    static let minutesKey = "keepAwakeMinutes"
    static let endKey = "keepAwakeEnd"

    /// 끝나는 시각. nil = 꺼짐, distantFuture = 끌 때까지
    private(set) var end: Date?
    var isOn: Bool { end != nil }
    var forever: Bool { end == .distantFuture }
    var remaining: TimeInterval? { end.map { $0 == .distantFuture ? .infinity : max(0, $0.timeIntervalSinceNow) } }
    var minutes: Int {
        get { let m = defaults.object(forKey: KeepAwake.minutesKey) as? Int ?? KeepAwakeRules.defaultMinutes
              return KeepAwakeRules.choices.contains(m) ? m : KeepAwakeRules.defaultMinutes }
        set { defaults.set(newValue, forKey: KeepAwake.minutesKey) }
    }
    /// 켜지고 꺼질 때, 1분마다 (패널의 남은 시간)
    var onChange: (() -> Void)?

    private var system: IOPMAssertionID = 0
    private var display: IOPMAssertionID = 0
    private var tick: Timer?
    private var wake: NSObjectProtocol?

    /// 앱을 켤 때: 남은 세션이 있으면 이어 간다
    func restore() {
        guard let e = KeepAwakeRules.resume(savedEnd: defaults.double(forKey: KeepAwake.endKey), now: Date()) else {
            defaults.removeObject(forKey: KeepAwake.endKey); return
        }
        begin(until: e, resumed: true)
    }

    func toggle() { isOn ? stop("off") : start(minutes: minutes) }

    func start(minutes m: Int) {
        begin(until: m == 0 ? .distantFuture : Date().addingTimeInterval(TimeInterval(m * 60)), resumed: false)
    }

    /// 켜진 채 시간을 바꾸면 지금부터 다시 센다
    func change(minutes m: Int) {
        minutes = m
        if isOn { start(minutes: m) } else { onChange?() }
    }

    private func begin(until e: Date, resumed: Bool) {
        let b = KeepAwake.battery()
        if KeepAwakeRules.shouldStopForBattery(onBattery: b.onBattery, percent: b.percent) { stop("battery \(b.percent ?? -1)%"); return }
        if !holdAssertions() { stop("assertion failed"); return }
        end = e
        defaults.set(e == .distantFuture ? -1 : e.timeIntervalSince1970, forKey: KeepAwake.endKey)
        tick?.invalidate()
        tick = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.check() }
        tick?.tolerance = 5
        if wake == nil {
            // 잠든 동안엔 타이머가 멈춘다: 깨어나면 바로 시간을 본다
            wake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.check() }
        }
        log("awake: \(resumed ? "resumed" : "on") \(e == .distantFuture ? "until off" : "\(Int((e.timeIntervalSinceNow / 60).rounded())) min")")
        onChange?()
    }

    func stop(_ why: String) {
        let was = isOn
        releaseAssertions()
        end = nil
        defaults.removeObject(forKey: KeepAwake.endKey)
        tick?.invalidate(); tick = nil
        if let w = wake { NSWorkspace.shared.notificationCenter.removeObserver(w); wake = nil }
        if was { log("awake: off (\(why))") }
        onChange?()
    }

    /// 앱을 끌 때: 막는 요청을 푼다. 업데이트나 언어 바꾸기로 곧 다시 켜질 때만 끝나는 시각을 남겨 이어 가고,
    /// 사용자가 끄면 세션도 끝낸다 (끈 앱이 다음 로그인 때 Mac을 계속 깨워 두지 않게)
    func suspendForQuit(relaunching: Bool) {
        releaseAssertions()
        tick?.invalidate(); tick = nil
        if !relaunching { defaults.removeObject(forKey: KeepAwake.endKey) }
    }

    private func check() {
        guard let e = end else { return }
        if e != .distantFuture && e <= Date() { stop("time up"); return }
        let b = KeepAwake.battery()
        if KeepAwakeRules.shouldStopForBattery(onBattery: b.onBattery, percent: b.percent) { stop("battery \(b.percent ?? -1)%"); return }
        onChange?()
    }

    private func holdAssertions() -> Bool {
        if system == 0 {
            guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                              "Layerhover Keep Awake" as CFString, &system) == kIOReturnSuccess else { system = 0; return false }
        }
        if display == 0 {
            guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                              "Layerhover Keep Display Awake" as CFString, &display) == kIOReturnSuccess else { display = 0; return false }
        }
        return true
    }

    private func releaseAssertions() {
        if system != 0 { IOPMAssertionRelease(system); system = 0 }
        if display != 0 { IOPMAssertionRelease(display); display = 0 }
    }

    /// 전원: 배터리로 도는지, 남은 퍼센트 (배터리가 없는 Mac은 nil)
    static func battery() -> (onBattery: Bool, percent: Int?) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return (false, nil) }
        let onBattery = (IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?) == kIOPMBatteryPowerKey
        guard let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return (onBattery, nil) }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return (onBattery, cur * 100 / max)
        }
        return (onBattery, nil)
    }
}
