// 패널 칸 자리 바꾸기: macOS 제어 센터의 편집을 따른다.
//
// 2026-12-15 macOS 27.2.1에서 제어 센터 편집을 60Hz, 120Hz로 녹화해 잰 값 (화면까지 가는 21ms는 뺐다):
//  - 들어가기: 패널 맨 아래 '편집' 알약 (제어 센터의 '제어 항목 편집' 자리). 칸은 흔들지 않고, 왼쪽 위에 빼기 단추
//    (20pt, 칸 모서리에서 -2pt)가 되튐 없는 스프링 0.35초로 나타난다. ⌘를 누른 채 끌면 편집 없이 바로 옮긴다 (메뉴 막대와 같은 지름길).
//  - 누름: 28ms 뒤 0.033초에 걸쳐 밝아지고 1.6% 커진다.
//  - 집기: 1pt만 움직여도 26ms 뒤에 집는다 (0.5pt로는 안 집는다). 빼기 단추가 모두 그 화면에 숨고, 원래 자리에 같은 모양의
//    어두운 구멍(유리 없이 검정 29%)이 생긴다. 집은 칸은 83ms 뒤에 평소 칸과 같은 유리로, 크기 그대로, 그림자 없이,
//    기호와 글자는 50%로 포인터를 1:1로 따라온다. 그 밑의 칸은 흐려져 글자가 읽히지 않는다 (흰 동그라미만 번져 보인다).
//    누른 칸은 흰색 29%만큼 밝아진다 (같은 바탕에서 잰 색, 조사 노트 5절).
//  - 비켜 주기: 끄는 칸의 가운데(최근 25ms 속도로 0.09초 앞까지 내다본 자리)가 든 자리를, 최근 0.15초 동안 움직인 길이로 잰
//    속도가 215pt/s 아래인 채 0.165초 머물면 받아들인다 (조사 노트 4절, 32번 실측에 가장 잘 맞은 규칙: 평균제곱근 24ms).
//    천천히 끌면 움직이는 중에도, 빠르게 끌면 멈췄을 때 비킨다. 칸 사이 틈이나 밖이면 처음 자리. 옆 칸은 되튐 없는 스프링 0.5초.
//  - 놓기: 50ms 뒤 집은 칸과 구멍이 사라지고, 칸이 제 모습으로 새 자리로 같은 스프링으로 간다. 빼기 단추도 그 화면에.
//    움직이는 칸을 다시 잡을 수 있다.
// 제어 센터와 다르게 한 것 (조사 노트 6절): 끄는 중 Esc와 패널 밖에 놓기는 취소 (제어 센터는 Esc가 편집을 끝내며 저장한다),
//  놓은 칸은 놓은 곳에서 새 자리로 간다 (제어 센터는 원래 자리에 다시 나타났다가 가서, 비켜 준 칸 위로 튀어 보인다: 녹화로 확인),
//  키보드(Tab으로 고르고 Space로 집고 화살표로 옮기기)와 VoiceOver '앞으로 옮기기', '뒤로 옮기기',
//  순서와 숨긴 칸만 저장하고 앞에서부터 빈자리를 채운다, 편집에 들어갈 때 다른 창을 숨기지 않는다 (가릴 창이 없다).
// 숨긴 칸은 편집 중에만 아래 줄에 흐리게 보이고 더하기 단추로 돌아온다. 숨겨도 그 기능은 그대로 돈다.

import AppKit
import SwiftUI

/// 패널에서 옮기고 숨길 수 있는 칸
enum PanelTile {
    /// 기본 순서: 큰 칸, 패널 펼치기, 부드러운 스크롤, 페이지 찾기, 아이콘, 북마크바, 잠자기 막기 (2열 4줄을 빈자리 없이 채운다).
    /// 1.9.9에서 '작업 시간' 칸(log)을 '부드러운 스크롤'로 바꿨다: 저장된 순서의 log 자리를 scroll이 이어받는다.
    /// 작업 시간 기록은 큰 칸(누르면 작업 시간 창)과 설정 > 일반에서 켜고 끈다.
    static let all = ["today", "reveal", "scroll", "page", "icon", "chrome", "awake"]
    static let orderKey = "panelTileOrder"
    static let hiddenKey = "panelTileHidden"

    /// 칸 높이 (단위 수). 폭은 모두 2단위(140pt)라 격자는 2열이다
    static func rows(_ id: String) -> Int { id == "today" ? 2 : 1 }

    static func title(_ id: String) -> String {
        switch id {
        case "today": return L("오늘 작업", "Today")
        case "reveal": return L("패널 펼치기", "Edge Peek")
        case "scroll": return L("부드러운 스크롤", "Scrolling")
        case "awake": return L("잠자기 막기", "Keep Awake")
        case "page": return L("페이지 찾기", "Find Page")
        case "icon": return L("아이콘", "Icon")
        case "chrome": return L("북마크바", "Bookmarks")
        default: return id
        }
    }

    /// 칸 모양: 높이 한 단위는 알약, 큰 칸은 둥글기 30 (MenuPanelView와 같다)
    static func shape(_ id: String) -> AnyShape {
        rows(id) == 2 ? AnyShape(RoundedRectangle(cornerRadius: 30, style: .circular)) : AnyShape(Capsule())
    }

