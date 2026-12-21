// 버그를 고친 뒤 더한 자동 시험. runSelfTests() 가 합계를 내기 직전에 부른다 (check 는 SelfTest.swift 의 것을 그대로 받는다).
// 화면, 네트워크, 손쉬운 사용 질의, 권한 없이 도는 것만 넣었다. 사용자 설정과 작업 기록은 읽지 않고, 파일은 임시 폴더에만 쓴다.
// 시간대를 바꿔 보는 시험은 끝나면 원래 시간대로 되돌린다. 동작 기록(log) 시험은 기록 파일 대신 임시 파일에 쓰고 맨 끝에 둔다.

import AppKit
import SwiftUI

/// 흐림 자리 알림(lhHaloReport)을 읽어 두는 보기 (GridFade 시험용)
private final class HaloSeen { var last: Bool? }
private struct HaloProbe: View {
    @Environment(\.lhHaloReport) private var halo
    let seen: HaloSeen
    var body: some View { seen.last = halo; return Color.clear.frame(width: 4, height: 4) }
}
/// 유리 빛을 그릴지(lhGlassLight)를 읽어 두는 보기 (MorphCard 시험용)
private final class GlassSeen { var last: Bool? }
private struct GlassProbe: View {
    @Environment(\.lhGlassLight) private var light
    let seen: GlassSeen
    var body: some View { seen.last = light; return Color.clear.frame(width: 4, height: 4) }
}

