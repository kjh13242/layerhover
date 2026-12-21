// 주간 작업 요약 창: 이번 주 Figma 작업 시간과 AI 대화 시간, 집중 시간, 파일, 페이지별 시간, 페이지 이동.
// 숫자는 사람 평가가 아니라 스스로 돌아보는 용도다. 기록은 이 Mac에만 있다.

import AppKit
import SwiftUI
import Charts
import UniformTypeIdentifiers

final class SummaryModel: ObservableObject {
    @Published var weekStart = Date()
    @Published var days: [DayStats] = []

    func reload() { days = ActivityLog.shared.week(containing: weekStart) }
    func shift(_ weeks: Int) {
        weekStart = Calendar.current.date(byAdding: .day, value: 7 * weeks, to: weekStart) ?? weekStart
        reload()
    }

    var total: DayStats {
        var t = DayStats(date: "")
        for d in days {
            t.active += d.active; t.focus += d.focus; t.longestFocus = max(t.longestFocus, d.longestFocus)
            t.edgeSwitches += d.edgeSwitches; t.manualSwitches += d.manualSwitches
            t.reveals += d.reveals; t.paletteOpens += d.paletteOpens; t.leaves += d.leaves
            for (k, v) in d.files { t.files[k, default: 0] += v }
            for (k, v) in d.pages { t.pages[k, default: 0] += v }
            t.ai += d.ai
            for (k, v) in d.aiApps { t.aiApps[k, default: 0] += v }
        }
        return t
    }

    var rangeText: String {
        guard let first = days.first?.date, let last = days.last?.date else { return "" }
        return "\(first) ~ \(last)"
    }

    /// 머리 제목: 보고 있는 주가 이번 주인지, 지난주인지
    var heading: String { SummaryModel.heading(for: weekStart, now: Date()) }
    static func heading(for day: Date, now: Date) -> String {
        // ActivityLog.week 와 같은 주 (월요일 시작)로 견준다
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        func start(_ d: Date) -> Date? { cal.dateInterval(of: .weekOfYear, for: d)?.start }
        let shown = start(day)
        if shown == start(now) { return L("이번 주 작업", "This week") }
        if let last = cal.date(byAdding: .weekOfYear, value: -1, to: now), shown == start(last) { return L("지난주 작업", "Last week") }
        return L("작업", "Work")
    }
}

/// 초 → "3시간 20분" / "45분"
func durationText(_ s: Double) -> String {
    let m = Int(s / 60)
    if m < 1 { return s > 0 ? L("1분 미만", "<1 min") : L("0분", "0 min") }
    let h = m / 60, r = m % 60
    if h == 0 { return L("\(r)분", "\(r) min") }
    return r == 0 ? L("\(h)시간", "\(h) h") : L("\(h)시간 \(r)분", "\(h) h \(r) min")
}

struct SummaryView: View {
    @ObservedObject var model: SummaryModel
    let export: () -> Void
    let erase: () -> Void