    /// 저장된 순서를 지금 아는 칸에 맞춘다: 모르는 칸과 겹친 칸은 빼고, 새로 생긴 칸은 기본 순서의 제자리로 넣는다
    static func normalize(order: [String], hidden: [String]) -> (order: [String], hidden: [String]) {
        // 1.9.8까지의 작업 시간 칸(log) 자리는 부드러운 스크롤이 이어받는다 (숨겨 둔 log는 그냥 빠진다: 새 칸은 보인다)
        let order = order.map { $0 == "log" && !order.contains("scroll") ? "scroll" : $0 }
        var o: [String] = [], h: [String] = []
        for id in order where all.contains(id) && !o.contains(id) { o.append(id) }
        for id in hidden where all.contains(id) && !o.contains(id) && !h.contains(id) { h.append(id) }
        for (d, id) in all.enumerated() where !o.contains(id) && !h.contains(id) {
            let before = all[..<d].filter { o.contains($0) }
            let at = before.last.flatMap { o.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            o.insert(id, at: at)
        }
        return (o, h)
    }

    /// 칸들을 순서대로 2열 격자의 첫 빈자리에 채운다 (줄을 위에서부터, 줄 안에서는 왼쪽부터)
    static func pack(_ ids: [String]) -> (frames: [String: CGRect], height: CGFloat) {
        let unit = MenuPanelView.unit, gap = MenuPanelView.gap, column = MenuPanelView.column
        var used = Set<Int>(), frames: [String: CGRect] = [:], rowsUsed = 0
        for id in ids {
            let h = rows(id)
            var r = 0
            placing: while true {
                for c in 0..<2 where (0..<h).allSatisfy({ !used.contains((r + $0) * 2 + c) }) {
                    for j in 0..<h { used.insert((r + j) * 2 + c) }
                    frames[id] = CGRect(x: CGFloat(c) * (column + gap), y: CGFloat(r) * (unit + gap),
                                        width: column, height: CGFloat(h) * unit + CGFloat(h - 1) * gap)
                    rowsUsed = max(rowsUsed, r + h)
                    break placing
                }
                r += 1
            }
        }
        return (frames, rowsUsed > 0 ? CGFloat(rowsUsed) * (unit + gap) - gap : 0)
    }
}

/// 칸 하나의 움직임: 되튐 없는 스프링 (감쇠 1). SwiftUI .spring(response:, dampingFraction: 1)과 같은 곡선을 시각으로 계산해
/// 그리는 자리와 누를 수 있는 자리가 늘 같다 (날아가는 칸을 다시 잡을 수 있다). 도중에 목표가 바뀌면 그때의 자리와 속도에서 이어 간다.
struct TileMotion {
    var from: CGPoint
    var velocity: CGVector
    var to: CGPoint
    var start: TimeInterval
    var response: Double = 0.5

    private var omega: Double { 2 * .pi / response }
    /// 이때까지면 0.1pt 안에 든다 (그 뒤는 목표 자리로 맞춘다)
    var end: TimeInterval { start + response * 1.8 }

    func position(at t: TimeInterval) -> CGPoint {
        let s = t - start
        if s >= response * 1.8 { return to }
        if s <= 0 { return from }
        let w = omega, e = exp(-w * s)
        func axis(_ x0: Double, _ v0: Double) -> Double { (x0 + (v0 + w * x0) * s) * e }
        return CGPoint(x: to.x + axis(from.x - to.x, velocity.dx), y: to.y + axis(from.y - to.y, velocity.dy))
    }

    func velocity(at t: TimeInterval) -> CGVector {
        let s = t - start
        if s >= response * 1.8 { return .zero }
        if s <= 0 { return velocity }
        let w = omega, e = exp(-w * s)
        func axis(_ x0: Double, _ v0: Double) -> Double { (v0 - w * (v0 + w * x0) * s) * e }
        return CGVector(dx: axis(from.x - to.x, velocity.dx), dy: axis(from.y - to.y, velocity.dy))
    }
}

/// 비켜 주기 규칙 (제어 센터 실측에 맞춘 것). 포인터 움직임을 시각과 함께 모아, 머문 시간을 정확히 센다.
/// 시각은 누른 때부터 잰 초다: 2001년부터 잰 큰 수로 빼고 더하면 오차(0.1µs 남짓)로 같은 때를 서로 다르게 본다.
/// 상태(가려는 자리, 속도)는 움직임이 있을 때와 지난 움직임이 속도 창(0.15초)이나 내다보기 창(25ms)을 벗어날 때만 바뀐다:
/// 그 사이는 상태가 같으므로 구간마다 한 번씩 보고 머문 시간을 더한다.
struct SwapRule {
    struct Sample { let t: TimeInterval; let p: CGPoint; let step: CGFloat }
    private(set) var samples: [Sample] = []
    private(set) var dwell: Double = 0          // 지금 가려는 자리에 머문 시간
    private(set) var counting: Int?             // 머묾을 세고 있는 자리
    private(set) var clock: TimeInterval?       // 여기까지 셌다 (집은 뒤부터)

    var latest: TimeInterval { max(samples.last?.t ?? -.infinity, clock ?? -.infinity) }

    mutating func add(_ p: CGPoint, at t: TimeInterval) {
        let step = samples.last.map { hypot(p.x - $0.p.x, p.y - $0.p.y) } ?? 0
        samples.append(Sample(t: t, p: p, step: step))
    }

    mutating func start(at t: TimeInterval) { clock = t; dwell = 0; counting = nil }

    func position(at t: TimeInterval) -> CGPoint? { samples.last(where: { $0.t <= t })?.p ?? samples.first?.p }

    /// 최근 0.15초 동안 움직인 길이 / 0.15 (pt/s)
    func speed(at t: TimeInterval) -> Double {
        let w = TileArranger.Feel.speedWindow
        return samples.reduce(0) { $1.t > t - w && $1.t <= t ? $0 + Double($1.step) : $0 } / w
    }

    /// 최근 25ms 동안 옮긴 거리 / 25ms (pt/s)
    func velocity(at t: TimeInterval) -> CGVector {
        let w = TileArranger.Feel.velocityWindow
        guard let a = position(at: t), let b = position(at: t - w) else { return .zero }
        return CGVector(dx: (a.x - b.x) / w, dy: (a.y - b.y) / w)
    }

    /// t 뒤에 지난 움직임이 창을 벗어나는 가장 이른 때
    func nextBreak(after t: TimeInterval) -> TimeInterval? {
        var best: TimeInterval?
        for s in samples {
            for b in [s.t + TileArranger.Feel.velocityWindow, s.t + TileArranger.Feel.speedWindow] where b > t {
                best = min(best ?? b, b)
            }
        }
        return best
    }

    /// clock부터 t까지 센다. 가려는 자리가 지금 자리와 다르고 느린 동안 머문 시간을 더하고, 0.165초가 되면 그때 비킨다
    mutating func advance(to t: TimeInterval, current: inout Int, target: (CGPoint, CGVector) -> Int,
                          swap: (Int, TimeInterval) -> Void) {
        guard var a = clock else { return }
        let hold = TileArranger.Feel.calmHold
        while a < t {
            let b = min(t, nextBreak(after: a) ?? t)
            let mid = (a + b) / 2
            guard let p = position(at: mid) else { break }
            let want = target(p, velocity(at: mid))
            if want != current && speed(at: mid) < TileArranger.Feel.calmSpeed {
                if counting != want { counting = want; dwell = 0 }
                if dwell + (b - a) >= hold - 1e-9 {
                    let at = a + max(0, hold - dwell)
                    swap(want, at)
                    current = want
                    counting = nil
                    dwell = 0
                    a = at
                    continue
                }
                dwell += b - a
            } else {
                counting = nil
                dwell = 0
            }
            a = b
        }
        clock = max(clock ?? t, t)
        // 창에서 오래 벗어난 움직임은 버린다 (위치를 알도록 창 앞의 하나는 남긴다)
        let keep = t - TileArranger.Feel.speedWindow - 0.05
        if let i = samples.lastIndex(where: { $0.t < keep }), i > 0 { samples.removeFirst(i) }
    }