func runFixSelfTests(_ check: (String, Bool) -> Void) {
    func pages(_ titles: [String]) -> [PageEntry] { titles.enumerated().map { PageEntry(title: $1, index: $0) } }
    func entry(_ title: String, _ index: Int) -> PageEntry { PageEntry(title: title, index: index) }

    print("\n페이지 기록 (고친 것)")
    // 1.3.0의 '두 번 저장' 고치기는 고친 날(PageBook.doubledFixedAt) 전에 저장한 목록에만 쓴다
    let oldSave: [String: Any] = ["pages": ["A", "B", "A", "B"], "current": 3, "recent": [3, 1, 0], "at": 1_700_000_000.0]
    let halved = PageBook(saved: oldSave)
    check("예전에 두 번 저장된 목록은 반으로 줄인다", halved?.pages.map(\.title) == ["A", "B"] && halved?.current == entry("B", 1)
          && halved?.recent == [entry("B", 1), entry("A", 0)])
    let newSave: [String: Any] = ["pages": ["Mobile", "Desktop", "Mobile", "Desktop"], "current": 3, "at": PageBook.doubledFixedAt + 1]
    let kept = PageBook(saved: newSave)
    check("고친 뒤에 저장한 반복 목록은 그대로 둔다", kept?.pages.count == 4 && kept?.current?.index == 3
          && PageBook(saved: ["pages": ["Design", "Design"]])?.pages.count == 1)
    check("지금 저장한 기록은 다시 읽어도 그대로다 (반으로 줄지 않는다)", {
        let b = PageBook(); b.pages = pages(["Mobile", "Desktop", "Mobile", "Desktop"]); b.current = b.pages[3]
        b.recent = [b.pages[1]]; b.ids = ["1-2": "Desktop"]
        guard let r = PageBook(saved: b.saved) else { return false }
        return r.pages == b.pages && r.current == entry("Desktop", 3) && r.recent == [entry("Desktop", 1)]
            && r.ids == ["1-2": "Desktop"] && r.fromDisk
    }())
    check("페이지 이름을 바꾸면 기록이 새 이름을 따른다 (이동이 아니다)", {
        let b = PageBook(); b.pages = pages(["P1", "Page 2", "P3"]); b.current = b.pages[1]; b.back = [b.pages[0]]
        b.recent = [b.pages[1]]; b.ids = ["1-2": "Page 2"]
        let r = b.replacePages(pages(["P1", "Explorations", "P3"]))
        return r?.from == "Page 2" && r?.to == "Explorations" && b.current == entry("Explorations", 1)
            && b.ids == ["1-2": "Explorations"] && b.recent == [entry("Explorations", 1)] && b.back == [entry("P1", 0)]
    }())
    check("위에 페이지가 늘어도 최근 목록에 같은 페이지는 한 번만", {
        let b = PageBook(); b.pages = pages(["A", "Specs", "C"]); b.recent = [b.pages[1]]
        b.replacePages(pages(["A", "New", "Specs", "C"]))
        b.noteVisit(entry("Specs", 2))
        return b.recent == [entry("Specs", 2)]
    }())
    check("저장은 지금 목록의 순서 번호로, 같은 페이지는 한 번만", {
        let b = PageBook(); b.pages = pages(["A", "New", "Specs"]); b.current = entry("Specs", 1)
        b.recent = [entry("Specs", 1), entry("Specs", 2), entry("Gone", 0)]
        return (b.saved["current"] as? Int) == 2 && (b.saved["recent"] as? [Int]) == [2]
    }())
    check("뒤로 기록 끝의 없어진 페이지는 버린다", {
        let b = PageBook(); b.pages = pages(["A", "C"]); b.back = [entry("A", 0), entry("B", 1)]
        return b.dropDeadEnds() && b.back == [entry("A", 0)] && !b.dropDeadEnds()
    }())
    check("덜 그려졌을 수 있는 짧은 목록은 목록과 기록을 두고, 두 번 잇달아 같게 읽히면 없어진 페이지를 뺀다", {
        let b = PageBook(); b.pages = pages(["A", "B", "C"]); b.current = b.pages[2]; b.back = [b.pages[2]]; b.ids = ["9": "C"]
        let partial = b.replacePages(pages(["A", "B"])) == nil && b.pages.count == 3 && b.back == [entry("C", 2)] && b.current?.title == "C"
            && b.ids == ["9": "C"] && !b.dropDeadEnds()
        b.replacePages(pages(["A", "B"]))
        return partial && b.pages == pages(["A", "B"]) && b.back.isEmpty && b.current == nil && b.ids.isEmpty
    }())
    check("짧은 목록 사이에 다 읽은 목록이 끼면 지운 것으로 보지 않는다", {
        let b = PageBook(); b.pages = pages(["A", "B", "C"]); b.back = [b.pages[2]]
        b.replacePages(pages(["A", "B"])); b.replacePages(pages(["A", "B", "C"])); b.replacePages(pages(["A", "B"]))
        return b.pages.count == 3 && b.back == [entry("C", 2)]
    }())
    // go 와 처음 맞추기는 목록을 한 번만 읽는다: 덜 그려진 채 같게 읽혔을 수 있어 지운 것으로 정하지 않는다
    check("한 번만 읽은 목록은 같아도 지운 것으로 정하지 않고, 두 번 읽어 확인한 목록이 같으면 정한다", {
        let all = pages((0..<30).map { "P\($0)" })
        let b = PageBook(); b.pages = all; b.current = all[10]; b.back = [all[5], all[25]]; b.ids = ["9-25": "P25"]
        let part = Array(all.prefix(20))
        b.replacePages(part)                    // 패널을 펼친 동안 읽은 것 (덜 그려졌을 수 있다)
        b.replacePages(part, checked: false)    // 그 목록에서 P25 를 골랐다: go 가 한 번 읽은 것도 같다
        let kept = b.pages == all && b.back == [all[5], all[25]] && b.ids == ["9-25": "P25"] && b.resolveMove(all[25], .jump) == all[25]
        b.replacePages(part, checked: false)
        b.replacePages(part)                    // 두 번 읽어 확인한 목록도 같다: 지웠다
        return kept && b.pages == part && b.back == [all[5]] && b.ids.isEmpty
    }())
    // 펼치자마자 팔레트에서 골라 go 가 덜 그려진 목록을 한 번 읽었다: 그 뒤 확인한 읽기 한 번만으로는 정하지 않는다
    check("한 번만 읽은 목록으로 시작한 짧은 목록은 확인한 읽기가 두 번 같아야 지운 것으로 본다", {
        let b = PageBook(); b.pages = pages(["A", "B", "C"]); b.back = [b.pages[2]]
        b.replacePages(pages(["A", "B"]), checked: false)
        b.replacePages(pages(["A", "B"]))
        let held = b.pages.count == 3 && b.back == [entry("C", 2)]
        b.replacePages(pages(["A", "B"]))
        return held && b.pages == pages(["A", "B"]) && b.back.isEmpty
    }())
    // 접힌 동안 D 를 지웠다 (패널을 펼쳐 읽은 적 없음): 칩의 뒤로 가기는 첫 번에 못 찾고, 두 번째 누르면 그다음 기록으로 간다
    check("이동하며 읽은 목록만으로도 두 번째 뒤로 가기에서 지운 페이지를 건너뛴다", {
        let b = PageBook(); b.pages = pages(["A", "B", "C", "D", "E"]); b.current = b.pages[2]
        b.back = [b.pages[0], b.pages[1], b.pages[3]]
        let fresh = pages(["A", "B", "C", "E"])
        b.replacePages(fresh)                   // 첫 누르기의 읽기
        let first = b.resolveMove(entry("D", 3), .back) == entry("D", 3)   // 아직 알던 목록이라 D 를 누르려다 못 찾는다
        b.replacePages(fresh)                   // 두 번째 누르기의 읽기도 같다
        return first && b.resolveMove(entry("D", 3), .back) == entry("B", 1) && b.back == [entry("A", 0), entry("B", 1)]
    }())
    // 30쪽 파일에서 패널을 펼친 첫 읽기가 앞 20줄만 읽고 패널이 접혔다: 뒤로 가기는 P25 로 가야 한다
    check("덜 그려진 목록(앞 20줄)을 읽어도 기록과 저장 값이 그대로이고 뒤로 가면 그 페이지로 간다", {
        let all = pages((0..<30).map { "P\($0)" })
        let b = PageBook(); b.pages = all; b.current = all[10]; b.back = [all[5], all[25]]; b.recent = [all[10], all[25], all[5]]
        b.ids = ["9-25": "P25"]
        let kept = b.replacePages(Array(all.prefix(20))) == nil && !b.dropDeadEnds() && b.back.last == all[25]
            && (b.saved["current"] as? Int) == 10 && (b.saved["recent"] as? [Int]) == [10, 25, 5] && b.ids == ["9-25": "P25"]
        b.replacePages(all)   // 이동하며 다 읽은 목록
        return kept && b.resolveMove(all[25], .back) == all[25] && b.back == [all[5], all[25]]
    }())
    check("덜 그려진 목록에 새 페이지가 섞여 있어도 기록을 지우지 않고, 다 읽으면 새 순서로 맞춘다", {
        let all = (0..<30).map { "P\($0)" }
        var real = all; real.insert("New", at: 3)
        let b = PageBook(); b.pages = pages(all); b.current = b.pages[25]; b.back = [b.pages[5], b.pages[22]]
        b.recent = [b.pages[25], b.pages[22], b.pages[5]]; b.ids = ["9-25": "P25", "9-22": "P22"]
        b.replacePages(pages(Array(real.prefix(20))))
        let kept = b.current == entry("P25", 25) && b.back == [entry("P5", 5), entry("P22", 22)] && b.ids.count == 2
        b.replacePages(pages(real))
        return kept && b.current == entry("P25", 26) && b.back == [entry("P5", 6), entry("P22", 23)]
            && b.recent == [entry("P25", 26), entry("P22", 23), entry("P5", 6)] && b.ids == ["9-25": "P25", "9-22": "P22"]
    }())
    // 접힌 동안 다른 사람이 B 를 B2 로 바꿨다: 이동하며 새로 읽은 목록에서 알아채면 옛 이름으로 부탁받은 이동도 첫 번에 간다
    check("이동하며 새로 읽은 목록에서 이름이 바뀐 페이지는 새 이름으로 찾는다", {
        let b = PageBook(); b.pages = pages(["A", "B", "C"]); b.current = b.pages[2]; b.back = [b.pages[0], b.pages[1]]
        let target = entry("B", 1)   // 옮기기 전에 옛 목록에서 찾은 값
        b.replacePages(pages(["A", "B2", "C"]))
        return b.resolveMove(target, .back) == entry("B2", 1) && b.resolveMove(target, .jump) == entry("B2", 1)
            && b.back == [entry("A", 0), entry("B2", 1)] && b.resolveMove(entry("D", 1), .jump) == nil
    }())
    check("뒤로, 앞으로 갈 페이지가 이동하며 읽은 목록에서 지워진 것으로 확인되면 그다음 기록으로 간다", {
        let b = PageBook(); b.pages = pages(["A", "B", "C", "D", "E"]); b.current = b.pages[2]
        b.back = [b.pages[0], b.pages[1], b.pages[3]]; b.forward = [b.pages[4], b.pages[3]]
        let fresh = pages(["A", "B", "C", "E"])
        b.replacePages(fresh)   // 패널을 펼쳐 둔 동안 읽은 것 (덜 그려졌을 수 있다)
        b.replacePages(fresh)   // 이동하며 다시 읽은 것도 같다: 지웠다
        return b.resolveMove(entry("D", 3), .back) == entry("B", 1) && b.resolveMove(entry("D", 3), .forward) == entry("E", 3)
            && b.resolveMove(entry("D", 3), .jump) == nil
    }())
    // C 를 지운 목록이 한 번만 읽혔고 다음 읽기 전에 B 를 B2 로 바꿨다: 기록과 주소 번호는 B2 를 따르고 뒤로 가면 B2 로 간다
    check("짧은 목록을 두는 동안 이름을 바꾼 페이지도 기록에 새 이름으로 남는다", {
        let b = PageBook(); b.pages = pages(["A", "B", "C", "D"]); b.current = b.pages[3]; b.back = [b.pages[0], b.pages[1]]
        b.recent = [b.pages[3], b.pages[1], b.pages[0]]; b.ids = ["1-2": "B"]
        let held = b.replacePages(pages(["A", "B", "D"])) == nil
        let r = b.replacePages(pages(["A", "B2", "D"]))   // 이동하며 읽은 것이면 옛 이름 B 로 부탁받은 뒤로 가기도 B2 로 간다
        let carried = r?.from == "B" && r?.to == "B2" && b.pages.map(\.title) == ["A", "B2", "C", "D"]
            && b.back == [entry("A", 0), entry("B2", 1)] && b.ids == ["1-2": "B2"] && b.resolveMove(entry("B", 1), .back) == entry("B2", 1)
        b.replacePages(pages(["A", "B2", "D"]))   // 다음 읽기도 같다: C 를 지웠다
        return held && carried && b.pages == pages(["A", "B2", "D"]) && b.back == [entry("A", 0), entry("B2", 1)]
            && b.current == entry("D", 2) && b.recent == [entry("D", 2), entry("B2", 1), entry("A", 0)] && b.ids == ["1-2": "B2"]
    }())
    check("짧은 목록을 두는 동안 한 번만 읽은 목록에서 이름이 바뀌어도, 앞서 확인한 읽기는 그대로 세어 다음 확인한 읽기에서 정한다", {
        let b = PageBook(); b.pages = pages(["A", "B", "C", "D"]); b.back = [b.pages[1], b.pages[2]]
        b.replacePages(pages(["A", "B", "D"]))                                  // 확인한 읽기: C 가 빠졌다
        let r = b.replacePages(pages(["A", "B2", "D"]), checked: false)         // go 가 한 번 읽은 목록에서 B 를 B2 로 바꾼 것을 알아챘다
        b.replacePages(pages(["A", "B2", "D"]))                                 // 확인한 읽기도 같다: C 를 지웠다
        return r?.to == "B2" && b.pages == pages(["A", "B2", "D"]) && b.back == [entry("B2", 1)]
    }())
    check("한 번만 읽은 목록으로 시작한 짧은 목록은 이름이 바뀌어 다시 읽혀도, 확인한 읽기가 두 번 같아야 지운 것으로 본다", {
        let b = PageBook(); b.pages = pages(["A", "B", "C", "D"]); b.back = [b.pages[1], b.pages[2]]
        b.replacePages(pages(["A", "B", "D"]), checked: false)                  // go 가 한 번 읽은 목록: C 가 빠졌다
        let r = b.replacePages(pages(["A", "B2", "D"]), checked: false)         // 다음에 한 번 읽은 목록에서 B 를 B2 로 바꿨다
        b.replacePages(pages(["A", "B2", "D"]))                                 // 확인한 읽기: 아직 정하지 않는다
        let held = r?.to == "B2" && b.pages == pages(["A", "B2", "C", "D"]) && b.back == [entry("B2", 1), entry("C", 2)]
        b.replacePages(pages(["A", "B2", "D"]))                                 // 확인한 읽기가 또 같다: C 를 지웠다
        return held && b.pages == pages(["A", "B2", "D"]) && b.back == [entry("B2", 1)]
    }())
    check("확인한 읽기로 둔 짧은 목록이 한 번만 읽은 다른 목록으로 바뀌면, 새 목록은 확인한 읽기가 두 번 같아야 정한다", {
        let b = PageBook(); b.pages = pages(["A", "B", "C", "D"]); b.back = [b.pages[1], b.pages[2]]
        b.replacePages(pages(["A", "B", "C"]))                  // 확인한 읽기: D 가 빠졌다
        b.replacePages(pages(["A", "B"]), checked: false)       // go 가 한 번 읽은 목록: C 도 빠졌다 (덜 그려졌을 수 있다)
        b.replacePages(pages(["A", "B"]))                       // 확인한 읽기: 아직 정하지 않는다
        let held = b.pages.count == 4 && b.back == [entry("B", 1), entry("C", 2)]
        b.replacePages(pages(["A", "B"]))                       // 확인한 읽기가 또 같다: C, D 를 지웠다
        return held && b.pages == pages(["A", "B"]) && b.back == [entry("B", 1)]
    }())
    check("짧은 목록 사이에 알던 이름이 다른 자리에 보이면 이름 바꾸기로 보지 않는다 (덜 그려진 줄)", {
        let b = PageBook(); b.pages = pages(["A", "B", "C", "D"]); b.back = [b.pages[1], b.pages[2]]
        b.replacePages(pages(["A", "C", "D"]))
        return b.replacePages(pages(["A", "B", "D"])) == nil && b.pages == pages(["A", "B", "C", "D"])
            && b.back == [entry("B", 1), entry("C", 2)]
    }())
    check("바로가기 창: 줄 id가 겹치지 않고 지금 페이지를 다시 찾는다", {
        let m = PaletteModel(), b = PageBook()
        b.pages = pages(["A", "New", "Specs"]); b.current = entry("A", 5)
        b.recent = [entry("Specs", 1), entry("Specs", 2), entry("A", 0)]
        m.book = b
        let ids = m.items.map(\.id)
        return Set(ids).count == ids.count && m.items.filter { $0.id.hasPrefix("r") }.map(\.entry) == [entry("Specs", 2)]
            && m.items.first { $0.isCurrent }?.entry == entry("A", 0)
    }())
    check("주소 번호는 500개를 넘으면 지금 것 하나만 남긴다", {
        let b = PageBook(); for i in 0..<501 { b.ids["\(i)"] = "P" }; b.capIDs(keeping: "7")
        let c = PageBook(); for i in 0..<500 { c.ids["\(i)"] = "P" }; c.capIDs(keeping: "7")
        return b.ids == ["7": "P"] && c.ids.count == 500
    }())
    let fileID = { (s: String) in FigmaReader.fileID(URL(string: s)!) }
    check("브랜치는 원본 파일과 따로 기록한다", fileID("https://www.figma.com/design/MAIN123/branch/BR456/My-File?node-id=1-2") == "BR456"
          && fileID("https://www.figma.com/design/MAIN123/My-File?node-id=1-2") == "MAIN123"
          && fileID("https://www.figma.com/design/MAIN123/branch") == "MAIN123" && fileID("https://example.com/design/X/Y") == nil)
    check("빈 읽기는 숨긴 화면처럼 보여도 읽힌 것이 아니다", {
        var l = PaneLayout(); let emptyRead = l.isHidden && !l.loaded; l.loaded = true
        return emptyRead && l.isHidden && l.loaded
    }())

    print("\n페이지 이동 덮개 (고친 것)")
    let wide = CGRect(x: 0, y: 0, width: 1920, height: 1080), focused = CGRect(x: 200, y: 100, width: 1000, height: 700)
    let paneRect = CGRect(x: 200, y: 140, width: 1000, height: 660)
    check("덮개: 엔진이 읽은 창을 뒤의 더 큰 창보다 먼저 찍는다", PanelCover.pickWindow([wide, focused], rect: paneRect, window: focused) == 1)
    check("덮개: 창 자리가 2pt 안으로 어긋나도 같은 창", PanelCover.pickWindow([wide, focused], rect: paneRect,
                                                                  window: CGRect(x: 201.5, y: 98.5, width: 999, height: 701)) == 1)
    // 엔진이 읽은 창이 더 크면 뒤에 숨은 작은 창(이것도 화면을 품는다)이 아니라 그 창: '품은 가장 작은 창'만으로는 고르지 못한다
    check("덮개: 엔진이 읽은 창이 뒤의 작은 창보다 커도 그 창 (2pt 어긋남까지)", PanelCover.pickWindow([focused, wide], rect: paneRect, window: wide) == 1
          && PanelCover.pickWindow([focused, wide], rect: paneRect, window: CGRect(x: 1.5, y: -1.5, width: 1921, height: 1079)) == 1)
    check("덮개: 창 정보가 없으면 화면을 품은 가장 작은 창", PanelCover.pickWindow([wide, focused], rect: paneRect, window: nil) == 1)
    check("덮개: 품은 창이 없으면 겹치는 가장 큰 창", PanelCover.pickWindow([CGRect(x: 0, y: 0, width: 800, height: 600), CGRect(x: 700, y: 0, width: 400, height: 300)],
                                                         rect: CGRect(x: 600, y: 100, width: 300, height: 300), window: nil) == 0)
    check("덮개: 화면에 닿지 않는 창은 자리가 맞아도 고르지 않는다",
          PanelCover.pickWindow([CGRect(x: 0, y: 0, width: 300, height: 300), CGRect(x: 1000, y: 0, width: 800, height: 600)],
                                rect: CGRect(x: 1100, y: 50, width: 500, height: 400), window: CGRect(x: 0, y: 0, width: 300, height: 300)) == 1
          && PanelCover.pickWindow([CGRect(x: 0, y: 0, width: 100, height: 100)], rect: CGRect(x: 500, y: 500, width: 10, height: 10), window: nil) == nil)
    check("덮개: 같은 창 자리는 2pt까지", PanelCover.sameFrame(CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 2, y: -2, width: 98, height: 102))
          && !PanelCover.sameFrame(CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 0, y: 0, width: 103, height: 100)))
    check("덮개가 없으면 번호 붙은 걷기, 늦추기는 아무 일도 하지 않는다", {
        PanelCover.hide(after: 0, token: PanelCover.generation + 1)
        PanelCover.extendLifetime(to: 4, token: PanelCover.generation)
        return !PanelCover.isUp(PanelCover.generation) && !PanelCover.isUp(PanelCover.generation + 1)
    }())

    print("\n패널 펼치기 (고친 것)")
    // 패널 펼치기를 꺼 두면(managing: false) 펼치기에만 쓰는 일은 기다리지 않는다
    let paused = Pane(element: AXUIElementCreateSystemWide(), frame: .zero, now: 0)
    check("꺼 둔 동안 처음 본 화면은 0.04초로 보지 않는다", paused.needsQuickTick(100) && paused.inTransition(100)
          && !paused.needsQuickTick(100, managing: false) && !paused.inTransition(100, managing: false))
    paused.defaultDone = true; paused.autoOpened = true; paused.edgeSince = 99
    check("꺼 둔 동안 펼쳐 둔 패널, 끝에 머무는 것은 기다리지 않는다", paused.needsQuickTick(100) && paused.inTransition(100)
          && !paused.needsQuickTick(100, managing: false) && !paused.inTransition(100, managing: false))
    paused.collapseUntil = 101
    check("꺼 둔 동안에도 접는 중이면 매 확인마다 본다", paused.needsQuickTick(100.5, managing: false) && paused.inTransition(100.5, managing: false)
          && !paused.needsQuickTick(101.5, managing: false))
    let moving = Pane(element: AXUIElementCreateSystemWide(), frame: .zero, now: 0)
    moving.defaultDone = true; moving.mode = .minimized; moving.pendingTitle = ("P", 99.5)
    let opening = Pane(element: AXUIElementCreateSystemWide(), frame: .zero, now: 95)
    check("꺼 둔 동안에도 페이지 이동, 파일 열기는 바쁘게 읽는다", moving.inTransition(100.5, managing: false) && !moving.needsQuickTick(100.5, managing: false)
          && opening.inTransition(100, managing: false) && !opening.inTransition(111, managing: false))
    // 꺼 둔 동안 보이는 화면은 맞춘 것으로 친다 (tick 이 settlePaused 를 부른다): 다시 켜는 순간 접거나 숨긴 UI를 꺼내지 않는다
    check("꺼 둔 동안 보이는 화면은 다시 켜도 처음 본 화면 맞추기를 하지 않는다 (보이지 않는 화면은 그대로)", {
        let seen = Pane(element: AXUIElementCreateSystemWide(), frame: .zero, now: 0)
        let behind = Pane(element: AXUIElementCreateSystemWide(), frame: .zero, now: 0); behind.present = false
        Engine.settlePaused([seen, behind])
        return seen.defaultDone && seen.shownForDefault && !seen.needsQuickTick(100) && !seen.inTransition(100)
            && !behind.defaultDone && !behind.shownForDefault
    }())
    // continuousUptime 은 mach_continuous_time (잠든 시간까지 넣는 시계)과 같다. systemUptime 은 잠든 동안 멈춘다
    var timebase = mach_timebase_info_data_t(); mach_timebase_info(&timebase)
    let wall = continuousUptime()
    let machContinuous = Double(mach_continuous_time()) * Double(timebase.numer) / Double(timebase.denom) / 1e9
    check("자리 비움 시계는 잠든 시간도 센다 (systemUptime 보다 늦지 않다)", wall + 0.001 >= ProcessInfo.processInfo.systemUptime
          && abs(machContinuous - wall) < 0.05
          && Engine.isBack(lastWork: wall - Engine.awayGap, now: wall) && !Engine.isBack(lastWork: wall - 60, now: wall))
    check("업데이트로 다시 켜면 열린 화면을 두고, 권한을 받고 다시 켜면 처음처럼", Engine.keepsOpenPanes(launchArgs: ["/x/Layerhover", "--relaunch"])
          && !Engine.keepsOpenPanes(launchArgs: ["/x/Layerhover", "--relaunch", "--granted"]) && !Engine.keepsOpenPanes(launchArgs: ["/x/Layerhover"]))
    // 다시 켜기 전에 맞춘 파일(keptFiles): 끝날 때 맞춘 화면의 bookKey 와 이름을 남기고, 같은 Figma에서 2분 안에 남긴 기록만 읽는다
    // 2분 안에 남긴 기록이 없으면(nil) 다시 켠 Layerhover가 처음 찾은 화면을 모두 그대로 둔다 (keepPanesOf). 기록이 있으면 기록대로만
    func relaunchPane(_ id: String?, _ name: String, settled: Bool) -> Pane {
        let p = Pane(element: AXUIElementCreateSystemWide(), frame: .zero, now: 0)
        p.fileID = id; p.fileKey = name; p.defaultDone = settled
        return p
    }
    let relaunchRecord = Engine.keptFilesRecord([relaunchPane("FA", "Design", settled: true), relaunchPane(nil, "Draft", settled: false),
                                                 relaunchPane(nil, "", settled: true)], carried: ["FX"], figma: 77, at: 1000)
    let relaunchKeys: Set<String> = ["FA", "Design", "FX"]
    check("다시 켜면: 맞춘 파일만 남기고, 2분 안에 남긴 기록만 읽으며 그 파일은 같은 Figma일 때만 쓴다", Engine.keptFileKeys(from: relaunchRecord, figma: 77, at: 1005) == relaunchKeys
          && Engine.keptFileKeys(from: relaunchRecord, figma: 77, at: 1119.9) == relaunchKeys && Engine.keptFileKeys(from: relaunchRecord, figma: 77, at: 1120) == nil
          && Engine.keptFileKeys(from: relaunchRecord, figma: 77, at: 999) == nil && Engine.keptFileKeys(from: relaunchRecord, figma: 78, at: 1005) == []
          && Engine.keptFileKeys(from: relaunchRecord, figma: nil, at: 1005) == [] && Engine.keptFileKeys(from: nil, figma: 77, at: 1005) == nil)
    check("다시 켜면: Layerhover가 펼쳐 두고 접지 않은 화면(선택해서 펼친 것도)은 빼고, 남길 파일이 없어도 아는 화면이 있으면 빈 기록을 남긴다", {
        let open = relaunchPane("FB", "Board", settled: true); open.autoOpened = true
        let picked = relaunchPane(nil, "Picked", settled: true); picked.autoOpened = true; picked.bySelection = true
        let mixed = Engine.keptFilesRecord([relaunchPane("FA", "Design", settled: true), open, picked], carried: ["FB", "Board", "FX"], figma: 77, at: 1000)
        return Engine.keptFileKeys(from: mixed, figma: 77, at: 1005) == ["FA", "Design", "FX"]
            && Engine.keptFileKeys(from: Engine.keptFilesRecord([open, picked], figma: 77, at: 1000), figma: 77, at: 1005) == []
            && Engine.keptFileKeys(from: Engine.keptFilesRecord([relaunchPane(nil, "Draft", settled: false)], figma: 77, at: 1000), figma: 77, at: 1005) == []
            && Engine.keptFileKeys(from: Engine.keptFilesRecord([], carried: [], figma: 77, at: 1000), figma: 77, at: 1005) == []
    }())
    check("다시 켜면: 아는 화면도 이어 온 기록도 없으면 기록을 지우고, 설정에 저장된 모양(plist)으로도 읽힌다", {
        guard Engine.keptFilesRecord([], figma: 77, at: 1000) == nil,
              Engine.keptFilesRecord([relaunchPane("FA", "Design", settled: true)], figma: 0, at: 1000) == nil,
              let record = relaunchRecord, let data = try? PropertyListSerialization.data(fromPropertyList: record, format: .binary, options: 0),
              let back = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return false }
        return Engine.keptFileKeys(from: back, figma: 77, at: 1005) == relaunchKeys
    }())
    check("다시 켜면: 2분 안의 기록이 있으면 비어 있어도 기록대로만 두고, 기록이 없으면 그 Figma의 화면을 모두 둔다", {
        let none = Engine.relaunchKeep(front: 77, keys: nil), empty = Engine.relaunchKeep(front: 77, keys: [])
        let some = Engine.relaunchKeep(front: 77, keys: ["FA"])
        return none.keepPanesOf == 77 && none.kept == nil && empty.keepPanesOf == nil && empty.kept == []
            && some.keepPanesOf == nil && some.kept == ["FA"]
    }())
    check("다시 켠 뒤 처음 보는 화면: 같은 파일은 주소로, 주소를 못 읽었으면 이름으로 찾고, 이름만 같은 다른 파일은 맞춘다",
          relaunchKeys.contains(relaunchPane("FA", "", settled: false).bookKey) && relaunchKeys.contains(relaunchPane(nil, "Design", settled: false).bookKey)
          && !relaunchKeys.contains(relaunchPane("FB", "Design", settled: false).bookKey))
    check("클릭 감시가 받은 클릭은 Figma에 간 것 (0.05초 어긋남까지)", Engine.clickReachedFigma(at: 10, lastClickUp: 10)
          && Engine.clickReachedFigma(at: 10, lastClickUp: 9.96) && Engine.clickReachedFigma(at: 10, lastClickUp: 10.03))
    check("감시가 받지 못한 클릭은 Layerhover 창을 누른 것", !Engine.clickReachedFigma(at: 10, lastClickUp: 9.9)
          && !Engine.clickReachedFigma(at: 10, lastClickUp: 9.5) && !Engine.clickReachedFigma(at: 10, lastClickUp: -100))
    // 어느 화면에도 없는 곳을 누른 클릭은 캔버스 위에서 떼어도 선택으로 펼치지 않는다 (selectionPressed 가 그 누르기를 적어 둔다)
    check("메뉴 막대, 탭 막대를 누른 것은 화면 밖 (뒤쪽 탭 자리도), 캔버스를 누른 것은 화면 안", {
        let front = Pane(element: AXUIElementCreateSystemWide(), frame: CGRect(x: 0, y: 80, width: 800, height: 900), now: 0)
        let behind = Pane(element: AXUIElementCreateSystemWide(), frame: CGRect(x: 800, y: 80, width: 800, height: 900), now: 0)
        behind.present = false
        return Engine.pressOffPanes(CGPoint(x: 300, y: 10), [front, behind]) && !Engine.pressOffPanes(CGPoint(x: 300, y: 500), [front, behind])
            && Engine.pressOffPanes(CGPoint(x: 1000, y: 500), [front, behind]) && Engine.pressOffPanes(CGPoint(x: 300, y: 500), [])
    }())
    // 키 감시는 Layerhover가 보낸 키를 받지 않는다: 보낸 뒤 0.3초 안이어도 감시가 받은 키는 사용자가 친 키다
    check("Layerhover가 보낸 키는 선택 입력이 아니고, 그 0.3초 안에 사용자가 친 키는 선택 입력이다", Engine.isOwnKey(at: 10, syntheticUntil: 10.3, lastKeyDown: 5)
          && !Engine.isOwnKey(at: 10.2, syntheticUntil: 10.3, lastKeyDown: 10.2) && !Engine.isOwnKey(at: 10.18, syntheticUntil: 10.3, lastKeyDown: 10.21)
          && !Engine.isOwnKey(at: 10, syntheticUntil: 10.3, lastKeyDown: 9.97) && !Engine.isOwnKey(at: 10.4, syntheticUntil: 10.3, lastKeyDown: 5))
    // 늦게 펼쳐진 패널: 늦게 갱신되는 시스템 입력 시각과 감시가 받은 시각 가운데 최근 것을 쓴다 (min)
    let pill = CGRect(x: 12, y: 89, width: 182, height: 48), onPill = CGPoint(x: 40, y: 110)
    check("늦게 펼친 것: 감시가 받은 최근 클릭으로 사용자가 펼친 것을 안다",
          Engine.expandedByUser(pointer: onPill, filePill: pill, clickAge: min(1.6, 0.25), keyAge: .infinity)
          && !Engine.expandedByUser(pointer: onPill, filePill: pill, clickAge: 1.6, keyAge: .infinity))
    check("늦게 펼친 것: 감시가 받은 최근 키도 Figma에 친 키로 본다", Engine.keyAgeInFigma(min(0.9, 0.2), frontFor: 60) == 0.2
          && Engine.keyAgeInFigma(min(0.9, 0.5), frontFor: 0.3) == .infinity)

    print("\n메뉴 막대, 창 (고친 것)")
    let one = [NSRect(x: 0, y: 0, width: 1512, height: 982)]
    let stacked = [NSRect(x: 0, y: 0, width: 3008, height: 1692), NSRect(x: 614, y: -1169, width: 1800, height: 1169)]
    let sideBySide = [NSRect(x: 0, y: 0, width: 3008, height: 1692), NSRect(x: 3008, y: 0, width: 2560, height: 1440)]
    func screen(_ x: CGFloat, _ y: CGFloat, _ frames: [NSRect]) -> Int? { AppDelegate.screenIndex(containing: NSPoint(x: x, y: y), in: frames) }
    check("화면 고르기: 맨 위 끝 점은 그 화면", screen(1300, 982, one) == 0)
    check("화면 고르기: 아래 화면의 맨 위 줄은 아래 화면", screen(1000, 0, stacked) == 1)
    check("화면 고르기: 위 화면의 맨 아래 줄은 위 화면", screen(1000, 0.5, stacked) == 0)
    check("화면 고르기: 위 화면 맨 위 끝은 위 화면", screen(1000, 1692, stacked) == 0)
    check("화면 고르기: 오른쪽 화면 맨 위 끝은 오른쪽 화면", screen(3008, 1440, sideBySide) == 1)
    check("화면 고르기: 왼쪽 화면 맨 위 끝은 왼쪽 화면", screen(3007.5, 1692, sideBySide) == 0)
    check("화면 고르기: 화면 밖 점은 어느 화면도 아니다", screen(-10, 500, one) == nil)
    let rateLimited = Data("{\"message\":\"API rate limit exceeded\"}".utf8)
    check("릴리스 응답: 404 는 끝, 403 과 오프라인은 다시", WhatsNew.bodyFromResponse(status: 404, data: nil) == ""
          && WhatsNew.bodyFromResponse(status: 403, data: rateLimited) == nil && WhatsNew.bodyFromResponse(status: nil, data: nil) == nil
          && WhatsNew.bodyFromResponse(status: 500, data: Data("{}".utf8)) == nil)
    check("릴리스 응답: 200 본문, 빈 본문, JSON 아님", WhatsNew.bodyFromResponse(status: 200, data: Data("{\"body\":\"- a\"}".utf8)) == "- a"
          && WhatsNew.bodyFromResponse(status: 200, data: Data("{\"body\":null}".utf8)) == ""
          && WhatsNew.bodyFromResponse(status: 200, data: Data("<html></html>".utf8)) == nil)
    check("그릴 크기가 없으면 nil, 있으면 2배", snapshot2x(NSView(frame: .zero)) == nil
          && snapshot2x(NSView(frame: NSRect(x: 0, y: 0, width: 0.3, height: 0.3))) == nil
          && snapshot2x(NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 5))).map {
              $0.pixelsWide == 20 && $0.pixelsHigh == 10 && $0.size == NSSize(width: 10, height: 5) } == true)
    check("위치 권한 설명: 기본은 영어, ko.lproj 는 한국어", {
        let hangul: (String?) -> Bool = { ($0 ?? "").unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) } }
        let ko = Bundle.main.url(forResource: "InfoPlist", withExtension: "strings", subdirectory: nil, localization: "ko")
            .flatMap { NSDictionary(contentsOf: $0) as? [String: String] }
        let info = Bundle.main.infoDictionary ?? [:]
        let described = ["NSLocationUsageDescription", "NSLocationWhenInUseUsageDescription"].allSatisfy { k in
            !hangul(info[k] as? String) && !(info[k] as? String ?? "").isEmpty && hangul(ko?[k])
        }
        return described && info["CFBundleDevelopmentRegion"] as? String == "en" && info["CFBundleLocalizations"] as? [String] == ["en", "ko"]
    }())
    check("위치 권한 설명(영어): 두 키가 같은 문장이고 Used 는 한 번만", {
        let info = Bundle.main.infoDictionary ?? [:]
        let usage = info["NSLocationUsageDescription"] as? String ?? ""
        return !usage.isEmpty && usage == info["NSLocationWhenInUseUsageDescription"] as? String
            && usage.components(separatedBy: "Used").count == 2
    }())
    // 바로가기 창의 esc 는 조합 중이어도 바로 닫는다: 조합 중인 글자만 확정하지 않고 지우고, 확정한 글자는 둔다
    check("입력기: esc 로 닫을 때 조합 중인 글자만 버리고, 조합 중이 아니면 그대로 둔다", {
        let none = NSRange(location: NSNotFound, length: 0)
        let tv = NSTextView()
        tv.insertText("설", replacementRange: none)
        tv.setMarkedText("계", selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
        let wasComposing = tv.hasMarkedText()
        PageNavigator.discardMarkedText(in: tv)
        let dropped = wasComposing && !tv.hasMarkedText() && tv.string == "설"
        let typed = NSTextView()
        typed.insertText("설계", replacementRange: none)
        PageNavigator.discardMarkedText(in: typed)
        PageNavigator.discardMarkedText(in: nil)
        return dropped && typed.string == "설계" && !typed.hasMarkedText()
    }())
    check("팔레트: esc 는 조합 중이어도 닫고, 조합 중이면 ⏎ 와 화살표는 입력기에 넘긴다", {
        typealias K = PageNavigator.PaletteKey
        let composing: [K] = [53, 36, 76, 125, 126, 0].map { PageNavigator.paletteKey($0, composing: true) }
        let typing: [K] = [53, 36, 76, 125, 126, 0].map { PageNavigator.paletteKey($0, composing: false) }
        return composing == [.close, .pass, .pass, .pass, .pass, .pass] && typing == [.close, .choose, .choose, .down, .up, .pass]
    }())
    check("앞으로 기록 끝의 없어진 페이지도 버리고, 없어진 페이지뿐인 뒤로 기록은 비운다", {
        let b = PageBook(); b.pages = pages(["A", "C"]); b.back = [entry("B", 1)]; b.forward = [entry("C", 1), entry("D", 3)]
        return b.dropDeadEnds() && b.back.isEmpty && b.forward == [entry("C", 1)]
    }())
    // 바로가기 창의 handleKey 는 첫 응답자(필드 편집기, NSTextView)가 조합 중이면 키를 입력기에 넘긴다
    let composing = NSTextView()
    composing.setMarkedText("계", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
    let markedWhileComposing = ((composing as NSResponder) as? NSTextInputClient)?.hasMarkedText() == true
    composing.insertText("계", replacementRange: NSRange(location: NSNotFound, length: 0))
    check("입력기: 조합 중인 글자를 알아보고, 확정하면 조합 중이 아니다", markedWhileComposing
          && ((composing as NSResponder) as? NSTextInputClient)?.hasMarkedText() == false)
    for w in 0..<(GlassLight.cacheLimit + 6) {
        _ = GlassLight.images(width: CGFloat(8 + w), height: 8, radius: 2, bezel: 8, dark: false, continuous: false)
    }
    check("유리 빛 캐시는 한도를 넘지 않는다", GlassLight.cachedCount > 0 && GlassLight.cachedCount <= GlassLight.cacheLimit)
    let lightA = GlassLight.images(width: 140, height: 64, radius: 32, bezel: 13, dark: true, continuous: true)
    let lightB = GlassLight.images(width: 140.3, height: 63.8, radius: 32, bezel: 13, dark: true, continuous: true)
    check("반올림해 같은 크기는 캐시에서 꺼낸다", lightA != nil && lightA?.shade === lightB?.shade && lightA?.light === lightB?.light)
    let activity = MenuPanelWindow.openActivityOptions
    check("패널이 열려 있어도 Mac 잠자기를 막지 않는다", !activity.contains(.idleSystemSleepDisabled) && !activity.contains(.idleDisplaySleepDisabled)
          && !activity.contains(.userInitiated) && activity.contains(.latencyCritical) && activity.contains(.userInitiatedAllowingIdleSystemSleep))
    let env = EnvironmentValues()
    check("패널 밖 창은 열린 패널, 유리 빛이 기본으로 켜져 있다", env.lhPanelOpen && env.lhGlassLight && env.lhHaloReport)
    // 격자의 흐림 자리 알림은 움직이는 중의 지금 투명도로 정한다 (GridFade, 목표값이 아니라). 창에 띄우지 않고 배치만 한다
    func haloReported(_ progress: CGFloat, outer: Bool = true) -> Bool? {
        let seen = HaloSeen()
        let host = NSHostingView(rootView: HaloProbe(seen: seen).modifier(GridFade(progress: progress)).environment(\.lhHaloReport, outer))
        host.frame = NSRect(x: 0, y: 0, width: 8, height: 8)
        host.layoutSubtreeIfNeeded()
        return seen.last
    }
    check("격자 흐림 자리: 아직 보이는 칸만 알리고, 바깥의 가림을 덮어쓰지 않는다", haloReported(0) == true && haloReported(0.29) == true
          && haloReported(0.3) == false && haloReported(1) == false && haloReported(0, outer: false) == false)
    // 칸이 세부 화면으로 커지는 동안(0과 1 사이)은 유리 빛을 그리지 않는다: 크기마다 새 그림을 만들어 캐시에 쌓던 것
    func glassLit(_ progress: CGFloat) -> Bool? {
        let seen = GlassSeen()
        let card = MorphCard(progress: progress, from: CGRect(x: 0, y: 0, width: 120, height: 44), natural: CGSize(width: 200, height: 120),
                             face: AnyView(GlassProbe(seen: seen)), detail: AnyView(Color.clear), onSize: { _ in })
        let host = NSHostingView(rootView: Color.clear.modifier(card))
        host.frame = NSRect(x: 0, y: 0, width: 240, height: 160)
        host.layoutSubtreeIfNeeded()
        return seen.last
    }
    check("커지는 카드: 움직이는 동안만 유리 빛을 끈다", glassLit(0) == true && glassLit(0.5) == false && glassLit(1) == true)

    print("\n날씨 (고친 것)")
    check("wttr 진눈깨비 317, 320 → wx-rain, 눈 323 → wx-snow", WeatherService.wwoMarkID(code: 317, isDay: true) == "wx-rain"
          && WeatherService.wwoMarkID(code: 320, isDay: true) == "wx-rain" && WeatherService.wwoMarkID(code: 323, isDay: true) == "wx-snow")
    check("날씨 다시 받기: 30초, 1분, 2분, 그 뒤 5분",
          [0, 1, 2, 3, 4, 50, -5].map { WeatherService.retryDelay(after: $0) } == [30, 30, 60, 120, 300, 300, 30]
          && (0...20).allSatisfy { WeatherService.retryDelay(after: $0) < 30 * 60 })
    check("날씨 값은 2시간이 지나면 버린다", WeatherService.maxAge == 2 * 3600 && !WeatherService.isStale(fetchedAt: nil, now: 1e6)
          && !WeatherService.isStale(fetchedAt: 1000, now: 1000 + 7199) && WeatherService.isStale(fetchedAt: 1000, now: 1000 + 7200)
          && WeatherService.isStale(fetchedAt: 1000, now: 1000 + 10 * 3600))
    check("네트워크가 돌아와도 받기 시작한 지 30초 안이면 바로 받지 않고 30초가 찰 때까지 기다린다",
          WeatherService.reconnectDelay(lastAttempt: nil, now: 1000) == 0 && WeatherService.reconnectDelay(lastAttempt: 1000, now: 1010) == 20
          && WeatherService.reconnectDelay(lastAttempt: 1000, now: 1030) == 0 && WeatherService.reconnectDelay(lastAttempt: 1000, now: 1000 + 3600) == 0
          && WeatherService.reconnectDelay(lastAttempt: 1000, now: 1000) == 30)
    let offWeather = WeatherService()   // 시작하지 않은 것 (위치를 묻지 않는다)
    offWeather.refresh()
    check("날씨: 켜기 전에는 값도 한 줄도 없다", offWeather.state == .off && offWeather.temperature == nil && offWeather.statusLine == "")
    check("온도 단위는 측정 단위가 아니라 지역의 온도 단위를 따른다", WeatherService.usesFahrenheit(Locale(identifier: "en_US"))
          && !WeatherService.usesFahrenheit(Locale(identifier: "ko_KR")) && !WeatherService.usesFahrenheit(Locale(identifier: "en_GB"))
          && !WeatherService.usesFahrenheit(Locale(identifier: "en_LR")) && WeatherService.usesFahrenheit(Locale(identifier: "en_PR")))
    check("온도 단위: 설정에서 고른 온도(@mu=)가 지역보다 먼저", WeatherService.usesFahrenheit(Locale(identifier: "ko_KR@mu=fahrenhe"))
          && !WeatherService.usesFahrenheit(Locale(identifier: "en_US@mu=celsius")))

    print("\n작업 기록, 요약 (고친 것)")
    var csvDay = DayStats(date: "2026-12-01"); csvDay.active = 3600; csvDay.files = ["A": 3000]; csvDay.pages = ["A\tP1": 1800]
    check("CSV에 페이지를 모르던 시간과 파일이 없던 시간도 들어간다 (긴 것부터)", ActivityLog.csv([csvDay]).contains(
        "2026-12-01,figma,\"A\",\"P1\",30.0\n2026-12-01,figma,\"A\",\"\",20.0\n2026-12-01,figma,\"\",\"\",10.0\n"))
    var tinyDay = DayStats(date: "2026-12-02"); tinyDay.active = 600; tinyDay.files = ["A": 600]; tinyDay.pages = ["A\tP": 599]
    check("3초가 안 되는 나머지는 줄을 만들지 않는다", ActivityLog.csv([tinyDay]) == "date,kind,file,page,minutes\n2026-12-02,figma,\"A\",\"P\",10.0\n")
    var injDay = DayStats(date: "2026-12-03"); injDay.active = 60; injDay.files = ["=HYPERLINK(1)": 60]
    injDay.pages = ["=HYPERLINK(1)\t- Archive": 60]; injDay.aiApps = ["@x": 60]
    let injOut = ActivityLog.csv([injDay])
    check("CSV 칸이 엑셀 수식으로 읽히지 않는다", injOut.contains("2026-12-03,figma,\"'=HYPERLINK(1)\",\"'- Archive\",1.0")
          && injOut.contains("2026-12-03,ai,\"'@x\",\"\",1.0"))
    var nameDay = DayStats(date: "2026-12-04"); nameDay.active = 600; nameDay.files = ["+Plus": 300, "\tTab": 180, "Say \"hi\"": 120]
    let nameOut = ActivityLog.csv([nameDay])
    check("CSV: + 와 탭으로 시작하는 이름도 글자로, 다른 이름은 그대로", nameOut.contains("2026-12-04,figma,\"'+Plus\",\"\",5.0")
          && nameOut.contains("2026-12-04,figma,\"'\tTab\",\"\",3.0") && nameOut.contains("2026-12-04,figma,\"Say \"\"hi\"\"\",\"\",2.0"))
    var tabDay = DayStats(date: "2026-12-05"); tabDay.active = 900; tabDay.files = ["\tTab": 600, "A\tB": 300]
    tabDay.pages = ["\tTab\tP1": 600, "A\tB\tP2": 300]
    check("CSV: 파일 이름이 탭으로 시작하거나 탭이 들어 있어도 파일 칸이 맞고 페이지 시간을 두 번 세지 않는다", ActivityLog.csv([tabDay])
          == "date,kind,file,page,minutes\n2026-12-05,figma,\"'\tTab\",\"P1\",10.0\n2026-12-05,figma,\"A\tB\",\"P2\",5.0\n")
    check("작업 기록: 다른 사용자가 화면을 쓰는 세션에서 켜지면 세지 않고 시작한다 (알 수 없으면 센다)",
          !ActivityLog.onConsole([kCGSessionOnConsoleKey: NSNumber(value: false)]) && ActivityLog.onConsole([kCGSessionOnConsoleKey: NSNumber(value: true)])
          && ActivityLog.onConsole([:]) && ActivityLog.onConsole(nil))
    // 작업 시간 창: 화면이 바뀌면 다시 맞춘다 (높은 화면 → 낮은 화면 → 다시 높은 화면)
    let summaryFixed = SummaryWindow.fixedSize, tallVisible = NSRect(x: 0, y: 0, width: 1512, height: 944), lowVisible = NSRect(x: 0, y: 25, width: 1280, height: 750)
    let summaryPlaced = NSRect(x: 400, y: 100, width: summaryFixed.width, height: summaryFixed.height)
    let summaryStay = SummaryWindow.fitted(summaryPlaced, in: tallVisible, scroller: 15)
    let summaryLow = SummaryWindow.fitted(summaryPlaced, in: lowVisible, scroller: 15)
    let summaryBack = SummaryWindow.fitted(summaryLow.frame, in: tallVisible, scroller: 15)
    check("작업 시간 창: 다 들어가는 화면에서는 고정 배치와 자리 그대로", !summaryStay.scroll && summaryStay.frame == summaryPlaced)
    check("작업 시간 창: 낮은 화면으로 가면 보이는 높이에 맞춰 스크롤로, 다시 높은 화면이면 고정 배치로 (늘 보이는 곳 안에)",
          summaryLow.scroll && summaryLow.frame.size == NSSize(width: summaryFixed.width + 15, height: lowVisible.height) && lowVisible.contains(summaryLow.frame)
          && summaryLow.frame.midX == summaryPlaced.midX && !summaryBack.scroll && summaryBack.frame.size == summaryFixed && tallVisible.contains(summaryBack.frame))
    check("집중 시간 몫: 10분이 안 된 구간은 0, 자정을 넘긴 구간은 아직 넣지 않은 만큼만", ActivityLog.focusShare(streak: 540, credited: 0) == 0
          && ActivityLog.focusShare(streak: 2400, credited: 0) == 2400 && ActivityLog.focusShare(streak: 2400, credited: 1800) == 600
          && ActivityLog.focusShare(streak: 840, credited: 300) == 540 && ActivityLog.focusShare(streak: 1800, credited: 1800) == 0)
    // 2026-12-14 는 월요일. 이 Mac의 시간대로 정오를 잡는다
    let gregorian = Calendar(identifier: .gregorian)
    func noon(_ y: Int, _ m: Int, _ d: Int) -> Date { gregorian.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
    let thisWeek = L("이번 주 작업", "This week"), lastWeek = L("지난주 작업", "Last week"), otherWeek = L("작업", "Work")
    let wed = noon(2026, 12, 16)
    check("작업 시간 제목은 보고 있는 주를 따른다", SummaryModel.heading(for: noon(2026, 12, 14), now: wed) == thisWeek
          && SummaryModel.heading(for: noon(2026, 12, 20), now: wed) == thisWeek && SummaryModel.heading(for: noon(2026, 12, 13), now: wed) == lastWeek
          && SummaryModel.heading(for: noon(2026, 12, 7), now: wed) == lastWeek && SummaryModel.heading(for: noon(2026, 12, 6), now: wed) == otherWeek
          && SummaryModel.heading(for: noon(2026, 12, 21), now: wed) == otherWeek)
    check("해를 넘기는 주도 이번 주", SummaryModel.heading(for: noon(2026, 12, 28), now: noon(2027, 1, 1)) == thisWeek
          && SummaryModel.heading(for: noon(2026, 12, 24), now: noon(2027, 1, 1)) == lastWeek)
    var bomDay = DayStats(date: "2026-11-21"); bomDay.ai = 1800; bomDay.aiApps = ["Claude": 1800]
    let csvFile = SummaryWindow.csvFile([bomDay])
    check("내보내는 CSV는 BOM으로 시작한다", Array(csvFile.utf8.prefix(3)) == [0xEF, 0xBB, 0xBF] && csvFile == "\u{FEFF}" + ActivityLog.csv([bomDay])
          && csvFile.dropFirst().hasPrefix("date,kind,file,page,minutes\n"))
    // 자정에 서머타임이 시작해 0시가 없는 날 (산티아고 2026-09-06, 카이로 2026-04-24)
    let savedTZ = NSTimeZone.default
    let summary = SummaryView(model: SummaryModel(), export: {}, erase: {})
    NSTimeZone.default = TimeZone(identifier: "America/Santiago")!
    let santiago = summary.weekday("2026-09-06")
    NSTimeZone.default = TimeZone(identifier: "Africa/Cairo")!
    let cairo = summary.weekday("2026-04-24")
    NSTimeZone.default = savedTZ
    check("0시가 없는 서머타임 날도 요일로 쓴다", santiago == L("일 6", "Sun 6") && cairo == L("금 24", "Fri 24")
          && summary.weekday("2026-12-14") == L("월 14", "Mon 14") && NSTimeZone.default == savedTZ)

    print("\n업데이트, AI 시간 (고친 것)")
    let folder = { (p: String) in Updater.updateFolder(of: URL(fileURLWithPath: p)) }
    check("받은 앱을 지울 때는 layerhover-update 폴더만", folder("/private/tmp/layerhover-update-A/Layerhover/Layerhover.app")?.path == "/private/tmp/layerhover-update-A"
          && folder("/private/tmp/layerhover-update-A/Layerhover.app")?.lastPathComponent == "layerhover-update-A"
          && folder("/Applications/Layerhover.app") == nil && folder("/") == nil)
    check("다시 받아도 똑같이 실패할 까닭만 하루를 기다린다", !UpdateFailure("unzip").lasting && UpdateFailure("signature does not match", lasting: true).lasting)
    // 정한 때가 이미 지났으면 첫 질의 전에 그만둔다 (브라우저에 묻지 않는다)
    check("AI 사이트 찾기: 정한 때가 지났으면 묻지 않고 그만둔다", AIFront.webURL(in: AXUIElementCreateApplication(getpid()), until: 0) == nil)

    print("\n동작 기록 (고친 것)")
    // ~/Library/Logs/Layerhover.log 에는 쓰지 않는다: log()가 쓰는 파일 설명자를 잠깐 임시 파일로 돌려 두었다가 되돌린다.
    // 잠금이 엉키면 멈추므로 log(), trace()는 다른 스레드에서 부르고 5초까지 기다린다. 그래도 끝나지 않으면 늦게 쓰는 줄도
    // 임시 파일로 가게 되돌리지 않는다 (그래서 이 묶음은 맨 끝에 둔다).
    let logDir = FileManager.default.temporaryDirectory.appendingPathComponent("layerhover-selftest-log-\(getpid())")
    try? FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
    let readOnlyPath = logDir.appendingPathComponent("readonly.log").path, capturePath = logDir.appendingPathComponent("capture.log").path
    FileManager.default.createFile(atPath: readOnlyPath, contents: nil)
    var survived = false, redirected = false, finished = false, lockFree = false
    if let fd = logFile?.fileDescriptor {
        let saved = dup(fd), readOnly = open(readOnlyPath, O_RDONLY), capture = open(capturePath, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        if saved >= 0, readOnly >= 0, capture >= 0, dup2(readOnly, fd) == fd {
            log("self-test: write error")   // 읽기 전용이라 쓰기가 실패한다. 예전 write(_:)는 여기서 예외를 던져 앱이 멈췄다
            survived = true
            if dup2(capture, fd) == fd {
                redirected = true
                let done = DispatchSemaphore(value: 0)
                Thread {
                    lastTrace = ("", 0)
                    trace("self-test: same"); trace("self-test: same"); trace("self-test: other")
                    log("self-test: \({ () -> String in log("self-test: inner"); return "outer" }())")
                    DispatchQueue.concurrentPerform(iterations: 64) { log("self-test: thread \($0)") }
                    done.signal()
                }.start()
                finished = done.wait(timeout: .now() + 5) == .success
                lockFree = finished && logLock.try()
                if lockFree { logLock.unlock() }
            }
        }
        if saved >= 0 && (!redirected || finished) { dup2(saved, fd) }
        for d in [saved, readOnly, capture] where d >= 0 { close(d) }
    }
    // 줄마다 "시각 self-test: 내용" 이다. 내용만 꺼낸다
    let logged = ((try? String(contentsOfFile: capturePath, encoding: .utf8)) ?? "").split(separator: "\n")
        .map { $0.components(separatedBy: " self-test: ").dropFirst().first ?? "" }
    try? FileManager.default.removeItem(at: logDir)
    check("기록: 파일에 쓰지 못해도 앱이 멈추지 않는다", survived)
    check("기록: 같은 trace 는 0.5초 안에 한 번만, 다른 줄은 바로 남긴다", Array(logged.prefix(2)) == ["same", "other"] && lastTrace.0 == "self-test: other")
    check("기록: log() 안에서 log()를 불러도 멈추지 않고, 안쪽 줄이 먼저, 끝나면 잠금이 풀린다", finished && lockFree
          && Array(logged.dropFirst(2).prefix(2)) == ["inner", "outer"])
    check("기록: 여러 스레드가 함께 남겨도 줄이 빠지거나 섞이지 않는다", finished && logged.count == 68
          && Set(logged.dropFirst(4)) == Set((0..<64).map { "thread \($0)" }))
}
