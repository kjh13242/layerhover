// 작업 기록: Figma를 쓴 시간을 파일, 페이지별로 모으고 페이지 이동을 센다.
// AI와 대화한 시간도 같은 규칙으로 센다 (앞에 있고 손을 대고 있던 시간). 둘을 나란히 견주려고.
// 이 Mac에만 저장한다 (~/Library/Application Support/Layerhover/Activity/날짜.json). 밖으로 보내지 않는다.

import AppKit
import IOKit

/// 하루치 기록. 시간은 초.
struct DayStats: Codable {
    var date: String
    var active: Double = 0            // Figma가 앞에 있고 사용자가 손을 대고 있던 시간
    var focus: Double = 0             // 10분 넘게 이어진 작업 구간을 합친 시간
    var longestFocus: Double = 0
    var files: [String: Double] = [:]
    var pages: [String: Double] = [:] // "파일\t페이지"
    var edgeSwitches = 0              // Layerhover로 옮긴 페이지
    var manualSwitches = 0            // 패널에서 직접 옮긴 페이지
    var reveals = 0                   // 화면 끝으로 패널을 꺼낸 횟수
    var paletteOpens = 0              // 페이지 이동 창을 연 횟수
    var leaves = 0                    // Figma에서 다른 앱으로 넘어간 횟수
    var ai: Double = 0                // AI 앱이나 AI 사이트가 앞에 있고 손을 대고 있던 시간
    var aiApps: [String: Double] = [:] // "Claude", "ChatGPT" 처럼 이름별
}

/// 예전 기록 파일(새 항목이 없는 것)도 읽히게, 없는 항목은 기본값으로 채운다.
extension DayStats {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(String.self, forKey: .date)
        active = try c.decodeIfPresent(Double.self, forKey: .active) ?? 0
        focus = try c.decodeIfPresent(Double.self, forKey: .focus) ?? 0
        longestFocus = try c.decodeIfPresent(Double.self, forKey: .longestFocus) ?? 0
        files = try c.decodeIfPresent([String: Double].self, forKey: .files) ?? [:]
        pages = try c.decodeIfPresent([String: Double].self, forKey: .pages) ?? [:]
        edgeSwitches = try c.decodeIfPresent(Int.self, forKey: .edgeSwitches) ?? 0
        manualSwitches = try c.decodeIfPresent(Int.self, forKey: .manualSwitches) ?? 0
        reveals = try c.decodeIfPresent(Int.self, forKey: .reveals) ?? 0
        paletteOpens = try c.decodeIfPresent(Int.self, forKey: .paletteOpens) ?? 0
        leaves = try c.decodeIfPresent(Int.self, forKey: .leaves) ?? 0
        ai = try c.decodeIfPresent(Double.self, forKey: .ai) ?? 0
        aiApps = try c.decodeIfPresent([String: Double].self, forKey: .aiApps) ?? [:]
    }
}

enum ActivityEvent { case edgeSwitch, manualSwitch, reveal, palette }

final class ActivityLog {
    static let shared = ActivityLog()

    var enabled = true
    static let focusMinimum: Double = 600   // 이만큼 이어져야 집중 시간으로 센다
    static let idleLimit: Double = 120      // 키보드, 마우스를 이만큼 안 쓰면 쉬는 것으로 본다
    static let breakLimit: Double = 30      // 다른 앱에 이만큼 있으면 작업 구간이 끊긴다