    /// 다음에 다시 셀 때: t 바로 뒤의 상태로 계속 머물면 다 세는 때, 아니면 상태가 바뀔 수 있는 때. 바뀔 일이 없으면 nil
    func nextCheck(from t: TimeInterval, current: Int, target: (CGPoint, CGVector) -> Int) -> TimeInterval? {
        let b = nextBreak(after: t)
        let mid = (t + (b ?? t + 1)) / 2
        guard let p = position(at: mid) else { return b }
        let want = target(p, velocity(at: mid))
        guard want != current, speed(at: mid) < TileArranger.Feel.calmSpeed else { return b }
        let done = t + TileArranger.Feel.calmHold - (counting == want ? dwell : 0)
        return min(b ?? done, done)
    }
}

/// 집은 칸의 자리만 담는다: 포인터가 움직일 때마다 바뀌어도 집은 칸만 다시 그린다
final class TilePointer: ObservableObject {
    @Published var origin: CGPoint = .zero
}

/// 칸 자리와 편집 상태. 패널(MenuPanelView)의 TileAreaView가 그리고, 메뉴 막대 앱(main.swift)이 키와 저장을 잇는다.
final class TileArranger: ObservableObject {
    /// 제어 센터에서 잰 값 (초, pt)
    enum Feel {
        static let pressDelay = 0.028
        static let pressFade = 0.033
        static let pressScale: CGFloat = 1.016
        static let liftDistance: CGFloat = 1
        static let liftDelay = 0.026
        static let copyDelay = 0.083
        static let speedWindow = 0.15       // 비켜 주기: 최근 0.15초 동안 움직인 길이로 속도를 잰다
        static let calmSpeed = 215.0        // 이보다 느리면 (pt/s) 머무는 것으로 센다
        static let velocityWindow = 0.025   // 내다볼 때 쓰는 속도: 최근 25ms 동안 옮긴 거리
        static let lookAhead = 0.09         // 끄는 칸 가운데를 그 속도로 0.09초 앞까지 내다본다
        static let calmHold = 0.165         // 그렇게 0.165초 머물면 비킨다
        static let dropPause = 0.05
        static let response = 0.5
        static let badgeResponse = 0.35
        static let keyboardRaise: CGFloat = 4
        static let copyFrost = 12.0         // 집은 칸 밑의 칸을 흐리는 반경 (pt)
    }

    struct Lift: Equatable {
        let id: String
        let home: CGRect          // 집을 때의 자리 (끄는 동안 칸은 여기서 보이지 않는다)
        let keyboard: Bool        // 키보드로 집은 칸은 제자리에서 4pt 떠 있고, 따로 따라오는 칸이 없다
    }

    struct Layout {
        var ids: [String] = []                 // 그리는 칸 (보이는 칸, 편집 중이면 숨긴 칸도)
        var frames: [String: CGRect] = [:]
        var stowed: Set<String> = []           // 숨긴 칸 (편집 중 아래 줄)
        var gridHeight: CGFloat = 0
        var trayTop: CGFloat?
        var height: CGFloat = 0
    }

    @Published private(set) var order: [String] = PanelTile.all       // 보이는 칸의 순서 (지금 없는 칸도 들어 있을 수 있다)
    @Published private(set) var hidden: [String] = []
    @Published private(set) var available: Set<String> = Set(PanelTile.all)
    @Published private(set) var editing = false
    @Published var commandHeld = false
    @Published private(set) var active: String?        // 누르고 있는 칸 (손을 뗄 때까지 끌기를 받는다)
    @Published private(set) var pressed: String?
    @Published private(set) var lifted: Lift?
    @Published private(set) var copyShown = false
    @Published private(set) var focused: String?
    @Published private(set) var animating = false
    /// 막 놓아 새 자리로 가는 칸: 다른 칸 위로 지나간다
    @Published private(set) var settling: String?
    let pointer = TilePointer()

    /// 칸이 놓이는 곳의 왼쪽 위 (패널 좌표 PanelHalo.space)와 패널 내용 높이: 끌기 좌표와 '패널 밖' 판단에 쓴다
    var areaOrigin: CGPoint = .zero
    var panelHeight: CGFloat = 0
    var reduceMotion = false
    /// 시험용: 기다리는 일을 바로 한다
    var runTimersInline = false

    private struct Drag {
        let id: String
        var press: CGPoint = .zero      // 누른 곳 (끌기 동작의 시작점, 패널 좌표)
        let startOrder: [String]
        let startPoint: CGPoint
        let grab: CGSize
        let size: CGSize
        var index: Int
        var origin: CGPoint
        var lifted = false
        var keyboard = false
        var released = false
        var cancelling = false      // 놓은 곳이 패널 밖이라 자리 잡을 때 처음 순서로 돌린다
    }
    private var drag: Drag?
    private var rule = SwapRule()
    /// 끌기 시각의 기준 (누른 때). 비켜 주기 규칙은 이때부터 잰 초로 센다
    private var epoch: TimeInterval = 0
    /// 시험에서 기다리는 일을 바로 할 때의 시각 (runTimersInline): 기다린 만큼 앞당긴다
    private var virtualNow: TimeInterval = 0
    /// Esc로 취소한 누름: 손을 뗄 때까지 그 누름의 움직임은 받지 않는다. 누르던 칸이 사라져 끝을 못 받아도 다음 누름은 받는다
    private var ignoredPress: CGPoint?
    private var motions: [String: TileMotion] = [:]
    private var holeMotion: TileMotion?
    private var work: [String: DispatchWorkItem] = [:]
    private var store: UserDefaults?

    // MARK: 자리

    var shown: [String] { order.filter(available.contains) }

    var layout: Layout {
        let ids = shown
        let grid = PanelTile.pack(ids)
        var l = Layout(ids: ids, frames: grid.frames, gridHeight: grid.height, height: grid.height)
        let tray = hidden.filter(available.contains)
        if editing && !tray.isEmpty {
            let top: CGFloat = grid.height > 0 ? grid.height + 29 : 0      // 구분선은 격자 아래 14pt, 그 아래 14pt에서 숨긴 칸
            let packed = PanelTile.pack(tray)
            for (id, f) in packed.frames { l.frames[id] = f.offsetBy(dx: 0, dy: top) }
            l.ids += tray
            l.stowed = Set(tray)
            l.trayTop = top
            l.height = top + packed.height
        }
        return l
    }

