// 자동 시험: `Layerhover --self-test` 로 돌린다 (화면과 권한이 필요 없다).
// 메뉴 막대 아이콘의 상태 판단(MarkRules)과 장면 읽기(MarkLibrary)를 기획안의 인수 기준에 맞춰 확인한다.

import AppKit

func runSelfTests() -> Bool {
    var passed = 0, failed = 0
    func check(_ name: String, _ ok: Bool) {
        if ok { passed += 1 } else { failed += 1; print("  실패: \(name)") }
    }
    typealias In = MarkRules.Inputs
    func base(_ sel: String = "incense", _ a: MarkRules.AssetState = .complete, _ d: MarkRules.AssetState = .complete) -> In {
        In(selected: sel, selectedAsset: a, defaultAsset: d)
    }

    print("상태 판단")
    check("동작 중이면 움직인다 (FR-007)", MarkRules.decide(base()) == .animate("incense"))
    var i = base(); i.animateSetting = false
    check("움직임을 끄면 장면 00 (FR-008)", MarkRules.decide(i) == .still("incense", dimmed: false))
    i = base(); i.reduceMotion = true
    check("동작 줄이기면 장면 00 (FR-009)", MarkRules.decide(i) == .still("incense", dimmed: false))
    i = base(); i.lowPower = true
    check("저전력 모드면 장면 00 (FR-010)", MarkRules.decide(i) == .still("incense", dimmed: false))
    i = base(); i.screenAwake = false
    check("화면이 꺼지면 넘기지 않는다 (FR-011)", MarkRules.decide(i) == .still("incense", dimmed: false))
    i = base(); i.paused = true
    check("일시 정지면 흐린 장면 00 (FR-012)", MarkRules.decide(i) == .still("incense", dimmed: true))
    i = base(); i.paused = true; i.animateSetting = false; i.reduceMotion = true
    check("일시 정지가 다른 멈춤 조건보다 먼저다", MarkRules.decide(i) == .still("incense", dimmed: true))
    i = base(); i.trusted = false
    check("권한이 없으면 흐린 장면 00 (FR-013)", MarkRules.decide(i) == .still("incense", dimmed: true))
    i = base(); i.trusted = false; i.selectedAsset = .missing
    check("권한이 없어도 못 읽는 아이콘은 기본 아이콘으로", MarkRules.decide(i) == .still("buddha", dimmed: true))
    check("고른 아이콘을 못 읽으면 기본 아이콘 (FR-015)", MarkRules.decide(base("incense", .missing, .complete)) == .animate("buddha"))
    check("기본 아이콘도 못 읽으면 대체 그림 (FR-016)", MarkRules.decide(base("incense", .missing, .missing)) == .fallback)
    check("일부 장면만 있으면 장면 00으로 멈춘다 (FR-017)", MarkRules.decide(base("cat", .stillOnly, .complete)) == .still("cat", dimmed: false))
    check("기본 아이콘이 일부만 있어도 장면 00", MarkRules.decide(base("incense", .missing, .stillOnly)) == .still("buddha", dimmed: false))
    // 모든 조합에서: 움직이는 것은 조건이 모두 맞을 때뿐이다
    var combos = 0, wrong = 0
    for bits in 0..<128 {
        var x = base()
        x.animateSetting = bits & 1 != 0; x.trusted = bits & 2 != 0; x.paused = bits & 4 != 0
        x.reduceMotion = bits & 8 != 0; x.lowPower = bits & 16 != 0; x.screenAwake = bits & 32 != 0
        x.selectedAsset = bits & 64 != 0 ? .complete : .stillOnly
        let should = x.animateSetting && x.trusted && !x.paused && !x.reduceMotion && !x.lowPower && x.screenAwake && x.selectedAsset == .complete
        let does: Bool = { if case .animate = MarkRules.decide(x) { return true }; return false }()
        combos += 1; if should != does { wrong += 1 }
    }
    check("128가지 조합에서 움직임 조건이 맞다 (틀림 \(wrong)/\(combos))", wrong == 0)

    print("장면 읽기")
    let lib = MarkLibrary.shared
    let expected = ["buddha", "wave", "surf", "fishing", "tree", "magnolia", "lotus", "pagoda", "incense", "crane", "cat", "leaf", "furin", "peek"]
    check("목록이 14개이고 순서가 기획안과 같다, 날씨는 고르기 칸에 없다 (FR-004)", lib.marks.map(\.id) == expected)
    for w in ["wx-clear", "wx-night", "wx-partly", "wx-cloudy", "wx-rain", "wx-snow", "wx-storm", "wx-fog"] {
        lib.weatherMark = w
        if case .complete(let f) = lib.asset(MarkLibrary.weatherID) { check("날씨 \(w): 장면 \(f.count)장", f.count == 48) }
        else { check("날씨 \(w): 장면을 읽는다", false) }
    }
    lib.weatherMark = "wx-partly"
    for (code, day, want) in [(0, true, "wx-clear"), (0, false, "wx-night"), (2, true, "wx-partly"), (3, true, "wx-cloudy"),
                              (45, true, "wx-fog"), (61, true, "wx-rain"), (81, false, "wx-rain"), (73, true, "wx-snow"), (95, true, "wx-storm")] {
        check("날씨 코드 \(code)\(day ? "" : " 밤") → \(want)", WeatherService.markID(code: code, isDay: day) == want)
    }
    for (code, day, want) in [(113, true, "wx-clear"), (113, false, "wx-night"), (116, true, "wx-partly"), (122, true, "wx-cloudy"),
                              (248, true, "wx-fog"), (296, true, "wx-rain"), (338, true, "wx-snow"), (389, true, "wx-storm")] {
        check("wttr 코드 \(code)\(day ? "" : " 밤") → \(want)", WeatherService.wwoMarkID(code: code, isDay: day) == want)
    }
    check("초당 8장면", lib.fps == 8)
    check("패널 한 줄: 쉬는 중, 오래 집중, 시간 표기", {
        let rest = Cheer.line(trusted: true, awake: false, figmaRunning: true, logging: true, active: 0, streak: 0, hour: 10)
        let long = Cheer.line(trusted: true, awake: true, figmaRunning: true, logging: true, active: 9000, streak: 5600, hour: 15)
        return rest != long && long.contains(Cheer.duration(5600)) && Cheer.duration(3900) == L("1시간 5분", "1 hr 5 min")
    }())
    check("업데이트 버전 비교", Updater.isNewer("1.6.1", than: "1.6.0") && Updater.isNewer("1.10", than: "1.9.9")
          && !Updater.isNewer("1.6.0", than: "1.6.0") && !Updater.isNewer("1.5.9", than: "1.6"))
    check("업데이트: 태그에서 버전 읽기", Updater.version(fromTag: "v1.9.0") == "1.9.0" && Updater.version(fromTag: "1.10") == "1.10"
          && Updater.version(fromTag: "latest") == nil && Updater.version(fromTag: "v") == nil && Updater.version(fromTag: "v1.9-beta") == nil)
    check("업데이트: 릴리스 페이지 주소 → 버전과 zip 주소", {
        guard let r = Updater.releaseFromTagPage(URL(string: "https://github.com/kjh13242/layerhover/releases/tag/v1.9.0")!) else { return false }
        return r.version == "1.9.0" && r.url.absoluteString == "https://github.com/kjh13242/layerhover/releases/download/v1.9.0/Layerhover.zip"
            && Updater.releaseFromTagPage(URL(string: "https://github.com/kjh13242/layerhover/releases")!) == nil
    }())
    check("업데이트: 버전 뒤 조사", Updater.ro("1.9.0") == "으로" && Updater.ro("1.9.1") == "로" && Updater.ro("1.9.2") == "로"
          && Updater.ro("1.9.3") == "으로" && Updater.iGa("1.9.0") == "이" && Updater.iGa("1.9.2") == "가" && Updater.iGa("1.9.7") == "이")
    check("이름이 한국어, 영어 모두 있다 (NFR-008)", lib.marks.allSatisfy { !$0.ko.isEmpty && !$0.en.isEmpty })
    var bytes = 0
    for m in lib.marks {
        if case .complete(let frames) = lib.asset(m.id) {
            check("\(m.id): 장면 \(m.frames)장", frames.count == m.frames)
            check("\(m.id): 18pt 템플릿, 1배, 2배 (NFR-004)", frames.allSatisfy { $0.isTemplate && $0.size == NSSize(width: 18, height: 18) && $0.representations.count == 2 })
            bytes = max(bytes, frames.count * (18 * 18 + 36 * 36) * 4)
        } else { check("\(m.id): 모든 장면을 읽는다", false) }
    }
    check("한 아이콘의 장면 메모리 4MB 이하 (NFR-002): \(bytes / 1024)KB", bytes <= 4 * 1024 * 1024)
    check("모르는 ID는 없다고 답한다 (FR-003)", !lib.contains("layers") && !lib.contains("moon") && lib.contains("buddha"))
    if let dir = lib.directory {
        let size = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
            .reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        check("장면 파일 전체 2MB 이하 (NFR-003): \(size / 1024)KB", size > 0 && size <= 2 * 1024 * 1024)

        // 파일 오류: 임시 폴더에 복사해 일부를 망가뜨린다
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("layerhover-selftest-\(getpid())")
        defer { try? fm.removeItem(at: tmp) }
        func fresh() -> URL { try? fm.removeItem(at: tmp); try? fm.copyItem(at: dir, to: tmp); return tmp }

        var d = fresh()
        try? fm.removeItem(at: d.appendingPathComponent("incense.png"))
        var broken = MarkLibrary(directory: d)
        check("장면 파일이 없으면 missing (FR-015)", broken.asset("incense").state == .missing && broken.asset("buddha").state == .complete)

        d = fresh()
        // cat 의 1배 이미지를 12장면 길이로 자른다
        if let src = CGImageSourceCreateWithURL(d.appendingPathComponent("cat.png") as CFURL, nil),
           let img = CGImageSourceCreateImageAtIndex(src, 0, nil), let cut = img.cropping(to: CGRect(x: 0, y: 0, width: 12 * 18, height: 18)) {
            try? NSBitmapImageRep(cgImage: cut).representation(using: .png, properties: [:])?.write(to: d.appendingPathComponent("cat.png"))
        }
        broken = MarkLibrary(directory: d)
        check("장면이 모자라면 stillOnly (FR-017)", broken.asset("cat").state == .stillOnly && broken.asset("cat").still != nil)

        d = fresh()
        try? fm.removeItem(at: d.appendingPathComponent("leaf@2x.png"))
        broken = MarkLibrary(directory: d)
        check("2배 이미지만 없으면 1배로 움직인다", broken.asset("leaf").state == .complete)

        d = fresh()
        try? "{ broken".write(to: d.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        broken = MarkLibrary(directory: d)
        check("목록이 깨지면 비어 있다 (FR-016)", !broken.isLoaded && broken.asset("buddha").state == .missing)

        broken = MarkLibrary(directory: tmp.appendingPathComponent("nope"))
        check("폴더가 없으면 비어 있다 (FR-016)", !broken.isLoaded)
        check("대체 그림이 있다", MarkLibrary.fallbackImage.isTemplate && broken.still("buddha") === MarkLibrary.fallbackImage)
    } else { check("장면 폴더를 찾는다", false) }

    print("\n움직이는 그림 (Core Animation 으로 옮긴 환영 창, 속도 미리보기)")
    let mid = EdgeDemo.pose(0.5), begin = EdgeDemo.pose(0)
    check("환영 그림: 한가운데에서는 패널이 다 나오고 포인터가 왼쪽 끝에 있다",
          mid.panelX == 8 && mid.pointer == CGPoint(x: 8, y: 84) && abs(mid.glow - 0.9) < 1e-9)
    check("환영 그림: 처음에는 패널이 숨어 있고 끝선이 꺼져 있다", begin.panelX == -122 && begin.glow == 0)
    let glowKeys = LoopLayerView.samples(period: EdgeDemo.period) { NSNumber(value: EdgeDemo.pose($0 / EdgeDemo.period).glow) }
    check("키프레임: 초당 240개, 한 바퀴의 처음과 끝을 모두 넣는다",
          glowKeys.count == 1009 && (glowKeys.first as? NSNumber)?.doubleValue == 0 && (glowKeys.last as? NSNumber)?.doubleValue == 0)
    let normal = SpeedPreview.Timing(reveal: 1, collapse: 1), opened = SpeedPreview.pose(normal.opened, normal)
    check("속도 미리보기: 멈춘 장면은 패널이 막 다 나온 때", opened.open == 1 && opened.px <= 0)
    check("속도 미리보기: '느긋하게'의 한 바퀴는 4.8초", abs(SpeedPreview.Timing(reveal: 2, collapse: 2).total - 4.8) < 1e-9)

    print("\nFigma를 읽는 빠르기")
    typealias P = ReadPace
    check("방금 눌렀으면 바쁘게 읽는다", P.choose(structuralAge: 0.5, anyAge: 0.1, inTransition: false) == .busy)
    check("누른 지 2초가 지나고 마우스만 움직이면 조용히", P.choose(structuralAge: 2.5, anyAge: 0.01, inTransition: false) == .calm)
    check("입력이 없어도 진행 중인 일이 있으면 바쁘게", P.choose(structuralAge: 500, anyAge: 500, inTransition: true) == .busy)
    check("30초 넘게 아무 입력이 없으면 자리를 비운 것", P.choose(structuralAge: 100, anyAge: 31, inTransition: false) == .away)
    check("잠깐 쉬는 것은 자리를 비운 것이 아니다", P.choose(structuralAge: 100, anyAge: 10, inTransition: false) == .calm)
    check("바쁠 때의 간격은 예전과 같다",
          P.busy.refresh == 0.7 && P.busy.frames == 0.11 && P.busy.address == 0.2 && P.busy.watch == 0.5
          && P.busy.layout == 3 && P.busy.rows == 6)
    let gaps: [(P) -> TimeInterval] = [{ $0.refresh }, { $0.frames }, { $0.address }, { $0.watch }, { $0.layout }, { $0.rows }]
    check("조용할수록 덜 읽는다", gaps.allSatisfy { $0(.busy) < $0(.calm) && $0(.calm) < $0(.away) })
    check("조용할 때도 키 입력은 0.1초 안에 알아챈다", P.calm.tick <= 0.1 && P.busy.tick <= 0.1)
    check("확인 주기: 포인터를 볼 때 0.04초, 그 밖에는 0.1초, 자리를 비우면 0.5초",
          Engine.quickTick == 0.04 && P.busy.tick == 0.1 && P.calm.tick == 0.1 && P.away.tick == 0.5)
    // 0.04초 확인은 마우스가 감시하는 끝 가까이에서 움직일 때만 켠다 (그 밖에서는 끝으로 달려가는 속도를 잴 일이 없다)
    typealias W = EdgeWatch
    check("끝에서 먼 곳의 움직임은 깨우지 않는다", !W.verdict(x: 1500, edges: [0], armed: true, anywhere: false).wake)
    check("끝에서 400pt 안의 움직임은 깨운다", W.verdict(x: 400, edges: [0], armed: true, anywhere: false).wake
          && W.verdict(x: 2700, edges: [0, 3008], armed: true, anywhere: false).wake)
    check("자리를 비운 동안에는 어디서 움직이든 깨운다", W.verdict(x: 1500, edges: [0], armed: true, anywhere: true).wake)
    check("깨워 달라고 해 두지 않았으면 깨우지 않는다", !W.verdict(x: 100, edges: [0], armed: false, anywhere: true).wake)
    check("끝에 닿은 것(±9pt)은 따로 알린다", W.verdict(x: 6, edges: [0], armed: false, anywhere: false).near
          && !W.verdict(x: 12, edges: [0], armed: false, anywhere: false).near)
    // 엔진이 빠르기를 고르는 데 쓰는 입력: 누르기, 끌기, 키만 (움직임, 스크롤은 구조를 바꾸지 않는다)
    check("마우스 이동과 스크롤은 구조 입력이 아니다",
          !Engine.structuralInputs.contains(.mouseMoved) && !Engine.structuralInputs.contains(.scrollWheel)
          && Engine.structuralInputs.contains(.leftMouseDown) && Engine.structuralInputs.contains(.keyDown))
    // 누르기, 키 없이 Layerhover가 스스로 패널을 접은 뒤: 접힌 것을 바로 알아채야 페이지 버튼이 제때 돌아온다
    let folding = Pane(element: AXUIElementCreateSystemWide(), frame: .zero, now: 0)
    folding.defaultDone = true; folding.mode = .expanded
    check("가만히 있는 화면은 진행 중이 아니다", !folding.inTransition(100) && !folding.needsQuickTick(100))
    folding.collapseUntil = 101
    check("접기를 누른 뒤 1초 동안은 매 확인마다 본다", folding.inTransition(100.5) && folding.needsQuickTick(100.5))
    check("1초가 지나면 조용한 빠르기로 돌아간다", !folding.inTransition(101.5) && !folding.needsQuickTick(101.5))
    let fresh = Pane(element: AXUIElementCreateSystemWide(), frame: .zero, now: 0)
    check("처음 본 화면은 기본 상태를 맞출 때까지 0.04초로 본다", fresh.needsQuickTick(100) && fresh.inTransition(100))
    // 펼치기를 포기한 뒤 Figma가 늦게 펼친 경우: 사용자가 펼친 것으로 보면 다시 접지 않아 펼친 채 고정된다
    let pill = CGRect(x: 12, y: 89, width: 182, height: 48)
    check("포기한 뒤 늦게 펼쳐지면 Layerhover가 이어받는다", !Engine.expandedByUser(pointer: CGPoint(x: 900, y: 500), filePill: pill, clickAge: 30, keyAge: 30))
    check("펼치기 단추 칸을 방금 눌렀으면 사용자가 펼친 것", Engine.expandedByUser(pointer: CGPoint(x: 40, y: 110), filePill: pill, clickAge: 0.2, keyAge: 30))
    check("커서가 단추 칸 위에 있어도 누르지 않았으면 이어받는다", !Engine.expandedByUser(pointer: CGPoint(x: 40, y: 110), filePill: pill, clickAge: 30, keyAge: 30))
    check("Figma를 앞으로 가져오며 누른 다른 곳은 사용자가 펼친 것이 아니다", !Engine.expandedByUser(pointer: CGPoint(x: 900, y: 500), filePill: pill, clickAge: 0.2, keyAge: 30))
    check("방금 Figma에 키를 쳤으면 사용자가 펼친 것 (단축키)",
          Engine.expandedByUser(pointer: CGPoint(x: 900, y: 500), filePill: pill, clickAge: 30, keyAge: Engine.keyAgeInFigma(0.3, frontFor: 60)))
    check("⌘Tab 처럼 Figma로 오면서 친 키는 Figma에 친 키가 아니다", Engine.keyAgeInFigma(0.5, frontFor: 0.3) == .infinity
          && !Engine.expandedByUser(pointer: CGPoint(x: 900, y: 500), filePill: pill, clickAge: 30, keyAge: Engine.keyAgeInFigma(0.5, frontFor: 0.3)))
    check("포기하기 전에는 이어받을 일이 없다", fresh.lateExpandUntil == 0)
    // 자리를 비웠다 돌아오면 펼쳐 두고 간 패널을 접고 시작한다
    check("5분 넘게 비웠다 돌아오면 다시 시작으로 본다", Engine.isBack(lastWork: 100, now: 100 + Engine.awayGap + 1))
    check("잠깐 다른 앱에 다녀온 것은 다시 시작이 아니다", !Engine.isBack(lastWork: 100, now: 160) && !Engine.isBack(lastWork: 100, now: 100 + Engine.awayGap - 1))

    check("선택 개수를 설명에서 읽는다", FigmaReader.selectedCount("Figma Design, 1 item selected") == 1
          && FigmaReader.selectedCount("Figma Design, 12 items selected") == 12 && FigmaReader.selectedCount("Figma Design") == 0)
    let notes = "## 1.9.6\n- 한국어 항목\n- English item\n* 무시\n-  \n"
    check("새로워진 점은 언어별로 고른다", WhatsNew.items(fromBody: notes, korean: true) == ["한국어 항목"]
          && WhatsNew.items(fromBody: notes, korean: false) == ["English item"]
          && WhatsNew.items(fromBody: "- only English", korean: true) == ["only English"])
    check("AI 사이트는 주소로 안다", AIFront.site(host: "claude.ai") == "Claude" && AIFront.site(host: "www.chatgpt.com") == "ChatGPT"
          && AIFront.site(host: "gemini.google.com") == "Gemini" && AIFront.site(host: "figma.com") == nil
          && AIFront.site(host: "notclaude.ai") == nil && AIFront.site(host: nil) == nil)
    check("AI 사이트는 창 제목으로도 안다", AIFront.name(forTitle: "로고 시안 - Claude") == "Claude" && AIFront.name(forTitle: "Gemini") == "Gemini"
          && AIFront.name(forTitle: "Claude Monet - Wikipedia") == nil && AIFront.name(forTitle: "") == nil)
    check("AI 앱은 번들 ID로 안다", AIFront.apps["com.anthropic.claudefordesktop"] == "Claude" && AIFront.apps["com.openai.chat"] == "ChatGPT")
    let oldDay = #"{"date":"2026-11-20","active":3600,"focus":1200,"longestFocus":900,"files":{"A":3600},"pages":{},"edgeSwitches":2,"manualSwitches":1,"reveals":3,"paletteOpens":0,"leaves":4}"#
    let decoded = try? JSONDecoder().decode(DayStats.self, from: Data(oldDay.utf8))
    check("AI 시간이 없던 예전 기록도 읽힌다", decoded?.active == 3600 && decoded?.leaves == 4 && decoded?.ai == 0 && decoded?.aiApps.isEmpty == true)
    var aiDay = DayStats(date: "2026-11-21"); aiDay.ai = 1800; aiDay.aiApps = ["Claude": 1800]
    let round = (try? JSONEncoder().encode(aiDay)).flatMap { try? JSONDecoder().decode(DayStats.self, from: $0) }
    check("AI 시간은 저장했다 다시 읽힌다", round?.ai == 1800 && round?.aiApps["Claude"] == 1800)
    check("CSV에 AI 시간이 앱별로 들어간다", ActivityLog.csv([aiDay]).contains("2026-11-21,ai,\"Claude\",\"\",30.0"))
    check("AI 칸 아래에는 많이 쓴 앱 둘만", SummaryView.aiNote(["Claude": 7200, "ChatGPT": 1200, "Gemini": 600, "Grok": 30])
          == L("Claude 2시간, ChatGPT 20분", "Claude 2 h, ChatGPT 20 min") && SummaryView.aiNote([:]) == nil)

    print("Chrome 북마크바")
    // 창 위 30, 주소창 줄 아래 끝 116, 펼치면 바 아래 끝 150. 바 아래 3pt까지는 아직 바
    let cbHidden = ChromeBar.Geometry(window: CGRect(x: 0, y: 30, width: 1500, height: 1000), toolbarBottom: 116, barBottom: nil, onNewTab: false)
    var cbShown = cbHidden; cbShown.barBottom = 150
    func cz(_ x: CGFloat, _ y: CGFloat, _ g: ChromeBar.Geometry) -> ChromeBar.Zone { ChromeBar.zone(CGPoint(x: x, y: y), g, margin: 3) }
    check("탭 줄과 주소창 줄은 위쪽", cz(300, 40, cbHidden) == .top && cz(300, 100, cbHidden) == .top)
    check("접혀 있으면 주소창 바로 아래부터 페이지", cz(300, 117, cbHidden) == .page)
    check("펼친 바 위와 그 아래 3pt 안은 바", cz(300, 120, cbShown) == .bar && cz(300, 152, cbShown) == .bar)
    check("바 아래 3pt를 넘으면 페이지", cz(300, 154, cbShown) == .page)
    check("메뉴 막대, 창 옆과 아래는 창 밖", cz(300, 10, cbShown) == .outside && cz(1600, 60, cbShown) == .outside && cz(300, 1040, cbShown) == .outside)
    var cd = ChromeBar.Decider()
    func cs(_ zn: ChromeBar.Zone, _ t: TimeInterval, speed: CGFloat = 0, shown sh: Bool = false, ours o: Bool = false, buttons b: Bool = false) -> ChromeBar.Action {
        cd.step(zn, now: t, speed: speed, shown: sh, ours: o, buttons: b)
    }
    check("위쪽에서 느려지면 바로 펼친다", cs(.top, 0, speed: 100) == .none && cs(.top, 0.016, speed: 100) == .show)
    cd.reset()
    check("빠르게 스쳐 지나가면 펼치지 않는다", cs(.top, 1, speed: 1500) == .none && cs(.top, 1.05, speed: 1500) == .none
          && cs(.outside, 1.07) == .none && cs(.page, 1.2) == .none)
    cd.reset()
    check("빠르게 와서 멈추면 바로 펼친다", cs(.top, 2, speed: 1500) == .none && cs(.top, 2.02, speed: 200) == .show)
    cd.reset(); _ = cs(.top, 3, speed: 1500)
    check("빠르게 움직여도 0.12초 머물면 펼친다", cs(.top, 3.1, speed: 1200) == .none && cs(.top, 3.121, speed: 1200) == .show)
    cd.reset(); _ = cs(.top, 4, buttons: true)
    check("버튼을 누르는 동안은 펼치지 않고, 놓으면 펼친다", cs(.top, 4.3, buttons: true) == .none && cs(.top, 4.31) == .show)
    cd.reset()
    check("페이지로 내려가면 0.3초 기다렸다 접는다", cs(.page, 5, shown: true, ours: true) == .none
          && cs(.page, 5.29, shown: true, ours: true) == .none && cs(.page, 5.301, shown: true, ours: true) == .hide)
    cd.reset(); _ = cs(.page, 6, shown: true, ours: true)
    check("그 안에 바로 돌아오면 그대로 두고, 다시 내려가면 처음부터 잰다", cs(.bar, 6.2, shown: true, ours: true) == .none
          && cs(.page, 6.25, shown: true, ours: true) == .none && cs(.page, 6.5, shown: true, ours: true) == .none
          && cs(.page, 6.551, shown: true, ours: true) == .hide)
    cd.reset(); _ = cs(.page, 7, shown: true, ours: true)
    check("주소창 줄로 돌아와도 처음부터 잰다", cs(.top, 7.1, shown: true, ours: true) == .none
          && cs(.page, 7.2, shown: true, ours: true) == .none && cs(.page, 7.45, shown: true, ours: true) == .none)
    cd.reset(); _ = cs(.page, 8, shown: true, ours: true)
    check("창 밖으로 나가면 기다리기를 멈춘다", cs(.outside, 8.1, shown: true, ours: true) == .none
          && cs(.outside, 9, shown: true, ours: true) == .none && cs(.page, 9.1, shown: true, ours: true) == .none)
    cd.reset()
    check("직접 켠 바(⇧⌘B)는 접지 않는다", cs(.page, 10, shown: true) == .none && cs(.page, 11, shown: true) == .none)
    cd.reset(); _ = cs(.page, 12, shown: true, ours: true)
    check("버튼을 누르는 동안은 접지 않고, 놓으면 접는다", cs(.page, 12.5, shown: true, ours: true, buttons: true) == .none
          && cs(.page, 12.6, shown: true, ours: true) == .hide)
    cd.reset()
    check("펼친 채 위쪽이나 창 밖은 할 일 없음", cs(.top, 13, shown: true, ours: true) == .none && cs(.outside, 13.5, shown: true, ours: true) == .none)
    var cdInstant = ChromeBar.Decider(); (cdInstant.minDwell, cdInstant.maxDwell, cdInstant.hoverSpeed) = ChromeBar.ShowSpeed.instant.values
    check("펼치기 전 바로: 빨라도 닿자마자", cdInstant.step(.top, now: 0, speed: 3000, shown: false, ours: false, buttons: false) == .show)
    var cdLong = ChromeBar.Decider(); (cdLong.minDwell, cdLong.maxDwell, cdLong.hoverSpeed) = ChromeBar.ShowSpeed.relaxed.values
    check("펼치기 전 길게: 멈춰 있어도 0.4초", cdLong.step(.top, now: 0, speed: 0, shown: false, ours: false, buttons: false) == .none
          && cdLong.step(.top, now: 0.3, speed: 0, shown: false, ours: false, buttons: false) == .none
          && cdLong.step(.top, now: 0.4, speed: 0, shown: false, ours: false, buttons: false) == .show)
    check("접기 전은 0.04초, 0.3초, 0.8초", ChromeBar.HideSpeed.allCases.map(\.delay) == [0.04, 0.3, 0.8])
    check("기본은 펼치기 전, 접기 전 모두 짧게", ChromeBar.Decider().hideDelay == ChromeBar.HideSpeed.quick.delay
          && ChromeBar.Decider().maxDwell == ChromeBar.ShowSpeed.quick.values.1 && ChromeBar.Decider().hoverSpeed == ChromeBar.ShowSpeed.quick.values.2)

    print(failed == 0 ? "\n자동 시험 \(passed)개 모두 통과" : "\n자동 시험 실패 \(failed)개 (통과 \(passed)개)")
    return failed == 0
}
