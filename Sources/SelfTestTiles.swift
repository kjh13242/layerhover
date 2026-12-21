// 패널 칸 자리 바꾸기(TileArrange.swift) 자동 시험. runSelfTests() 가 합계를 내기 직전에 부른다.
// 사용자 설정은 읽지도 쓰지도 않는다: 저장 시험은 임시 설정 묶음에 쓰고 끝나면 지운다. 기다리는 일은 바로 한다 (runTimersInline).

import AppKit
import SwiftUI

func runTileSelfTests(_ check: (String, Bool) -> Void) {
    print("\n칸 자리 바꾸기")
    let all = PanelTile.all
    func rect(_ x: CGFloat, _ y: CGFloat, _ h: CGFloat = 64) -> CGRect { CGRect(x: x, y: y, width: 140, height: h) }
    func key(_ code: UInt16, _ chars: String, shift: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? [.shift] : [], timestamp: 0, windowNumber: 0,
                         context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
    }
    /// 시험용 정리 칸: 기다리지 않고, 움직임 없이 바로 끝자리로 (동작 줄이기)
    func arranger(editing: Bool = true) -> TileArranger {
        let a = TileArranger()
        a.runTimersInline = true
        a.reduceMotion = true
        a.panelHeight = 400
        if editing { a.setEditing(true, animated: false) }
        return a
    }
    /// 칸 가운데를 눌러 1pt 움직여 집고, to(끄는 칸 가운데가 갈 곳)로 옮긴다
    func lift(_ a: TileArranger, _ id: String, t: Date = Date()) -> CGPoint {
        let f = a.layout.frames[id]!
        let p = CGPoint(x: f.midX, y: f.midY)
        a.pointerChanged(id: id, location: p, start: p, time: t)
        a.pointerChanged(id: id, location: CGPoint(x: p.x, y: p.y + 1), start: p, time: t.addingTimeInterval(0.01))
        return p
    }

    // 기본 배치: 1.9.8의 작업 시간 자리에 부드러운 스크롤, 북마크바 옆 빈자리에 잠자기 막기 (2열 4줄이 꽉 찬다)
    let base = PanelTile.pack(all)
    check("기본 배치: 큰 칸 왼쪽 위, 오른쪽 둘, 아래 줄 둘, 그 아래 북마크바와 잠자기 막기",
          base.frames["today"] == rect(0, 0, 140) && base.frames["reveal"] == rect(152, 0) && base.frames["scroll"] == rect(152, 76)
          && base.frames["page"] == rect(0, 152) && base.frames["icon"] == rect(152, 152) && base.frames["chrome"] == rect(0, 228)
          && base.frames["awake"] == rect(152, 228) && base.height == 292)
    let moved = PanelTile.pack(["reveal", "scroll", "today", "page", "icon", "chrome", "awake"])
    check("큰 칸을 뒤로 보내면 앞에서부터 빈자리를 채운다",
          moved.frames["reveal"] == rect(0, 0) && moved.frames["scroll"] == rect(152, 0) && moved.frames["today"] == rect(0, 76, 140)
          && moved.frames["page"] == rect(152, 76) && moved.frames["icon"] == rect(152, 152) && moved.frames["chrome"] == rect(0, 228))
    let second = PanelTile.pack(["reveal", "today", "scroll"])
    check("큰 칸이 오른쪽에 가면 왼쪽 빈칸에 다음 칸이 들어간다",
          second.frames["today"] == rect(152, 0, 140) && second.frames["scroll"] == rect(0, 76) && second.height == 140)
    let noChrome = PanelTile.pack(all.filter { $0 != "chrome" })
    check("칸이 없으면 높이 0, Chrome이 없으면 잠자기 막기가 북마크바 자리로 온다",
          PanelTile.pack([]).height == 0 && noChrome.height == 292 && noChrome.frames["awake"] == rect(0, 228))
    check("1.9.8의 작업 시간 칸 자리는 부드러운 스크롤이 이어받고, 숨겨 둔 작업 시간 칸은 빠진다",
          PanelTile.normalize(order: ["reveal", "log", "today", "page", "icon", "chrome"], hidden: []).order
             == ["reveal", "scroll", "today", "page", "icon", "chrome", "awake"]
          && PanelTile.normalize(order: ["today", "reveal", "page", "icon", "chrome"], hidden: ["log"]).hidden.isEmpty
          && PanelTile.normalize(order: ["today", "reveal", "page", "icon", "chrome"], hidden: ["log"]).order.contains("scroll"))

    // 저장된 순서 맞추기
    check("모르는 칸과 겹친 칸은 빼고, 빠진 칸은 기본 순서의 제자리로 넣는다",
          PanelTile.normalize(order: ["x", "today", "today", "reveal", "scroll", "page", "icon"], hidden: []).order == all
          && PanelTile.normalize(order: ["reveal", "today", "scroll", "page", "icon"], hidden: []).order
             == ["reveal", "today", "scroll", "page", "icon", "chrome", "awake"])
    let nh = PanelTile.normalize(order: ["today", "reveal", "page", "icon"], hidden: ["scroll", "chrome", "today", "y"])
    check("숨긴 칸은 순서에 다시 넣지 않는다 (보이는 칸과 겹치면 보이는 쪽)",
          nh.order == ["today", "reveal", "page", "icon", "awake"] && nh.hidden == ["scroll", "chrome"])

    // 제어 센터에서 잰 값
    check("제어 센터에서 잰 값: 누름 28ms, 집기 1pt와 26ms, 따라오는 칸 83ms, 놓기 50ms, 스프링 0.5초",
          TileArranger.Feel.pressDelay == 0.028 && TileArranger.Feel.liftDistance == 1 && TileArranger.Feel.liftDelay == 0.026
          && TileArranger.Feel.copyDelay == 0.083 && TileArranger.Feel.dropPause == 0.05 && TileArranger.Feel.response == 0.5)
    check("비켜 주기: 최근 0.15초 길이로 잰 속도 215pt/s 아래, 25ms 속도로 0.09초 내다봄, 0.165초 머묾",
          TileArranger.Feel.speedWindow == 0.15 && TileArranger.Feel.calmSpeed == 215 && TileArranger.Feel.velocityWindow == 0.025
          && TileArranger.Feel.lookAhead == 0.09 && TileArranger.Feel.calmHold == 0.165)
    do {
        // 조사 노트의 시험과 같은 꼴: 위아래 두 자리, 경계 y 210. 가운데를 내다본 자리로 고른다
        func target(_ p: CGPoint, _ v: CGVector) -> Int { p.y + v.dy * CGFloat(TileArranger.Feel.lookAhead) >= 210 ? 1 : 0 }
        /// 누른 뒤 움직임을 차례로 넣고, 집은 때(lift)부터 end까지 센다. 비킨 때들을 돌려준다
        func run(_ moves: [(TimeInterval, CGFloat)], lift: TimeInterval, until end: TimeInterval) -> [TimeInterval] {
            var r = SwapRule(), current = 0, swaps: [TimeInterval] = []
            for m in moves {
                if r.clock == nil && m.0 > lift { r.start(at: lift) }
                if r.clock != nil { r.advance(to: m.0, current: &current, target: target) { _, at in swaps.append(at) } }
                r.add(CGPoint(x: 0, y: m.1), at: m.0)
            }
            if r.clock == nil { r.start(at: lift) }
            r.advance(to: end, current: &current, target: target) { _, at in swaps.append(at) }
            return swaps
        }
        let jump = run([(0, 180), (0.01, 181), (0.1, 241)], lift: 0.036, until: 1)
        check("60pt를 한 번에 넘고 멈추면 0.315초 뒤에 비킨다 (빠르게 움직인 만큼 오래 기다린다)",
              jump.count == 1 && abs(jump[0] - 0.415) < 1e-6)
        let step = run([(0, 205), (0.01, 206), (0.5, 209), (0.8, 210)], lift: 0.036, until: 2)
        check("1pt씩 천천히 넘으면 0.165초 뒤에 비킨다", step.count == 1 && abs(step[0] - 0.965) < 1e-6)
        let glide = run([(0, 200)] + (1...40).map { (Double($0) * 0.01, 200 + CGFloat($0) * 0.8) }, lift: 0.005, until: 1)
        check("80pt/s로 계속 끌면 경계를 넘기 전부터 기다려, 넘은 뒤 0.165초보다 먼저 비킨다",
              glide.count == 1 && glide[0] < 0.125 + 0.165 && glide[0] > 0.125)
        let back = run([(0, 205), (0.01, 206), (0.5, 211), (0.55, 205)], lift: 0.036, until: 2)
        check("머무는 중에 돌아오면 비키지 않는다", back.isEmpty)
    }

    // 끌 자리 고르기
    let center = { (x: CGFloat, y: CGFloat) in CGRect(x: x - 70, y: y - 32, width: 140, height: 64) }
    check("끄는 칸의 가운데가 든 자리로 간다",
          TileArranger.target(shown: all, id: "icon", copy: center(222, 32), current: 4, home: 4) == 1
          && TileArranger.target(shown: all, id: "today", copy: CGRect(x: 152, y: 152, width: 140, height: 140), current: 0, home: 0) == 5)
    check("칸 사이 틈이나 패널 밖이면 처음 자리",
          TileArranger.target(shown: all, id: "icon", copy: center(146, 32), current: 1, home: 4) == 4
          && TileArranger.target(shown: all, id: "icon", copy: center(-100, -100), current: 1, home: 4) == 4)
    check("지금 자리에 가운데가 들어 있으면 그대로 둔다",
          TileArranger.target(shown: all, id: "scroll", copy: rect(152, 76), current: 2, home: 0) == 2)

    // 끌어 옮기기
    do {
        let a = arranger()
        let f = a.layout.frames["icon"]!
        let p = CGPoint(x: f.midX, y: f.midY)
        a.pointerChanged(id: "icon", location: p, start: p, time: Date())
        let pressedFirst = a.pressed == "icon" && a.lifted == nil && a.active == "icon"
        a.pointerChanged(id: "icon", location: CGPoint(x: p.x + 0.5, y: p.y), start: p, time: Date())
        let notYet = a.lifted == nil
        a.pointerChanged(id: "icon", location: CGPoint(x: p.x + 1, y: p.y), start: p, time: Date())
        check("누르면 밝아지고, 0.5pt로는 안 집고 1pt면 집는다",
              pressedFirst && notYet && a.lifted?.id == "icon" && a.pressed == nil && a.copyShown && a.badgesHidden)
        a.pointerChanged(id: "icon", location: CGPoint(x: 222, y: 32), start: p, time: Date())
        let during = a.shown
        a.pointerEnded(location: CGPoint(x: 222, y: 32), start: p, time: Date())
        check("다른 칸 자리에 멈추면 비켜 주고, 놓으면 그 자리에 남는다",
              during == ["today", "icon", "reveal", "scroll", "page", "chrome", "awake"] && a.shown == during
              && a.lifted == nil && a.active == nil && !a.badgesHidden && a.editing)
    }
    do {
        // 움직임을 켠 채: 놓으면 따라오던 칸 자리에서 새 자리로 간다 (원래 자리로 튀지 않는다)
        let a = arranger()
        a.reduceMotion = false
        let p = lift(a, "icon")
        let home = a.layout.frames["icon"]!.origin
        a.pointerChanged(id: "icon", location: CGPoint(x: 222, y: 40), start: p, time: Date())
        let copyAt = a.pointer.origin
        a.pointerEnded(location: CGPoint(x: 222, y: 40), start: p, time: Date())
        let drawn = a.frame(of: "icon", in: a.layout, at: Date().timeIntervalSinceReferenceDate).origin
        let slot = a.layout.frames["icon"]!.origin
        check("놓으면 따라오던 칸 자리에서 새 자리로 간다 (원래 자리로 튀지 않는다)",
              a.shown[1] == "icon" && hypot(drawn.x - copyAt.x, drawn.y - copyAt.y) < 1
              && hypot(slot.x - copyAt.x, slot.y - copyAt.y) > 4 && hypot(home.x - drawn.x, home.y - drawn.y) > 100
              && a.settling == "icon" && a.lifted == nil)
    }
    do {
        let a = arranger()
        let p = lift(a, "scroll")
        a.pointerChanged(id: "scroll", location: CGPoint(x: 70, y: 184), start: p, time: Date())
        let movedThere = a.shown != all
        a.pointerEnded(location: CGPoint(x: -40, y: -60), start: p, time: Date())
        check("패널 밖에 놓으면 제자리로 돌아간다", movedThere && a.shown == all && a.lifted == nil)
    }
    do {
        let a = arranger()
        let p = lift(a, "scroll")
        a.pointerChanged(id: "scroll", location: CGPoint(x: 70, y: 184), start: p, time: Date())
        let movedThere = a.shown != all
        let used = a.escape()
        let back = a.shown == all && a.lifted == nil && a.editing
        a.pointerChanged(id: "scroll", location: CGPoint(x: 70, y: 260), start: p, time: Date())   // 같은 누름은 받지 않는다
        let ignored = a.active == nil && a.lifted == nil
        a.pointerEnded(location: CGPoint(x: 70, y: 260), start: p, time: Date())
        _ = lift(a, "page")                                                               // 다음 누름은 받는다
        check("끄는 중 Esc는 취소: 제자리로, 편집은 그대로, 그 누름은 손을 뗄 때까지 받지 않는다",
              movedThere && used && back && ignored && a.lifted?.id == "page")
        let r = arranger()
        let s = lift(r, "scroll")
        _ = r.escape()
        let t = lift(r, "icon")                // 누르던 칸이 사라져 끝을 못 받았어도 다음 누름은 받는다
        check("Esc 뒤 끝을 못 받아도 다음 누름은 받는다", s != t && r.lifted?.id == "icon")
    }
    do {
        let a = arranger()
        check("편집 중 Esc는 편집을 끝내고, 편집이 아니면 쓰지 않는다 (패널이 닫힌다)",
              a.escape() && !a.editing && !a.escape())
    }
    do {
        let a = arranger(editing: false)
        let plain = !a.interactive
        a.commandHeld = true
        let p = lift(a, "reveal")
        a.commandHeld = false                   // 끄는 중에 ⌘를 놓아도 끌기는 이어진다
        let still = a.interactive
        a.pointerChanged(id: "reveal", location: CGPoint(x: 70, y: 32), start: p, time: Date())
        a.pointerEnded(location: CGPoint(x: 70, y: 32), start: p, time: Date())
        check("⌘를 누른 채 끌면 편집 없이 옮기고, 끄는 동안은 ⌘를 놓아도 이어진다",
              plain && still && a.shown.first == "reveal" && !a.editing && !a.interactive)
    }
    do {
        let a = arranger()
        let p = lift(a, "icon")
        a.pointerEnded(location: CGPoint(x: p.x, y: p.y + 1), start: p, time: Date())
        check("집었다가 제자리에 놓으면 순서는 그대로", a.shown == all && a.lifted == nil)
    }

    // 숨기기
    do {
        let a = arranger()
        a.toggleHidden("scroll")
        let l = a.layout
        check("빼기 단추를 누르면 숨긴 칸 줄로 내려가고, 나머지는 앞에서부터 채운다",
              a.hidden == ["scroll"] && !a.shown.contains("scroll") && l.stowed == ["scroll"] && l.gridHeight == 292
              && l.trayTop == 321 && l.frames["scroll"] == rect(0, 321) && l.frames["chrome"] == rect(152, 152) && l.height == 385)
        a.setEditing(false, animated: false)
        let closed = a.layout
        check("편집이 끝나면 숨긴 칸은 보이지 않는다", !closed.ids.contains("scroll") && closed.trayTop == nil && closed.height == 292)
        a.setEditing(true, animated: false)
        a.toggleHidden("scroll")
        check("더하기 단추를 누르면 맨 뒤로 돌아온다", a.hidden.isEmpty && a.shown.last == "scroll")
        let b = arranger(editing: false)
        b.toggleHidden("scroll")
        check("편집 중이 아니면 숨기지 않는다", b.hidden.isEmpty)
    }

    // 키보드와 VoiceOver
    do {
        let a = arranger()
        let tab = a.handleKey(key(48, "\t"))
        let first = a.focused
        _ = a.handleKey(key(48, "\t"))
        let second = a.focused
        _ = a.handleKey(key(48, "\t", shift: true))
        let backAgain = a.focused
        _ = a.handleKey(key(48, "\t"))
        _ = a.handleKey(key(49, " "))
        let picked = a.lifted == TileArranger.Lift(id: "reveal", home: rect(152, 0), keyboard: true)
        _ = a.handleKey(key(124, ""))
        let stepped = a.shown == ["today", "scroll", "reveal", "page", "icon", "chrome", "awake"]
        _ = a.handleKey(key(125, ""))
        let row = a.shown == ["today", "scroll", "page", "icon", "reveal", "chrome", "awake"]
        _ = a.handleKey(key(36, "\r"))
        check("Tab으로 고르고 Space로 집고 화살표로 옮기고 Return으로 놓는다",
              tab && first == "today" && second == "reveal" && backAgain == "today" && picked && stepped && row
              && a.lifted == nil && a.shown == ["today", "scroll", "page", "icon", "reveal", "chrome", "awake"])
        _ = a.handleKey(key(49, " "))
        _ = a.handleKey(key(123, ""))
        _ = a.handleKey(key(53, "\u{1b}"))
        check("키보드로 집은 칸도 Esc면 제자리로", a.lifted == nil && a.shown == ["today", "scroll", "page", "icon", "reveal", "chrome", "awake"])
        let off = arranger(editing: false)
        check("편집 중이 아니면 Tab, Space, 화살표를 쓰지 않는다",
              !off.handleKey(key(48, "\t")) && !off.handleKey(key(49, " ")) && !off.handleKey(key(124, "")))
    }
    do {
        let a = arranger(editing: false)
        a.step("reveal", by: -1)
        let once = a.shown
        a.step("reveal", by: -1)
        check("VoiceOver '앞으로 옮기기'는 한 자리 앞으로, 맨 앞이면 그대로",
              once == ["reveal", "today", "scroll", "page", "icon", "chrome", "awake"] && a.shown == once)
        a.step("awake", by: 1)
        check("'뒤로 옮기기'도 맨 뒤면 그대로", a.shown == once)
    }

    // 지금 없는 칸 (Chrome이 없을 때)
    do {
        let a = arranger(editing: false)
        a.configure(order: ["today", "chrome", "reveal", "scroll", "page", "icon", "awake"])
        a.setAvailable(Set(all.filter { $0 != "chrome" }))
        let shownNow = a.shown
        a.step("reveal", by: -1)
        check("없는 칸은 건너뛰고 옮기며, 그 칸의 자리는 지켜 둔다",
              shownNow == ["today", "reveal", "scroll", "page", "icon", "awake"] && a.order == ["reveal", "chrome", "today", "scroll", "page", "icon", "awake"]
              && a.layout.frames["chrome"] == nil)
        let b = arranger()
        _ = lift(b, "scroll")
        b.setAvailable(Set(all.filter { $0 != "chrome" }))
        check("끄는 중에 칸이 없어지면 끌기를 취소한다", b.lifted == nil && b.active == nil)
    }

    // 패널이 닫히면
    do {
        let suite = "com.layerhover.selftest.tiles.\(UUID().uuidString)"
        guard let store = UserDefaults(suiteName: suite) else { check("임시 설정 묶음을 만든다", false); return }
        defer { store.removePersistentDomain(forName: suite) }
        let a = arranger(editing: false)
        a.attach(store)
        let fresh = a.order == all && a.hidden.isEmpty
        a.setEditing(true, animated: false)
        a.toggleHidden("chrome")
        a.step("icon", by: -1)
        _ = lift(a, "today")
        a.panelClosed()
        check("패널이 닫히면 끄던 것은 취소하고 편집을 끝낸다", !a.editing && a.lifted == nil && a.active == nil && !a.animating)
        let b = TileArranger()
        b.attach(store)
        check("순서와 숨긴 칸을 저장하고 다시 읽는다",
              fresh && b.order == ["today", "reveal", "scroll", "icon", "page", "awake"] && b.hidden == ["chrome"]
              && store.stringArray(forKey: PanelTile.orderKey) == b.order)
    }

    // 움직임 (되튐 없는 스프링)
    let m = TileMotion(from: .zero, velocity: .zero, to: CGPoint(x: 100, y: 0), start: 0, response: 0.5)
    let xs = stride(from: 0.0, through: 1.0, by: 0.01).map { m.position(at: $0).x }
    check("스프링은 되튀지 않고 끝자리에 닿는다 (0.25초에 82%)",
          m.position(at: 0) == .zero && m.position(at: 0.9) == CGPoint(x: 100, y: 0) && xs.allSatisfy { $0 <= 100 + 1e-9 }
          && zip(xs, xs.dropFirst()).allSatisfy { $0 <= $1 + 1e-9 } && abs(m.position(at: 0.25).x - 82.1) < 0.2)
    let h = 0.0005, t1 = 0.12
    let numeric = (m.position(at: t1 + h).x - m.position(at: t1 - h).x) / (2 * h)
    let next = TileMotion(from: m.position(at: t1), velocity: m.velocity(at: t1), to: CGPoint(x: 0, y: 50), start: t1)
    check("도중에 목표가 바뀌면 그 자리와 속도에서 이어 간다",
          abs(numeric - m.velocity(at: t1).dx) < 0.5 && next.position(at: t1) == m.position(at: t1)
          && abs(next.velocity(at: t1).dx - m.velocity(at: t1).dx) < 1e-9)
    do {
        let a = arranger(editing: false)
        a.reduceMotion = false
        let before = a.layout.frames["reveal"]!
        a.step("reveal", by: -1)
        let l = a.layout, now = Date().timeIntervalSinceReferenceDate
        let mid = a.frame(of: "reveal", in: l, at: now)
        check("옮기면 칸이 스프링으로 가고, 끝나면 새 자리에 선다",
              a.animating && abs(mid.minX - before.minX) < 0.5 && mid.minY == before.minY
              && a.frame(of: "reveal", in: l, at: now + 2) == l.frames["reveal"])
        let b = arranger(editing: false)
        b.step("reveal", by: -1)
        check("동작 줄이기를 켜면 바로 새 자리에", !b.animating && b.frame(of: "reveal", in: b.layout, at: Date().timeIntervalSinceReferenceDate) == b.layout.frames["reveal"])
    }
    // 구멍도 패널 뒤 흐림에 자리를 알린다: 칸이 떠난 자리로 뒤 창 글자가 또렷이 비치지 않게. 창에 띄우지 않고 배치만 한다
    do {
        final class Seen { var shapes: [HaloShape] = [] }
        func reported(_ id: String, glass: Bool) -> [HaloShape] {
            let seen = Seen()
            let size = PanelTile.pack([id]).frames[id]!.size
            let view = TileHole(id: id).frame(width: size.width, height: size.height).padding(10)
                .coordinateSpace(name: PanelHalo.space)
                .environment(\.lhPanelGlass, glass)
                .onPreferenceChange(HaloShapesKey.self) { seen.shapes = $0 }
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(x: 0, y: 0, width: size.width + 20, height: size.height + 20)
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
            return seen.shapes
        }
        let pill = reported("scroll", glass: true), big = reported("today", glass: true)
        check("집은 칸의 구멍도 패널 뒤 흐림에 자리를 알린다 (패널 유리일 때만)",
              pill == [HaloShape(rect: CGRect(x: 10, y: 10, width: 140, height: 64), radius: 32)]
              && big == [HaloShape(rect: CGRect(x: 10, y: 10, width: 140, height: 140), radius: 30)]
              && reported("scroll", glass: false).isEmpty)
    }
}