    /// 이 칸을 그릴 자리 (움직이는 중이면 그 시각의 자리)
    func frame(of id: String, in l: Layout, at now: TimeInterval) -> CGRect {
        guard let f = l.frames[id] else { return .zero }
        return CGRect(origin: drawnOrigin(id, l, now), size: f.size)
    }

    /// 구멍 자리: 집은 칸이 들어갈 자리
    func holeFrame(in l: Layout, at now: TimeInterval) -> CGRect? {
        guard let lf = lifted, let f = l.frames[lf.id] else { return nil }
        return CGRect(origin: holeMotion?.position(at: now) ?? f.origin, size: f.size)
    }

    /// 편집 중이거나 ⌘를 누르고 있거나 끄는 중이면 칸을 누르는 대신 옮긴다
    var interactive: Bool { editing || commandHeld || active != nil }
    var badgesHidden: Bool { lifted != nil }

    private func restingOrigin(_ id: String, _ l: Layout) -> CGPoint {
        if let lf = lifted, lf.id == id {
            if !lf.keyboard { return lf.home.origin }
            if let f = l.frames[id] { return CGPoint(x: f.minX, y: f.minY - Feel.keyboardRaise) }
        }
        return l.frames[id]?.origin ?? .zero
    }

    private func drawnOrigin(_ id: String, _ l: Layout, _ now: TimeInterval) -> CGPoint {
        if let lf = lifted, lf.id == id, !lf.keyboard { return lf.home.origin }
        return motions[id]?.position(at: now) ?? restingOrigin(id, l)
    }

    /// 순서를 바꾸는 일은 모두 여기로: 바꾸기 전 그려진 자리와 속도에서 새 자리로 스프링으로 간다.
    /// from: 그려진 자리 대신 여기서 멈춘 채 출발하는 칸 (놓은 칸은 따라오던 칸 자리에서)
    private func change(response: Double = Feel.response, from start: [String: CGPoint] = [:], _ mutate: () -> Void) {
        let before = layout
        let now = Date().timeIntervalSinceReferenceDate
        var current: [String: (CGPoint, CGVector)] = [:]
        for id in before.ids {
            current[id] = start[id].map { ($0, .zero) } ?? (drawnOrigin(id, before, now), motions[id]?.velocity(at: now) ?? .zero)
        }
        let hole = holeFrame(in: before, at: now).map { ($0.origin, holeMotion?.velocity(at: now) ?? .zero) }
        mutate()
        let after = layout
        var next: [String: TileMotion] = [:]
        for id in after.ids {
            if let lf = lifted, lf.id == id, !lf.keyboard { continue }
            let target = restingOrigin(id, after)
            guard !reduceMotion, let (p, v) = current[id], p != target || v != .zero else { continue }
            next[id] = TileMotion(from: p, velocity: v, to: target, start: now, response: response)
        }
        motions = next
        if let lf = lifted, let f = after.frames[lf.id], !reduceMotion, let (p, v) = hole, p != f.origin {
            holeMotion = TileMotion(from: p, velocity: v, to: f.origin, start: now, response: Feel.response)
        } else if lifted == nil || reduceMotion {
            holeMotion = nil
        }
        keepAnimating()
    }

    private func keepAnimating() {
        let now = Date().timeIntervalSinceReferenceDate
        motions = motions.filter { $0.value.end > now }
        if let h = holeMotion, h.end <= now { holeMotion = nil }
        let end = (motions.values.map(\.end) + [holeMotion?.end].compactMap { $0 }).max()
        guard let end else {
            if animating { animating = false }
            if settling != nil { settling = nil }
            cancel("anim")
            return
        }
        if !animating { animating = true }
        schedule("anim", after: end - now + 0.02, inline: false) { [weak self] in self?.keepAnimating() }
    }

    // MARK: 포인터

    /// 끌기가 시작되거나 움직일 때 (위치와 누른 곳은 패널 좌표)
    func pointerChanged(id: String, location: CGPoint, start: CGPoint, time: Date) {
        if let ig = ignoredPress { if ig == start { return } else { ignoredPress = nil } }
        if let d = drag, d.released { settle(cancelled: d.cancelling) }     // 놓은 칸이 자리 잡기 전에 다시 눌렀다
        let p = local(location)
        guard var d = drag else { begin(id, at: p, press: start, time); return }
        let t = max(runTimersInline ? virtualNow : time.timeIntervalSinceReferenceDate - epoch, rule.latest)   // 앞으로만 간다
        guard !d.keyboard else { return }
        runRule(until: t)                       // 이 움직임 전까지의 머묾을 마저 센다 (그사이 비켰을 수 있다)
        guard drag != nil else { return }
        d = drag!
        rule.add(p, at: t)
        d.origin = CGPoint(x: p.x - d.grab.width, y: p.y - d.grab.height)
        drag = d
        if !d.lifted {
            if work["lift"] == nil, hypot(p.x - d.startPoint.x, p.y - d.startPoint.y) >= Feel.liftDistance {
                schedule("lift", after: reduceMotion ? 0 : Feel.liftDelay) { [weak self] in self?.lift() }
            }
            return
        }
        pointer.origin = clampCopy(d.origin, d.size)
        planRule(at: t)
    }

    func pointerEnded(location: CGPoint, start: CGPoint, time: Date) {
        if let ig = ignoredPress { ignoredPress = nil; if ig == start { return } }
        guard var d = drag, !d.keyboard, !d.released else { return }
        if !d.lifted { endPress(); return }
        cancel("accept")
        let out = !panelRect.contains(local(location))
        d.released = true
        d.cancelling = out
        drag = d
        schedule("settle", after: reduceMotion ? 0 : Feel.dropPause) { [weak self] in self?.settle(cancelled: out) }
    }

    private func begin(_ id: String, at p: CGPoint, press: CGPoint, _ time: Date) {
        let l = layout
        guard let f = l.frames[id], !l.stowed.contains(id), let i = shown.firstIndex(of: id) else { return }
        let o = drawnOrigin(id, l, Date().timeIntervalSinceReferenceDate)      // 날아가는 칸이면 지금 그려진 자리를 잡는다
        drag = Drag(id: id, press: press, startOrder: shown, startPoint: p, grab: CGSize(width: p.x - o.x, height: p.y - o.y),
                    size: f.size, index: i, origin: o)
        // ⌘를 뗀 것을 못 받았으면 (패널이 키 창이 아닐 때) 여기서 바로잡는다: 이번 누름은 끌 수 있고, 다음 누름부터 평소대로
        if commandHeld && !editing && !NSEvent.modifierFlags.contains(.command) { commandHeld = false }
        epoch = time.timeIntervalSinceReferenceDate
        rule = SwapRule()
        rule.add(p, at: runTimersInline ? virtualNow : 0)
        active = id
        schedule("press", after: reduceMotion ? 0 : Feel.pressDelay) { [weak self] in
            guard let self, let d = self.drag, d.id == id, !d.lifted else { return }
            self.pressed = id
        }
    }