    // 시험할 때는 LAYERHOVER_ACTIVITY_DIR 로 다른 폴더를 쓴다 (실제 기록을 건드리지 않게)
    let dir: URL = ProcessInfo.processInfo.environment["LAYERHOVER_ACTIVITY_DIR"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Layerhover/Activity")
    private var today: DayStats
    private var lastTick: TimeInterval?
    private var lastFlush: TimeInterval = 0
    private var dirty = false
    private var streak: Double = 0          // 지금 이어지고 있는 작업 구간
    private var credited: Double = 0        // 그 가운데 이미 집중 시간에 넣은 만큼 (자정을 넘긴 구간의 지난날 몫)
    private var awaySince: TimeInterval?
    private var wasFront = false
    private var lastWall: TimeInterval?     // 마지막 tick의 continuousUptime (잠든 시간을 알려고)
    private var sessionActive = ActivityLog.onConsole()   // 빠른 사용자 전환으로 다른 사용자가 화면을 쓰는 동안은 false

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static func key(_ d: Date) -> String { dayFormat.string(from: d) }

    private init() {
        today = DayStats(date: ActivityLog.key(Date()))
        today = load(today.date) ?? today
        // 다른 사용자로 바꿔 둔 동안은 세지 않는다. 키보드, 마우스 입력은 Mac 전체에서 하나라 그 사람의 입력이 여기 작업으로 세어진다.
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.closeStretch()
            self?.sessionActive = false
        }
        ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.sessionActive = true
        }
    }

    /// 이 사용자의 세션이 지금 화면 앞에 있는가 (CGSession 의 kCGSessionOnConsoleKey). 알 수 없으면 앞에 있다고 본다.
    /// 다른 사용자가 화면을 쓰는 동안 켜지면 (자동 업데이트 뒤 다시 켜질 때 등) 세션 알림이 오지 않으니 처음 값을 여기서 읽는다.
    static func onConsole(_ session: [String: Any]? = CGSessionCopyCurrentDictionary() as? [String: Any]) -> Bool {
        session?[kCGSessionOnConsoleKey] as? Bool ?? true
    }

    /// 1초쯤마다 불린다. figmaFront: Figma가 앞에 있는지. file, page: 지금 보고 있는 파일과 페이지.
    /// ai: 앞에 있는 AI 앱이나 사이트의 이름 (Figma가 앞에 있으면 nil).
    func tick(figmaFront: Bool, file: String?, page: String?, ai: String? = nil) {
        let now = ProcessInfo.processInfo.systemUptime
        let wall = continuousUptime()
        defer { lastTick = now; lastWall = wall }
        guard enabled, sessionActive, let last = lastTick else { return }
        let dt = min(now - last, 5)  // 잠자기에서 깨어난 경우 등은 크게 세지 않는다
        rollDayIfNeeded()
        // 잠든 동안은 tick이 없고 systemUptime도 멈춘다: 두 시계가 벌어진 만큼 잔 것이다. 잠든 시간도 자리를 비운 시간으로 친다.
        let slept = lastWall.map { (wall - $0) - (now - last) } ?? 0
        if slept > 1 {
            let away = (awaySince ?? now) - slept
            if now - away > ActivityLog.breakLimit { endStreak(); awaySince = nil } else { awaySince = away }
        }

        if wasFront && !figmaFront { today.leaves += 1; dirty = true }
        wasFront = figmaFront

        let present = ActivityLog.idleSeconds() < ActivityLog.idleLimit
        if let ai, !figmaFront, present {
            today.ai += dt
            today.aiApps[ai, default: 0] += dt
            dirty = true
        }
        if figmaFront && present {
            awaySince = nil
            today.active += dt
            streak += dt
            if let file, !file.isEmpty {
                today.files[file, default: 0] += dt
                if let page, !page.isEmpty { today.pages[file + "\t" + page, default: 0] += dt }
            }
            dirty = true
        } else {
            let away = awaySince ?? now
            awaySince = away
            if now - away > ActivityLog.breakLimit { endStreak() }
        }
        if dirty && now - lastFlush > 30 { flush() }
    }

    func note(_ e: ActivityEvent) {
        guard enabled else { return }
        rollDayIfNeeded()
        switch e {
        case .edgeSwitch: today.edgeSwitches += 1
        case .manualSwitch: today.manualSwitches += 1
        case .reveal: today.reveals += 1
        case .palette: today.paletteOpens += 1
        }
        dirty = true
    }

    /// 패널 머리의 한 줄에 쓰는 숫자 (오늘 작업한 시간, 지금 쉬지 않고 이어 온 시간)
    var todayActive: Double { rollDayIfNeeded(); return today.active }
    var currentStreak: Double { streak }

    /// 구간 가운데 아직 집중 시간에 넣지 않은 몫. 10분이 안 된 구간은 0.
    static func focusShare(streak: Double, credited: Double) -> Double {
        streak >= focusMinimum ? max(0, streak - credited) : 0
    }

    /// 아직 넣지 않은 몫을 오늘 집중 시간에 넣는다. 구간은 끊지 않는다.
    private func creditStreak() {
        let share = ActivityLog.focusShare(streak: streak, credited: credited)
        guard share > 0 else { return }
        today.focus += share
        today.longestFocus = max(today.longestFocus, share)
        credited = streak
        dirty = true
    }

    private func endStreak() {
        creditStreak()
        streak = 0
        credited = 0
    }

    /// 지금 구간을 닫고 저장한다 (앱을 끝낼 때, 기록을 켜고 끌 때, 다른 사용자로 바뀔 때). 10분을 넘겼으면 집중 시간에 넣는다.
    func closeStretch() {
        rollDayIfNeeded()
        endStreak()
        awaySince = nil
        wasFront = false
        flush()
    }

    /// 기록 켜기, 끄기. 꺼 둔 동안은 쉰 것으로 보고, 다시 켜면 새 구간으로 센다.
    func setEnabled(_ on: Bool) {
        guard on != enabled else { return }
        closeStretch()
        enabled = on
    }

    private func rollDayIfNeeded() {
        let k = ActivityLog.key(Date())
        guard k != today.date else { return }
        // 자정을 넘겨도 쉬지 않았으면 구간은 이어진다. 지난날 몫은 지난날에 두고, 새날에는 그 뒤 몫만 넣는다.
        creditStreak()
        credited = streak
        flush()
        today = load(k) ?? DayStats(date: k)   // 시간대를 바꿔 이미 기록이 있는 날로 돌아가도 덮어쓰지 않게
    }

    /// 지금 이어지고 있는 작업 구간까지 넣은 오늘 기록 (요약 창에서 쓴다)
    var todayIncludingStreak: DayStats {
        var t = today
        let share = ActivityLog.focusShare(streak: streak, credited: credited)
        if share > 0 { t.focus += share; t.longestFocus = max(t.longestFocus, share) }
        return t
    }

    func flush() {
        lastFlush = ProcessInfo.processInfo.systemUptime
        guard dirty else { return }
        dirty = false
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(today) {
            try? data.write(to: dir.appendingPathComponent(today.date + ".json"), options: .atomic)
        }
    }

    func load(_ date: String) -> DayStats? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(date + ".json")) else { return nil }
        return try? JSONDecoder().decode(DayStats.self, from: data)
    }

    /// 그 주(월요일 시작) 7일치. 기록이 없는 날은 빈 값.
    func week(containing day: Date) -> [DayStats] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        let start = cal.dateInterval(of: .weekOfYear, for: day)?.start ?? day
        return (0..<7).map { i in
            let d = cal.date(byAdding: .day, value: i, to: start)!
            let k = ActivityLog.key(d)
            if k == today.date { return todayIncludingStreak }
            return load(k) ?? DayStats(date: k)
        }
    }

    /// 모든 기록을 지운다.
    func eraseAll() {
        try? FileManager.default.removeItem(at: dir)
        today = DayStats(date: ActivityLog.key(Date()))
        streak = 0
        credited = 0
        dirty = false
    }

    /// 키보드, 마우스를 마지막으로 쓴 뒤 지난 시간(초)
    static func idleSeconds() -> Double {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"), &iter) == KERN_SUCCESS else { return 0 }
        defer { IOObjectRelease(iter) }
        let entry = IOIteratorNext(iter)
        guard entry != 0 else { return 0 }
        defer { IOObjectRelease(entry) }
        guard let v = IORegistryEntryCreateCFProperty(entry, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? NSNumber else { return 0 }
        return v.doubleValue / 1_000_000_000
    }

    /// 주간 기록을 CSV로 (날짜, 종류, 파일 또는 앱, 페이지, 분). AI 시간은 종류 ai, 앱 이름으로.
    /// 페이지를 모르던 시간은 페이지 칸을, 파일이 없던 시간(Figma 홈 화면)은 파일 칸까지 비워 넣는다 (합이 작업 시간과 맞게).
    static func csv(_ days: [DayStats]) -> String {
        var rows = ["date,kind,file,page,minutes"]
        // =, +, -, @ 로 시작하는 칸은 엑셀이 수식으로 읽는다: 앞에 ' 를 붙여 글자로 둔다
        func q(_ s: String) -> String {
            let t = s.unicodeScalars.first.map { "=+-@\t\r".unicodeScalars.contains($0) } == true ? "'" + s : s
            return "\"" + t.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        for d in days {
            var figma: [(file: String, page: String, seconds: Double)] = []
            var paged: [String: Double] = [:]
            for (k, v) in d.pages {
                // 파일 칸은 그날 파일 이름 가운데 "이름\t" 로 시작하는 (가장 긴) 것으로 정확히 맞춘다. 파일 이름이 탭으로 시작하거나
                // 탭이 들어 있어도 아래 나머지에서 페이지 시간을 한 번 더 세지 않게. 맞는 이름이 없으면 첫 탭에서 나눈다.
                let file = d.files.keys.filter { k.hasPrefix($0 + "\t") }.max { $0.count < $1.count } ?? String(k.prefix { $0 != "\t" })
                figma.append((file, String(k.dropFirst(file.count + 1)), v))
                paged[file, default: 0] += v
            }
            // 3초가 안 되는 나머지는 뺀다 (0.0분으로 찍히는 줄, 더하기 오차)
            for (f, v) in d.files where v - paged[f, default: 0] >= 3 { figma.append((f, "", v - paged[f, default: 0])) }
            let noFile = d.active - d.files.values.reduce(0, +)
            if noFile >= 3 { figma.append(("", "", noFile)) }
            for r in figma.sorted(by: { $0.seconds > $1.seconds }) {
                rows.append([d.date, "figma", q(r.file), q(r.page), String(format: "%.1f", r.seconds / 60)].joined(separator: ","))
            }
            for (k, v) in d.aiApps.sorted(by: { $0.value > $1.value }) {
                rows.append([d.date, "ai", q(k), q(""), String(format: "%.1f", v / 60)].joined(separator: ","))
            }
        }
        return rows.joined(separator: "\n") + "\n"
    }
}
