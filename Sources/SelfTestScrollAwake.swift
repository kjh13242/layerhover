// 부드러운 스크롤(SmoothScroll.swift), 잠자기 막기(KeepAwake.swift) 자동 시험. runSelfTests() 가 합계를 내기 직전에 부른다.
// 탭을 깔거나 이벤트를 보내거나 잠자기를 막지 않는다: 계산 부분만 본다. 사용자 설정은 읽지도 쓰지도 않는다.

import AppKit

func runScrollAwakeSelfTests(_ check: (String, Bool) -> Void) {
    print("\n부드러운 스크롤")
    typealias R = SmoothScrollRules

    // 이벤트 종류 (Vorssaint와 같은 판단)
    check("연속이 아니면 휠 한 칸", R.kind(continuous: false, phase: 0, momentum: 0, scrollCount: 0, sinceGesture: 99) == .notch)
    check("단계가 있으면 트랙패드 손짓 (그대로 둔다)",
          R.kind(continuous: true, phase: 1, momentum: 0, scrollCount: 0, sinceGesture: 99) == .gesture
          && R.kind(continuous: true, phase: 0, momentum: 2, scrollCount: 0, sinceGesture: 99) == .gesture)
    check("단계 없는 연속은 고해상도 휠, 단 손짓 1초 안에 scrollCount가 붙으면 트랙패드 끝자락",
          R.kind(continuous: true, phase: 0, momentum: 0, scrollCount: 0, sinceGesture: 0.2) == .fineWheel
          && R.kind(continuous: true, phase: 0, momentum: 0, scrollCount: 3, sinceGesture: 0.5) == .gesture
          && R.kind(continuous: true, phase: 0, momentum: 0, scrollCount: 3, sinceGesture: 1.5) == .fineWheel)

    // 거리: 한 칸 40pt (macOS 기본과 같다), 가속이 든 고정소수 값을 쓴다
    check("휠 한 칸은 40pt, 빨리 굴려 가속된 칸은 그만큼 더 간다",
          R.pixels(kind: .notch, line: -1, fixed: -1, point: -10) == -40
          && R.pixels(kind: .notch, line: 1, fixed: 2.5, point: 25) == 100
          && R.pixels(kind: .notch, line: 1, fixed: 0, point: 0) == 40)
    check("고해상도 휠은 픽셀 값 그대로 (없으면 고정소수 × 10)",
          R.pixels(kind: .fineWheel, line: 0, fixed: 0.3, point: 3) == 3 && R.pixels(kind: .fineWheel, line: 0, fixed: 0.3, point: 0) == 3
          && R.pixels(kind: .gesture, line: 1, fixed: 1, point: 10) == 0)
    check("마우스 앱(Logi Options+)이 다시 보낸 휠 칸은 그 거리 그대로 부드럽게 하고, 이미 잘게 나눈 것은 그대로 둔다",
          R.repostedNotch(line: 1, fixed: 1) && R.repostedNotch(line: -10, fixed: -10) && R.repostedNotch(line: -5, fixed: -6)
          && !R.repostedNotch(line: 0, fixed: 0.4) && !R.repostedNotch(line: -1, fixed: -0.7)
          && !R.repostedNotch(line: 1, fixed: 1.3) && !R.repostedNotch(line: 0, fixed: 0))
    check("⇧를 누른 채 세로로만 오면 가로로 옮기고, 이미 가로면 그대로",
          R.axes(vertical: 40, horizontal: 0, shift: true) == (0, 40) && R.axes(vertical: 0, horizontal: 40, shift: true) == (0, 40)
          && R.axes(vertical: 40, horizontal: 0, shift: false) == (40, 0))
    check("우리가 보낸 이벤트와 다른 부드러운 스크롤 앱의 이벤트는 다시 만지지 않는다",
          !R.foreignMarks.contains(R.mark) && R.foreignMarks.contains(0x564F_5253) && R.foreignMarks.contains(0x4D4F_5353_4D4F_4F54))
    check("Dock(런치패드, 미션 컨트롤), 로그인 창, 원격 데스크톱은 건드리지 않는다",
          ["com.apple.dock", "com.apple.loginwindow", "com.microsoft.rdc.macos", "com.apple.ScreenSharing"].allSatisfy(R.excludedIDs.contains)
          && !R.excludedIDs.contains("com.figma.Desktop") && !R.excludedIDs.contains("com.google.Chrome"))

    // 미끄러짐: 한 칸 40pt가 화면 주기와 상관없이 같은 시간에 같은 거리를 간다
    func total(_ f: [(t: Double, pt: Int64)]) -> Int64 { f.reduce(0) { $0 + $1.pt } }
    func reach(_ f: [(t: Double, pt: Int64)], _ part: Double, of whole: Double) -> Double {
        var sum = 0.0
        for x in f { sum += Double(x.pt); if abs(sum) >= abs(whole) * part { return x.t } }
        return .infinity
    }
    let one60 = SmoothScroll.simulate(notches: [(0, -40)], fps: 60, until: 1)
    let one120 = SmoothScroll.simulate(notches: [(0, -40)], fps: 120, until: 1)
    check("한 칸은 정확히 40pt를 보내고 (60Hz, 120Hz 모두) 첫 프레임은 바로 나간다",
          total(one60) == -40 && total(one120) == -40 && one60.first?.t == 0 && one120.first?.t == 0)
    let end60 = one60.last?.t ?? 9, end120 = one120.last?.t ?? 9
    check("한 칸은 0.35초 안에 끝나고, 95%는 0.3초 안에 간다 (Vorssaint 보통과 같다)",
          end60 <= 0.35 && end120 <= 0.35 && reach(one60, 0.95, of: 40) <= 0.3 && reach(one120, 0.95, of: 40) <= 0.3)
    check("60Hz와 120Hz에서 걸리는 시간이 거의 같다 (시간으로 나눠 계산한다)",
          abs(reach(one60, 0.5, of: 40) - reach(one120, 0.5, of: 40)) <= 1.0 / 60 + 1e-9 && abs(end60 - end120) <= 1.0 / 30 + 1e-9)
    let shrinking = zip(one120.dropFirst(), one120).allSatisfy { abs($0.pt) <= abs($1.pt) + 1 }
    check("프레임마다 보내는 양이 점점 줄어든다 (튀지 않는다)", shrinking && one120.allSatisfy { $0.pt < 0 })
    let five = SmoothScroll.simulate(notches: (0..<5).map { (Double($0) * 0.04, -40.0) }, fps: 120, until: 2)
    check("빠르게 다섯 칸 굴리면 이어서 더해 200pt를 다 간다", total(five) == -200)
    let back = SmoothScroll.simulate(notches: [(0, -40), (0.06, 40)], fps: 120, until: 1)
    check("반대로 굴리면 남은 것을 버리고 바로 반대로 간다",
          back.filter { $0.t >= 0.06 }.allSatisfy { $0.pt > 0 } && total(back.filter { $0.t >= 0.06 }) == 40)
    let light = SmoothScroll.simulate(notches: [(0, 40)], fps: 120, until: 1, feel: GlideAxis.feels[0])
    let strong = SmoothScroll.simulate(notches: [(0, 40)], fps: 120, until: 1, feel: GlideAxis.feels[2])
    check("부드러운 정도: 약하게는 짧게 같은 거리를, 강하게는 길게 미끄러지며 관성으로 30% 더 간다",
          total(light) == 40 && total(strong) == 52 && (light.last?.t ?? 9) < end120 && (strong.last?.t ?? 0) > end120)
    // Logi 마우스의 한 칸(10pt)에서도 단계마다 끝나는 시간이 뚜렷이 다르다 (예전엔 0.11, 0.14, 0.16초로 거의 같았다)
    let ends = GlideAxis.feels.map { SmoothScroll.simulate(notches: [(0, 10)], fps: 120, until: 2, feel: $0).last?.t ?? 0 }
    check("작은 칸(Logi 10pt)에서도 약하게, 보통, 강하게가 뚜렷이 다르다 (끝나는 시간이 1.5배 넘게 차이)",
          ends[1] > ends[0] * 1.5 && ends[2] > ends[1] * 1.5)
    var a = GlideAxis()
    a.add(px: -40, lines: -1, fixed: -1)
    var lines: Int64 = 0, fixed = 0.0, frames = 0
    while !a.idle && frames < 500 { let s = a.step(1.0 / 120); lines += s.line; fixed += s.fixed; frames += 1 }
    check("줄 값과 고정소수 값도 나눠 보내 합이 원래 한 칸과 같다 (옛 앱도 한 칸 간다)", lines == -1 && abs(fixed + 1) < 1e-9 && a.idle)
    var b = GlideAxis()
    check("멈춘 뒤 한참 지나 온 첫 프레임도 0.05초만큼만 간다",
          { b.add(px: 400, lines: 10, fixed: 10); return b.step(5).pt }() == Int64((400 * (1 - exp(-0.05 / GlideFeel.normal.tau))).rounded(.towardZero)))

    print("\n잠자기 막기")
    typealias K = KeepAwakeRules
    check("고를 수 있는 시간은 30분, 1시간, 2시간, 끌 때까지이고 기본은 1시간",
          K.choices == [30, 60, 120, 0] && K.defaultMinutes == 60 && K.choices.contains(K.defaultMinutes))
    check("남은 시간 표시: 분은 올림, 1시간부터 시간과 분",
          K.note(remaining: 59 * 60 + 1, forever: false) == L("1시간 남음", "1 h left")
          && K.note(remaining: 47 * 60, forever: false) == L("47분 남음", "47 min left")
          && K.note(remaining: 20, forever: false) == L("1분 남음", "1 min left")
          && K.note(remaining: 90 * 60, forever: false) == L("1시간 30분", "1 h 30 min")
          && K.note(remaining: nil, forever: true) == L("계속", "On") && K.note(remaining: nil, forever: false) == L("끔", "Off"))
    let now = Date()
    check("다시 켜지면 남은 시간을 이어 가고, 지났으면 끝낸다",
          K.resume(savedEnd: now.addingTimeInterval(600).timeIntervalSince1970, now: now) != nil
          && K.resume(savedEnd: now.addingTimeInterval(-1).timeIntervalSince1970, now: now) == nil
          && K.resume(savedEnd: -1, now: now) == .distantFuture && K.resume(savedEnd: 0, now: now) == nil)
    check("배터리로 쓰다 10% 이하면 끝내고, 전원에 꽂혀 있거나 배터리가 없으면 그대로",
          K.shouldStopForBattery(onBattery: true, percent: 10) && !K.shouldStopForBattery(onBattery: true, percent: 11)
          && !K.shouldStopForBattery(onBattery: false, percent: 3) && !K.shouldStopForBattery(onBattery: true, percent: nil))
    check("시간 이름", K.label(30) == L("30분", "30 min") && K.label(120) == L("2시간", "2 h") && K.label(0) == L("계속", "Always"))
    check("칸 목록: 잠자기 막기는 권한 없이도 누를 수 있는 칸, 부드러운 스크롤은 작업 시간 자리",
          PanelTile.all.firstIndex(of: "scroll") == 2 && PanelTile.all.last == "awake" && !PanelTile.all.contains("log"))
}