    private func endPress() {
        cancel("press"); cancel("lift")
        drag = nil
        if pressed != nil { pressed = nil }
        if active != nil { active = nil }
    }

    private func lift() {
        guard var d = drag, !d.lifted, !d.keyboard, let slot = layout.frames[d.id] else { return }
        cancel("press")
        d.lifted = true
        drag = d
        pressed = nil
        motions[d.id] = nil
        holeMotion = nil
        pointer.origin = clampCopy(d.origin, d.size)
        copyShown = false
        lifted = Lift(id: d.id, home: slot, keyboard: false)
        rule.start(at: max(now, rule.latest))      // 머묾은 집은 뒤부터 센다 (속도는 누른 뒤의 움직임까지 본다)
        schedule("copy", after: reduceMotion ? 0 : Feel.copyDelay) { [weak self] in
            guard let self, self.lifted?.keyboard == false else { return }
            self.copyShown = true
        }
    }

    /// 지금 시각: 누른 때부터 잰 초 (시험에서는 기다린 만큼 앞당긴 시각)
    private var now: TimeInterval { runTimersInline ? virtualNow : Date().timeIntervalSinceReferenceDate - epoch }

    /// 이 위치와 속도일 때 끄는 칸이 갈 자리: 가운데를 0.09초 앞까지 내다본다
    private func slot(at pos: CGPoint, velocity v: CGVector) -> Int {
        guard let d = drag else { return 0 }
        let o = CGPoint(x: pos.x - d.grab.width + v.dx * Feel.lookAhead, y: pos.y - d.grab.height + v.dy * Feel.lookAhead)
        return TileArranger.target(shown: shown, id: d.id, copy: CGRect(origin: o, size: d.size),
                                   current: d.index, home: d.startOrder.firstIndex(of: d.id) ?? d.index)
    }

    private var ruleRunning: Bool { drag.map { $0.lifted && !$0.keyboard && !$0.released } ?? false }

    /// t까지 머묾을 센다. 다 세면 그때 비킨다
    private func runRule(until t: TimeInterval) {
        guard ruleRunning, let d = drag else { return }
        var current = d.index
        rule.advance(to: t, current: &current, target: { [unowned self] in self.slot(at: $0, velocity: $1) },
                     swap: { [unowned self] i, _ in self.move(to: i) })
    }

    /// 다음에 셀 때를 잡는다: 지금처럼 이어지면 다 세는 때나, 지난 움직임이 창을 벗어나 상태가 바뀔 수 있는 때 중 이른 쪽
    private func planRule(at t: TimeInterval) {
        guard ruleRunning, let d = drag,
              let next = rule.nextCheck(from: t, current: d.index, target: { [unowned self] in self.slot(at: $0, velocity: $1) })
        else { cancel("accept"); return }
        schedule("accept", after: next - now) { [weak self] in
            guard let self else { return }
            let w = max(self.now, self.rule.latest)
            self.runRule(until: w)
            self.planRule(at: w)
        }
    }

    static func target(shown: [String], id: String, copy: CGRect, current: Int, home: Int) -> Int {
        let rest = shown.filter { $0 != id }
        let c = CGPoint(x: copy.midX, y: copy.midY)
        var best = home, overlap: CGFloat = -1
        for i in 0...rest.count {
            var l = rest
            l.insert(id, at: i)
            guard let f = PanelTile.pack(l).frames[id], c.x > f.minX, c.x < f.maxX, c.y > f.minY, c.y < f.maxY else { continue }
            if i == current { return i }
            let o = copy.intersection(f)
            let a = o.isNull ? 0 : o.width * o.height
            if a > overlap { overlap = a; best = i }
        }
        return best
    }

    private func move(to i: Int) {
        guard var d = drag, i != d.index else { return }
        var s = shown.filter { $0 != d.id }
        s.insert(d.id, at: min(max(0, i), s.count))
        d.index = i
        drag = d
        change { setShown(s) }
        if d.keyboard { announce(L("\(PanelTile.title(d.id)), \(i + 1)번째 자리", "\(PanelTile.title(d.id)), position \(i + 1)")) }
    }

    /// 놓기: 집은 칸과 구멍이 사라지고, 칸이 놓은 곳에서 새 자리로 간다. 취소면 처음 순서로.
    /// 제어 센터는 칸이 원래 자리에 다시 나타났다가 새 자리로 간다 (조사 녹화). 원래 자리에는 비켜 준 칸이 와 있어
    /// 놓는 순간 칸이 뒤로 튀어 그 칸 위를 지나가 보였다 (12월 15일 사용자 녹화): 여기서는 놓은 곳에서 바로 간다.
    /// 따라오는 칸이 아직 안 보였으면 (빠르게 던짐) 제자리에 그대로 나타난다
    private func settle(cancelled: Bool) {
        cancel("settle"); cancel("accept"); cancel("copy"); cancel("lift"); cancel("press")
        guard let d = drag else { return }
        let from = !d.keyboard && copyShown ? [d.id: pointer.origin] : [:]
        settling = d.id
        change(from: from) {
            if cancelled { setShown(d.startOrder) }
            lifted = nil
            copyShown = false
            drag = nil
            active = nil
            pressed = nil
        }
        save()
        if d.keyboard {
            let n = (shown.firstIndex(of: d.id) ?? 0) + 1
            announce(cancelled ? L("\(PanelTile.title(d.id)), 제자리로", "\(PanelTile.title(d.id)) returned")
                               : L("\(PanelTile.title(d.id)), \(n)번째 자리에 놓음", "\(PanelTile.title(d.id)) dropped at position \(n)"))
        }
    }

    private var panelRect: CGRect {
        let h = max(panelHeight, layout.height + areaOrigin.y)
        return CGRect(x: -areaOrigin.x, y: -areaOrigin.y, width: MenuPanelView.width, height: h)
    }

    private func local(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - areaOrigin.x, y: p.y - areaOrigin.y) }

    /// 집은 칸은 패널 밖으로 나가지 않는다 (창 밖은 그려지지도 않는다)
    private func clampCopy(_ o: CGPoint, _ size: CGSize) -> CGPoint {
        let r = panelRect
        return CGPoint(x: min(max(o.x, r.minX), r.maxX - size.width), y: min(max(o.y, r.minY), max(r.minY, r.maxY - size.height)))
    }