    var body: some View {
        let t = model.total
        // 창 크기는 고정이다 (SummaryView.size). 기록이 많든 적든 각 칸의 높이를 정해 두어서
        // 내용에 따라 창이나 배치가 흔들리지 않고, 스크롤 없이 한 화면에 다 보인다.
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.heading).font(.title2.weight(.semibold))
                        Text(model.rangeText).foregroundStyle(.secondary)
                    }
                    Spacer()
                    // 주 넘기기: 유리 알약 하나 (도구 막대처럼 내용 위에 뜨는 길잡이)
                    HStack(spacing: 0) {
                        Button { model.shift(-1) } label: { LHIcon(symbol: "chevron.left").frame(width: 36, height: 32) }
                            .buttonStyle(GlassSegmentStyle())
                        Button { model.weekStart = Date(); model.reload() } label: {
                            Text(L("이번 주", "This week")).font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 12).frame(height: 32)
                        }
                        .buttonStyle(GlassSegmentStyle())
                        Button { model.shift(1) } label: { LHIcon(symbol: "chevron.right").frame(width: 36, height: 32) }
                            .buttonStyle(GlassSegmentStyle())
                    }
                    .padding(4)
                    .liquidGlass(Capsule())
                }

                HStack(spacing: 12) {
                    tile(L("Figma 작업", "Figma"), durationText(t.active), nil, dot: SummaryView.figmaColor,
                         help: L("Figma가 앞에 있고 손을 대고 있던 시간", "Figma in front and you were active"))
                    tile(L("AI 대화", "AI chat"), durationText(t.ai), SummaryView.aiNote(t.aiApps), dot: SummaryView.aiColor,
                         help: L("AI 앱이나 AI 사이트가 앞에 있고 손을 대고 있던 시간", "An AI app or site in front and you were active"))
                    tile(L("집중 시간", "Focus time"), durationText(t.focus), nil,
                         help: L("Figma에서 10분 넘게 이어진 작업 구간", "Figma stretches longer than 10 minutes"))
                    tile(L("페이지 이동", "Page moves"), "\(t.edgeSwitches + t.manualSwitches)",
                         L("Layerhover \(t.edgeSwitches), 직접 \(t.manualSwitches)",
                           "Layerhover \(t.edgeSwitches), manual \(t.manualSwitches)"))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(L("하루별", "By day")).font(.headline)
                    // 날마다 막대 둘: 왼쪽 Figma(집중 + 그 밖의 작업), 오른쪽 AI. 둘의 차이가 한 주 동안 어떻게 바뀌는지 본다.
                    Chart {
                        ForEach(model.days, id: \.date) { d in
                            BarMark(x: .value(L("날짜", "Day"), weekday(d.date)),
                                    y: .value(L("시간", "Hours"), d.focus / 3600))
                                .foregroundStyle(by: .value(L("종류", "Kind"), SummaryView.kFocus))
                                .position(by: .value(L("어디", "Where"), "Figma"))
                            BarMark(x: .value(L("날짜", "Day"), weekday(d.date)),
                                    y: .value(L("시간", "Hours"), max(0, d.active - d.focus) / 3600))
                                .foregroundStyle(by: .value(L("종류", "Kind"), SummaryView.kOther))
                                .position(by: .value(L("어디", "Where"), "Figma"))
                            BarMark(x: .value(L("날짜", "Day"), weekday(d.date)),
                                    y: .value(L("시간", "Hours"), d.ai / 3600))
                                .foregroundStyle(by: .value(L("종류", "Kind"), SummaryView.kAI))
                                .position(by: .value(L("어디", "Where"), "AI"))
                        }
                    }
                    .chartForegroundStyleScale([SummaryView.kFocus: SummaryView.figmaColor,
                                                SummaryView.kOther: SummaryView.figmaColor.opacity(0.35),
                                                SummaryView.kAI: SummaryView.aiColor])
                    // 세로축은 소수 시간(1.0, 0.5) 대신 '1시간, 30분'으로
                    .chartYAxis {
                        AxisMarks(position: .trailing) { value in
                            AxisGridLine()
                            AxisValueLabel { if let h = value.as(Double.self) { Text(SummaryView.hoursLabel(h)) } }
                        }
                    }
                    .frame(height: 170)
                }
                .frame(height: 200, alignment: .top)

                HStack(alignment: .top, spacing: 20) {
                    ranking(L("파일", "Files"), t.files.map { ($0.key, nil, $0.value) })
                    ranking(L("페이지", "Pages"), t.pages.map { k, v in
                        let p = k.split(separator: "\t", maxSplits: 1).map(String.init)
                        return ((p.count > 1 ? p[1] : k).trimmingCharacters(in: .whitespaces), p.first, v)
                    })
                }
                .frame(height: SummaryView.rankingHeight, alignment: .top)

                HStack(spacing: 20) {
                    stat("arrow.up.forward.app", t.leaves, L("다른 앱", "Left Figma"), L("다른 앱으로 넘어간 횟수", "Times you left Figma"))
                    stat("sidebar.left", t.reveals, L("패널 펼치기", "Edge peeks"), L("화면 끝으로 패널을 펼친 횟수", "Panels expanded at the edge"))
                    stat("doc.text.magnifyingglass", t.paletteOpens, L("페이지 찾기", "Find Page"), L("페이지 찾기 창을 연 횟수", "Times Find Page opened"))
                    Spacer()
                    HStack(spacing: 4) {
                        LHIcon(symbol: "lock")
                        Text(L("이 Mac에만", "This Mac only"))
                    }
                    .font(.system(size: 11.5)).foregroundStyle(.tertiary)
                }
                .frame(height: 36)

                HStack {
                    Button(action: export) {
                        HStack(spacing: 8) { LHIcon(symbol: "square.and.arrow.up"); Text(L("CSV로 내보내기…", "Export CSV…")) }
                            .font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 14).frame(height: 36)
                    }
                    .buttonStyle(GlassKeyStyle(shape: Capsule()))
                    Spacer()
                    Button(role: .destructive, action: erase) {
                        HStack(spacing: 8) { LHIcon(symbol: "trash"); Text(L("기록 모두 지우기…", "Erase All…")) }
                            .font(.system(size: 12.5, weight: .medium)).foregroundStyle(.red).padding(.horizontal, 14).frame(height: 36)
                    }
                    .buttonStyle(GlassKeyStyle(shape: Capsule()))
                }
            }
            .padding(24)
        }
        .frame(width: SummaryView.size.width, height: SummaryView.size.height, alignment: .top)
        .onAppear { model.reload() }
    }

    static let figmaColor = Color.accentColor
    static let aiColor = Color(hex: 0xAF6BF0)
    static let kFocus = L("Figma 집중", "Figma focus")
    static let kOther = L("Figma 그 밖의 작업", "Figma other")
    static let kAI = L("AI 대화", "AI chat")
    /// AI 칸 아래 한 줄: 많이 쓴 앱 둘 ("Claude 3시간, ChatGPT 20분")
    static func aiNote(_ apps: [String: Double], limit: Int = 2) -> String? {
        let top = apps.filter { $0.value >= 60 }.sorted { $0.value > $1.value }.prefix(limit)
        return top.isEmpty ? nil : top.map { "\($0.key) \(durationText($0.value))" }.joined(separator: ", ")
    }
    static let rows = 5                                   // 순위에 보여 주는 줄 수 (항상 이만큼 자리를 잡아 둔다)
    static let rowHeight: CGFloat = 40
    static let rankingHeight: CGFloat = 28 + CGFloat(rows) * rowHeight
    /// 그래프 세로축 눈금: 0, 30분, 1시간, 1시간 30분
    static func hoursLabel(_ hours: Double) -> String {
        let m = Int((hours * 60).rounded())
        if m <= 0 { return "0" }
        let h = m / 60, r = m % 60
        if h == 0 { return L("\(r)분", "\(r)m") }
        return r == 0 ? L("\(h)시간", "\(h)h") : L("\(h)시간 \(r)분", "\(h)h \(r)m")
    }
    static let size = NSSize(width: 700, height: 48 + 44 + 80 + 200 + rankingHeight + 36 + 28 + 18 * 5)

    func weekday(_ date: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        f.isLenient = true   // 자정이 없는 날 (자정에 시작하는 서머타임, 산티아고, 카이로)도 읽히게
        guard let d = f.date(from: date) else { return date }
        let o = DateFormatter(); o.dateFormat = isKorean ? "E d" : "EEE d"
        o.locale = Locale(identifier: isKorean ? "ko_KR" : "en_US")
        return o.string(from: d)
    }

    private func tile(_ title: String, _ value: String, _ note: String?, dot: Color? = nil, help: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if let dot { Circle().fill(dot).frame(width: 7, height: 7) }   // 그래프의 막대 색과 같은 점
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
            Text(value).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            if let note {
                // 칸이 좁으면 첫 항목만 ("Claude 8시간, ChatGPT 1시간" → "Claude 8시간")
                ViewThatFits(in: .horizontal) {
                    Text(note).fixedSize()
                    Text(note.components(separatedBy: ", ").first ?? note).lineLimit(1)
                }
                .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 56, maxHeight: 56, alignment: .topLeading)   // 설명 줄을 뺀 만큼 낮춘다
        .padding(12)
        .background(GlassFill(radius: 10))
    }

    /// 아래 줄의 횟수: 기호 + 짧은 이름 + 횟수 (마우스를 올리지 않아도 뜻을 알게)
    private func stat(_ symbol: String, _ n: Int, _ name: String, _ meaning: String) -> some View {
        HStack(spacing: 4) {
            LHIcon(symbol: symbol)
            Text(L("\(name) \(n)회", "\(name) \(n)")).monospacedDigit()
        }
        .font(.system(size: 12.5)).foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(meaning) \(n)")
    }

    /// 순위 한 칸. 항목이 적어도 항상 rows 줄 높이를 차지한다. sub는 페이지가 속한 파일 이름.
    private func ranking(_ title: String, _ items: [(String, String?, Double)]) -> some View {
        let top = Array(items.sorted { $0.2 > $1.2 }.prefix(SummaryView.rows))
        let maxV = top.first?.2 ?? 1
        return VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.headline).frame(height: 28, alignment: .top)
            ForEach(0..<SummaryView.rows, id: \.self) { i in
                Group {
                    if i < top.count {
                        let it = top[i]
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(it.0).lineLimit(1).truncationMode(.middle)
                                if let sub = it.1 {
                                    Text(sub).lineLimit(1).truncationMode(.tail).foregroundStyle(.tertiary)
                                        .font(.caption).layoutPriority(-1)
                                }
                                Spacer(minLength: 4)
                                Text(durationText(it.2)).foregroundStyle(.secondary).monospacedDigit().fixedSize()
                            }
                            .font(.callout)
                            GeometryReader { g in
                                RoundedRectangle(cornerRadius: 2).fill(Color.accentColor.opacity(0.6))
                                    .frame(width: max(2, g.size.width * it.2 / maxV))
                            }
                            .frame(height: 4)
                        }
                    } else if i == 0 {
                        Text(L("아직 기록이 없어요", "No records yet")).foregroundStyle(.secondary)
                    } else {
                        Color.clear
                    }
                }
                .frame(height: SummaryView.rowHeight, alignment: .top)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

final class SummaryWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model = SummaryModel()
    private var refresher: Timer?

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        ActivityLog.shared.flush()
        model.weekStart = Date()
        model.reload()
        if let w = window { w.makeKeyAndOrderFront(nil); return }
        // 유리 창: 창 뒤가 비치게 하고, 제목 막대까지 같은 유리로 덮는다 (내용은 제목 막대 아래 그대로).
        let view = SummaryView(model: model,
                               export: { [weak self] in self?.export() },
                               erase: { [weak self] in self?.erase() })
        let host = NSHostingController(rootView: AnyView(view.background(WindowGlass().ignoresSafeArea())))
        if #available(macOS 13.0, *) { host.sizingOptions = [] }   // 내용에 따라 창 크기를 바꾸지 않는다
        let w = NSWindow(contentViewController: host)
        w.title = L("작업 시간", "Work Time")
        w.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        w.titlebarAppearsTransparent = true
        w.isOpaque = false; w.backgroundColor = .clear
        let size = SummaryWindow.fixedSize   // 제목 막대 자리만큼 더한 크기
        w.setContentSize(size)
        w.contentMinSize = size
        w.contentMaxSize = size
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        content = (host, view, false)
        fit(w)
        w.makeKeyAndOrderFront(nil)
        window = w
        // 화면 구성이 바뀌면 (모니터를 뽑거나 해상도를 바꿨을 때) 다시 맞춘다. 창이 다른 화면으로 가면 windowDidChangeScreen 이 맞춘다.
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { [weak self] _ in self?.refit() }
        // 열어 둔 채 옆 화면에 두어도 숫자가 따라오게, 보이는 동안 1분마다 다시 읽는다
        refresher = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard let self, self.window?.occlusionState.contains(.visible) == true else { return }
            self.model.reload()
        }
        refresher?.tolerance = 10
    }

    // 창의 내용과 지금 배치 (화면이 바뀌면 고정 배치와 스크롤 배치를 오간다)
    private var content: (host: NSHostingController<AnyView>, view: SummaryView, scrolls: Bool)?
    private var screenObserver: NSObjectProtocol?

    /// 고정 배치의 창 크기: SummaryView 에 제목 막대 자리만큼 더한다
    static let fixedSize = NSSize(width: SummaryView.size.width, height: SummaryView.size.height + 28)

    /// 보이는 곳(vis)에 맞춘 창 자리와 배치. 고정 크기가 다 들어가면 고정 배치, 아니면 보이는 높이에 스크롤 막대(scroller) 자리만큼
    /// 넓힌 스크롤 배치. 크기가 바뀔 때만 옮기고 (가운데와 위 끝을 두고 보이는 곳 안으로), 크기가 그대로면 지금 자리를 그대로 둔다.
    static func fitted(_ frame: NSRect, in vis: NSRect, scroller: CGFloat) -> (frame: NSRect, scroll: Bool) {
        let scroll = vis.height < fixedSize.height
        let size = scroll ? NSSize(width: fixedSize.width + scroller, height: vis.height) : fixedSize
        guard frame.size != size else { return (frame, scroll) }
        let x = min(max(frame.midX - size.width / 2, vis.minX), vis.maxX - size.width)
        let y = min(max(frame.maxY - size.height, vis.minY), vis.maxY - size.height)
        return (NSRect(x: x, y: y, width: size.width, height: size.height), scroll)
    }

    /// 창을 그 화면에 맞춘다. 다 들어가면 고정 배치 그대로, 화면이 낮으면 (1280x800 화면에 아래 Dock 등) 창을 보이는 높이에 맞추고
    /// 제목 막대 아래를 스크롤로 본다. 띄울 때, 그리고 창이 다른 화면으로 가거나 화면 구성이 바뀔 때 부른다.
    private func fit(_ w: NSWindow) {
        guard var c = content, let vis = (w.screen ?? NSScreen.main)?.visibleFrame else { return }
        // 마우스를 쓸 때 늘 보이는 스크롤 막대 자리만큼 넓힌다. 트랙패드처럼 막대가 내용 위에 뜨면 내용이 가운데에 놓인다.
        // (NSScroller.preferredScrollerStyle 은 스크롤 뷰를 처음 띄우기 전에는 틀릴 수 있어 보지 않는다.)
        let target = SummaryWindow.fitted(w.frame, in: vis, scroller: NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy))
        if target.scroll != c.scrolls {
            let bar = w.frame.height - w.contentLayoutRect.height   // 제목 막대 높이
            let view = c.view
            if target.scroll {
                c.host.rootView = AnyView(VStack(spacing: 0) {
                    Color.clear.frame(height: bar)
                    ScrollView { view }
                }
                .ignoresSafeArea(.container, edges: .top)
                .background(WindowGlass().ignoresSafeArea()))
            } else {
                c.host.rootView = AnyView(view.background(WindowGlass().ignoresSafeArea()))
            }
            c.scrolls = target.scroll
            content = c
        }
        guard target.frame != w.frame else { return }
        w.contentMinSize = target.frame.size
        w.contentMaxSize = target.frame.size
        w.setContentSize(target.frame.size)
        w.setFrameOrigin(target.frame.origin)
    }

    /// 창이 다른 화면으로 갔다 (모니터를 뽑았을 때, 끌어서 옮겼을 때): 그 화면에 다시 맞춘다.
    func windowDidChangeScreen(_ notification: Notification) { refit() }

    // 창을 끌고 있는 동안은 놓을 때까지 기다렸다가 맞춘다 (끄는 중에 창 크기와 자리를 바꾸지 않게)
    private var refitQueued = false
    private func refit() {
        guard let w = window, !refitQueued else { return }
        guard NSEvent.pressedMouseButtons == 0 else {
            refitQueued = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.refitQueued = false
                self?.refit()
            }
            return
        }
        fit(w)
    }

    /// 창으로 돌아올 때마다 다시 읽는다 (열어 둔 사이 쌓인 기록, 바뀐 날짜). 보고 있던 주는 그대로 둔다.
    func windowDidBecomeKey(_ notification: Notification) {
        ActivityLog.shared.flush()
        model.reload()
    }

    func windowWillClose(_ notification: Notification) {
        refresher?.invalidate(); refresher = nil
        if let o = screenObserver { NotificationCenter.default.removeObserver(o); screenObserver = nil }
        content = nil
        window = nil
    }

    /// 내보낼 CSV. 맨 앞의 BOM이 있어야 Excel이 UTF-8로 읽는다 (없으면 한글 파일, 페이지 이름이 깨진다).
    static func csvFile(_ days: [DayStats]) -> String { "\u{FEFF}" + ActivityLog.csv(days) }

    private func export() {
        ActivityLog.shared.flush()
        model.reload()   // 열어 둔 사이 쌓인 기록까지 담는다
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "Layerhover-\(model.days.first?.date ?? "week").csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? SummaryWindow.csvFile(model.days).write(to: url, atomically: true, encoding: .utf8)
    }

    private func erase() {
        let a = NSAlert()
        a.messageText = L("작업 기록을 모두 지울까요?", "Erase all activity?")
        a.informativeText = L("지금까지 모은 모든 날의 기록이 지워지고 되돌릴 수 없어요.",
                              "Every recorded day is removed. This can't be undone.")
        a.addButton(withTitle: L("지우기", "Erase"))
        a.addButton(withTitle: L("취소", "Cancel"))
        a.buttons.first?.hasDestructiveAction = true
        guard a.runModal() == .alertFirstButtonReturn else { return }
        ActivityLog.shared.eraseAll()
        model.reload()
    }
}