    private func setShown(_ s: [String]) {
        var rest = s.makeIterator()
        var o = order.map { available.contains($0) ? (rest.next() ?? $0) : $0 }
        while let x = rest.next() { if !o.contains(x) { o.append(x) } }
        order = o
    }

    // MARK: 편집

    func setEditing(_ on: Bool, animated: Bool = true) {
        guard on != editing else { return }
        if drag != nil { cancelDrag() }
        focused = nil
        withAnimation(animated ? .spring(response: Feel.badgeResponse, dampingFraction: 1) : nil) { editing = on }
        if !on { save() }
        announce(on ? L("편집 중", "Editing") : L("편집 끝", "Done editing"))
    }

    /// 빼기 단추와 더하기 단추: 숨긴 칸은 아래 줄로 내려가 흐려지고, 다시 누르면 맨 뒤로 돌아온다
    func toggleHidden(_ id: String) {
        guard editing, drag == nil else { return }
        let hiding = !hidden.contains(id)
        change {
            if hiding { order.removeAll { $0 == id }; hidden.append(id) }
            else { hidden.removeAll { $0 == id }; order.append(id) }
        }
        if focused == id { focused = nil }
        save()
        announce(hiding ? L("\(PanelTile.title(id)) 숨김", "\(PanelTile.title(id)) hidden")
                        : L("\(PanelTile.title(id)) 보임", "\(PanelTile.title(id)) shown"))
    }

    /// VoiceOver 동작 '앞으로 옮기기'(-1), '뒤로 옮기기'(+1)
    func step(_ id: String, by k: Int) {
        guard drag == nil else { return }
        var s = shown
        guard let i = s.firstIndex(of: id) else { return }
        let j = max(0, min(s.count - 1, i + k))
        guard j != i else { return }
        s.remove(at: i)
        s.insert(id, at: j)
        change { setShown(s) }
        save()
        announce(L("\(PanelTile.title(id)), \(j + 1)번째 자리", "\(PanelTile.title(id)), position \(j + 1)"))
    }

    /// 패널이 받은 키. 쓰면 true (다른 데로 보내지 않는다)
    func handleKey(_ e: NSEvent) -> Bool {
        if e.keyCode == 53 { return escape() }
        guard editing else { return false }
        switch e.keyCode {
        case 48:                                                 // Tab: 칸 고르기
            if drag?.keyboard == true { return true }
            let s = shown
            guard !s.isEmpty else { return true }
            let back = e.modifierFlags.contains(.shift)
            if let f = focused, let i = s.firstIndex(of: f) { focused = s[(i + (back ? s.count - 1 : 1)) % s.count] }
            else { focused = back ? s.last : s.first }
            return true
        case 49, 36, 76:                                         // Space, Return: 집기, 놓기
            if let d = drag, d.keyboard { settle(cancelled: false); return true }
            if let f = focused, drag == nil { liftByKeyboard(f); return true }
            return false
        case 123, 124, 125, 126:                                 // 화살표: 한 칸, 한 줄(두 칸)
            guard let d = drag, d.keyboard else { return false }
            let k = [123: -1, 124: 1, 125: 2, 126: -2][Int(e.keyCode)] ?? 0
            move(to: max(0, min(shown.count - 1, d.index + k)))
            return true
        default:
            return false
        }
    }

    private func liftByKeyboard(_ id: String) {
        let l = layout
        guard let f = l.frames[id], let i = shown.firstIndex(of: id) else { return }
        drag = Drag(id: id, startOrder: shown, startPoint: f.origin, grab: .zero, size: f.size, index: i,
                    origin: f.origin, lifted: true, keyboard: true)
        change(response: 0.15) { lifted = Lift(id: id, home: f, keyboard: true) }
        announce(L("\(PanelTile.title(id)) 집음, \(i + 1)번째 자리", "Picked up \(PanelTile.title(id)), position \(i + 1)"))
    }

    /// Esc: 끄는 중이면 취소, 편집 중이면 편집 끝. 썼으면 true
    func escape() -> Bool {
        if drag != nil { cancelDrag(); return true }
        if editing { setEditing(false); return true }
        return false
    }

    private func cancelDrag() {
        guard let d = drag else { return }
        if !d.keyboard && !d.released { ignoredPress = d.press }   // 아직 누르고 있다: 손을 뗄 때까지 끌기를 받지 않는다
        if !d.lifted { endPress(); return }
        settle(cancelled: true)
    }

    /// 패널이 닫힐 때: 끄던 것은 취소, 편집은 끝내고 저장, 움직임은 바로 끝자리로
    func panelClosed() {
        if drag != nil { cancelDrag() }
        ignoredPress = nil
        for (_, w) in work { w.cancel() }
        work = [:]
        motions = [:]
        holeMotion = nil
        if animating { animating = false }
        if settling != nil { settling = nil }
        if editing { editing = false; save() }
        if focused != nil { focused = nil }
        if commandHeld { commandHeld = false }
        if pressed != nil { pressed = nil }
        if active != nil { active = nil }
    }

    /// 지금 있는 칸 (Chrome이 없으면 북마크바 칸이 빠진다)
    func setAvailable(_ ids: Set<String>) {
        guard ids != available else { return }
        if drag != nil { cancelDrag() }
        available = ids
        motions = [:]
        holeMotion = nil
        keepAnimating()
    }

    // MARK: 저장

    func attach(_ store: UserDefaults) {
        self.store = store
        let n = PanelTile.normalize(order: store.stringArray(forKey: PanelTile.orderKey) ?? PanelTile.all,
                                    hidden: store.stringArray(forKey: PanelTile.hiddenKey) ?? [])
        order = n.order
        hidden = n.hidden
    }

    func save() {
        guard let store else { return }
        store.set(order, forKey: PanelTile.orderKey)
        store.set(hidden, forKey: PanelTile.hiddenKey)
    }

    /// 화면 확인(--render-menu)과 시험용: 순서, 숨긴 칸, 편집, 누름, 집은 칸을 바로 정한다
    func configure(order o: [String]? = nil, hidden h: [String]? = nil, editing e: Bool? = nil) {
        let hid = h ?? hidden
        let n = PanelTile.normalize(order: (o ?? order).filter { !hid.contains($0) }, hidden: hid)
        order = n.order
        hidden = n.hidden
        if let e { editing = e }
    }

    func showPressed(_ id: String) { pressed = id }

    func showLifted(_ id: String, offset: CGSize) {
        let l = layout
        guard let f = l.frames[id], let i = shown.firstIndex(of: id) else { return }
        let o = CGPoint(x: f.minX + offset.width, y: f.minY + offset.height)
        drag = Drag(id: id, startOrder: shown, startPoint: f.origin, grab: .zero, size: f.size, index: i,
                    origin: o, lifted: true)
        lifted = Lift(id: id, home: f, keyboard: false)
        pointer.origin = clampCopy(o, f.size)
        copyShown = true
    }

    // MARK: 도우미

    private func schedule(_ key: String, after s: Double, inline: Bool = true, _ f: @escaping () -> Void) {
        work[key]?.cancel()
        if runTimersInline && inline { work[key] = nil; virtualNow += max(0, s); f(); return }
        let w = DispatchWorkItem { [weak self] in
            self?.work[key] = nil
            f()
        }
        work[key] = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, s), execute: w)
    }

    private func cancel(_ key: String) {
        work[key]?.cancel()
        work[key] = nil
    }

    /// VoiceOver를 쓰는 동안만 알린다 (키보드, VoiceOver로 옮길 때와 편집에 들고 날 때)
    private func announce(_ text: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

// MARK: - 그리기

/// 패널의 칸들이 놓이는 곳. 자리는 TileArranger가 정하고, 움직이는 동안은 매 화면 그 시각의 자리에 그린다.
struct TileAreaView: View {
    @ObservedObject var tiles: TileArranger
    let tile: (String) -> AnyView
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let l = tiles.layout
        TimelineView(.animation(minimumInterval: nil, paused: !tiles.animating)) { ctx in
            let now = tiles.animating ? ctx.date.timeIntervalSinceReferenceDate : .greatestFiniteMagnitude
            ZStack(alignment: .topLeading) {
                if l.trayTop != nil && l.gridHeight > 0 {
                    Rectangle().fill(Color.primary.opacity(scheme == .dark ? 0.16 : 0.12))
                        .frame(width: MenuPanelView.width, height: 1)
                        .position(x: MenuPanelView.width / 2, y: l.gridHeight + 14.5)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }
                if let hole = tiles.holeFrame(in: l, at: now), let lf = tiles.lifted {
                    TileHole(id: lf.id).frame(width: hole.width, height: hole.height).position(x: hole.midX, y: hole.midY)
                }
                ForEach(l.ids, id: \.self) { id in cell(id, l, now) }
                if let lf = tiles.lifted, !lf.keyboard, tiles.copyShown {
                    TileCopy(pointer: tiles.pointer, id: lf.id, size: lf.home.size, content: tile(lf.id)).zIndex(3)
                }
            }
            .frame(width: MenuPanelView.width, height: l.height, alignment: .topLeading)
        }
        // 칸들이 스스로 알리는 자리(움직이는 동안 매 화면 바뀐다) 대신 멈출 자리를 알린다: 세부 화면이 커져 나오는 출발점
        .transformPreference(TileFramesKey.self) { $0 = [:] }
        .background(GeometryReader { g in
            let origin = g.frame(in: .named(PanelHalo.space)).origin
            Color.clear
                .preference(key: TileFramesKey.self,
                            value: l.frames.filter { !l.stowed.contains($0.key) }.mapValues { $0.offsetBy(dx: origin.x, dy: origin.y) })
                .onAppear { tiles.areaOrigin = origin }
                .onChange(of: origin) { tiles.areaOrigin = $0 }
        })
        .onAppear { tiles.reduceMotion = reduceMotion }
        .onChange(of: reduceMotion) { tiles.reduceMotion = $0 }
    }

    @ViewBuilder private func cell(_ id: String, _ l: TileArranger.Layout, _ now: TimeInterval) -> some View {
        let f = tiles.frame(of: id, in: l, at: now)
        let stowed = l.stowed.contains(id)
        let lf = tiles.lifted?.id == id ? tiles.lifted : nil
        let away = lf.map { !$0.keyboard } ?? false              // 포인터로 집어 따로 따라오는 중 (제자리는 비어 보인다)
        let shape = PanelTile.shape(id)
        let isPressed = tiles.pressed == id
        ZStack(alignment: .topLeading) {
            tile(id)
                .environment(\.lhTileLook, lf != nil && !away ? .lifted : isPressed ? .pressed : .normal)
                .scaleEffect(isPressed ? TileArranger.Feel.pressScale : 1)
                .animation(.linear(duration: TileArranger.Feel.pressFade), value: isPressed)
                .opacity(away ? 0 : stowed ? 0.5 : 1)
                .animation(.easeInOut(duration: 0.2), value: stowed)
                .allowsHitTesting(!tiles.interactive && !stowed)
                .transformEnvironment(\.lhHaloReport) { $0 = $0 && !away }
            if tiles.interactive && !stowed {
                Color.clear
                    .contentShape(shape)
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(PanelHalo.space))
                        .onChanged { tiles.pointerChanged(id: id, location: $0.location, start: $0.startLocation, time: $0.time) }
                        .onEnded { tiles.pointerEnded(location: $0.location, start: $0.startLocation, time: $0.time) })
                    .accessibilityHidden(true)
            }
            if tiles.focused == id {
                shape.stroke(LH.accent, lineWidth: 3).padding(-3).allowsHitTesting(false).accessibilityHidden(true)
            }
            if tiles.editing {
                TileBadge(stowed: stowed, title: PanelTile.title(id)) { tiles.toggleHidden(id) }
                    .offset(x: -2, y: -2)
                    .opacity(tiles.badgesHidden ? 0 : 1)
                    .allowsHitTesting(!tiles.badgesHidden)
                    .transition(.opacity)
            }
        }
        .frame(width: f.width, height: f.height, alignment: .topLeading)
        .position(x: f.midX, y: f.midY)
        .zIndex(lf != nil && !away ? 2 : tiles.settling == id ? 1 : 0)
        .transition(.opacity)
    }
}

/// 편집 중 칸 왼쪽 위의 빼기 단추 (숨긴 칸은 더하기). 제어 센터와 같은 20pt 회색 동그라미에 흰 막대
struct TileBadge: View {
    let stowed: Bool
    let title: String
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(scheme == .dark ? Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255)
                                              : Color(red: 58 / 255, green: 58 / 255, blue: 60 / 255))
                RoundedRectangle(cornerRadius: 1).fill(Color.white).frame(width: 10, height: 2)
                if stowed { RoundedRectangle(cornerRadius: 1).fill(Color.white).frame(width: 2, height: 10) }
            }
            .frame(width: 20, height: 20)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(stowed ? L("\(title) 보이기", "Show \(title)") : L("\(title) 숨기기", "Hide \(title)"))
    }
}

/// 집은 칸의 원래 자리 (제어 센터의 어두운 구멍): 유리 없이 칸 모양에 검정 29%.
/// 같은 바탕에서 잰 제어 센터 값 (조사 노트 5절, 어두운 테마, 배경화면 하나). 라이트 모드는 다음 비교 때 잰다.
/// 구멍 자리도 패널 뒤 흐림(PanelHalo)에 알린다: 칸이 떠나면 그 자리만 뒤 창의 글자가 또렷이 비쳤다 (12월 15일 사용자 녹화)
struct TileHole: View {
    let id: String
    @Environment(\.lhPanelGlass) private var panelGlass
    @Environment(\.lhHaloReport) private var haloOn
    var body: some View {
        PanelTile.shape(id)
            .fill(Color.black.opacity(0.29))
            .background { if panelGlass && haloOn { halo } }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var halo: some View {
        GeometryReader { g in
            Color.clear.preference(key: HaloShapesKey.self,
                                   value: [HaloShape(rect: g.frame(in: .named(PanelHalo.space)),
                                                     radius: PanelTile.rows(id) == 2 ? 30 : min(g.size.width, g.size.height) / 2)])
        }
    }
}

/// 포인터를 따라오는 집은 칸: 크기 그대로, 그림자 없이, 내용은 반쯤 흐리게, 밑의 칸은 흐려 비친다
struct TileCopy: View {
    @ObservedObject var pointer: TilePointer
    let id: String
    let size: CGSize
    let content: AnyView
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        content
            .environment(\.lhTileLook, .lifted)
            .environment(\.lhHaloReport, false)
            .background { if frosted { CopyFrost(radius: TileArranger.Feel.copyFrost).clipShape(PanelTile.shape(id)) } }
            .transformPreference(TileFramesKey.self) { $0 = [:] }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .position(x: pointer.origin.x + size.width / 2, y: pointer.origin.y + size.height / 2)
    }

    /// 투명 유리(어두운 테마 패널)일 때만: 투명 유리는 밑을 거의 흐리지 않아 밑의 칸 글자가 겹쳐 읽혔다.
    /// 서리 유리(밝은 테마, 투명도 줄이기)와 macOS 25까지의 재질은 스스로 밑을 가린다
    private var frosted: Bool { useSystemGlass && scheme == .dark && !reduceTransparency && !previewReduceTransparency }
}

/// 집은 칸 밑의 흐림: 같은 창 안에서 그 아래 칸과 구멍을 흐린다 (제어 센터는 집은 칸 밑의 칸 글자가 읽히지 않고
/// 흰 동그라미만 번져 보인다, 조사 녹화). NSVisualEffectView(같은 창 안 섞기)에서 흐림 층만 남기고 색 층은 끈다.
/// 시스템 구조가 달라 색 층을 못 끄면 아예 보이지 않게 둔다 (얼룩보다 지금 모습이 낫다).
struct CopyFrost: NSViewRepresentable {
    let radius: Double
    func makeNSView(context: Context) -> CopyFrostView { CopyFrostView(radius: radius) }
    func updateNSView(_ v: CopyFrostView, context: Context) {}
}

final class CopyFrostView: NSVisualEffectView {
    let radius: Double
    private(set) var usable = false

    init(radius: Double) {
        self.radius = radius
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .withinWindow
        state = .active
        alphaValue = 0
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() { super.layout(); strip() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); strip() }
    override func updateLayer() { super.updateLayer(); strip() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); strip() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); strip() }

    /// 색 층을 끄고 흐림만 남긴다. 이미 그 상태면 아무것도 바꾸지 않는다 (필터를 바꿔 끼우면 몇 화면 깜박인다: PanelHalo)
    func strip() {
        guard let root = layer else { usable = false; alphaValue = 0; return }
        var hidFill = false, blurred = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        func walk(_ l: CALayer) {
            switch l.name ?? "" {
            case "fill", "tone", "desktop tint", "Chameleon":
                if !l.isHidden { l.isHidden = true }
                if l.name == "fill" { hidFill = true }
            case "backdrop":
                if let current = l.filters {
                    var f = current, changed = false
                    if f.contains(where: { "\($0)" == "colorSaturate" }) { f.removeAll { "\($0)" == "colorSaturate" }; changed = true }
                    for (i, x) in f.enumerated() where "\(x)" == "gaussianBlur" {
                        blurred = true
                        if ((x as AnyObject).value(forKey: "inputRadius") as? NSNumber)?.doubleValue != radius {
                            let c = (x as AnyObject).copy() as AnyObject
                            c.setValue(radius, forKey: "inputRadius")
                            f[i] = c; changed = true
                        }
                    }
                    if changed { l.filters = f }
                }
            default: break
            }
            if String(describing: type(of: l)) == "CAChameleonLayer" && !l.isHidden { l.isHidden = true }
            l.sublayers?.forEach(walk)
        }
        walk(root)
        CATransaction.commit()
        usable = hidFill && blurred
        let a: CGFloat = usable ? 1 : 0
        if alphaValue != a { alphaValue = a }
    }
}

/// 패널 맨 아래 알약: '편집', '설정'. 편집 중에는 '완료' 하나 (제어 센터의 '제어 항목 편집'과 '완료' 자리)
struct TilePills: View {
    @ObservedObject var tiles: TileArranger
    let settings: AnyView

    var body: some View {
        HStack(spacing: 8) {
            if tiles.editing {
                Button { tiles.setEditing(false) } label: {
                    Text(L("완료", "Done")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 16).frame(height: 28)
                }
                .buttonStyle(GlassKeyStyle(shape: Capsule(), tint: LH.accent, strength: 0.9))
            } else {
                Button { tiles.setEditing(true) } label: {
                    Text(L("편집", "Edit")).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.primary.opacity(0.75))
                        .padding(.horizontal, 16).frame(height: 28)
                }
                .buttonStyle(GlassKeyStyle(shape: Capsule()))
                settings
            }
        }
        .frame(maxWidth: .infinity)
    }
}

extension View {
    /// VoiceOver 동작: 이 칸을 앞, 뒤로 한 자리 옮긴다 (끌지 않고도)
    func tileMoves(_ id: String, _ tiles: TileArranger) -> some View {
        accessibilityAction(named: Text(L("앞으로 옮기기", "Move Earlier"))) { tiles.step(id, by: -1) }
            .accessibilityAction(named: Text(L("뒤로 옮기기", "Move Later"))) { tiles.step(id, by: 1) }
    }
}
