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
    do {
        let shape = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in NSColor.black.setFill(); NSRect(x: 4, y: 4, width: 10, height: 10).fill(); return true }
        shape.isTemplate = true
        let blue = MarkPlayer.painted(shape, MarkPlayer.activeTint)
        let bits = blue.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))
        let mid = bits.flatMap { $0.colorAt(x: $0.pixelsWide / 2, y: $0.pixelsHigh / 2)?.usingColorSpace(.sRGB) }, corner = bits?.colorAt(x: 0, y: 0)
        check("잠자기 막기 색: 그림 모양만 칠하고 바탕은 비워 둔다, 색이 없으면 원본 그대로",
              !blue.isTemplate && (mid?.blueComponent ?? 0) > 0.9 && (mid?.redComponent ?? 1) < 0.3 && (corner?.alphaComponent ?? 1) < 0.01
              && MarkPlayer.painted(shape, nil) === shape)
        let b = NSStatusBarButton(frame: NSRect(x: 0, y: 0, width: 60, height: 24)), pl = MarkPlayer(library: .shared, button: b)
        pl.tint = MarkPlayer.activeTint
        pl.update(MarkRules.Inputs(selected: MarkLibrary.defaultID, selectedAsset: .complete, defaultAsset: .complete, reduceMotion: true))
        let onStill = b.image
        pl.tint = nil
        let offStill = b.image
        pl.tint = MarkPlayer.activeTint
        check("잠자기 막기 색: 버튼 자체에는 색을 주지 않고 (온도 글자가 메뉴 막대 색을 따르게) 멈춘 그림만 켜고 끌 때 바꾼다",
              b.contentTintColor == nil && onStill?.isTemplate == false && offStill?.isTemplate == true && b.image?.isTemplate == false)
    }
    check("테스트 버전: 숫자 넷, 그 사용 버전보다 새것이고 다음 사용 버전보다 낮다", Updater.isTestVersion("1.9.12.1") && !Updater.isTestVersion("1.9.12")
          && Updater.isNewer("1.9.12.1", than: "1.9.12") && Updater.isNewer("1.9.13", than: "1.9.12.9") && Updater.version(fromTag: "v1.9.12.1") == "1.9.12.1")
    check("갈래: 테스트 버전은 테스트, 직접 설치한 사용 버전은 사용, 업데이트가 받은 사용 버전과 다시 켜짐은 그대로",
          Updater.testChannel(was: false, current: "1.9.12.1", versionChanged: true, selfUpdated: false)
          && !Updater.testChannel(was: true, current: "1.9.13", versionChanged: true, selfUpdated: false)
          && Updater.testChannel(was: true, current: "1.9.13", versionChanged: true, selfUpdated: true)
          && Updater.testChannel(was: true, current: "1.9.13", versionChanged: false, selfUpdated: false)
          && !Updater.testChannel(was: false, current: "1.9.13", versionChanged: true, selfUpdated: true))
    let rel = { (tag: String, pre: Bool, zip: Bool, body: String) -> [String: Any] in
        ["tag_name": tag, "prerelease": pre, "draft": false, "body": body,
         "assets": zip ? [["name": "Layerhover.zip", "browser_download_url": "https://example.com/\(tag)/Layerhover.zip"]] : []] }
    let feed = [rel("v1.9.12.2", true, false, "- b2"), rel("v1.9.12.1", true, true, "- b1"), rel("v1.9.12", false, true, "- c"),
                rel("v1.9.11", false, true, "- b"), rel("v1.9.10", false, true, "- a")]
    check("테스트 갈래: 목록에서 zip이 있는 가장 새 버전 (프리릴리스 포함)", Updater.newest(fromList: feed)?.version == "1.9.12.1"
          && Updater.newest(fromList: [rel("v1.9.12.3", false, false, "")]) == nil)
    check("새로워진 점: 건너뛴 사용 버전 노트를 새것부터 모으고 테스트 버전은 뺀다",
          WhatsNew.collect(fromList: feed, after: "1.9.10", upTo: "1.9.12") == "- c\n- b"
          && WhatsNew.collect(fromList: feed, after: "1.9.11", upTo: "1.9.12") == "- c"
          && WhatsNew.collect(fromList: feed, after: "1.9.12", upTo: "1.9.12") == "")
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
    // 창 위 30, 탭 줄 30~70, 주소창 줄 70~116, 펼치면 바 아래 끝 150. 바 아래 3pt까지는 아직 바
    let cbHidden = ChromeBar.Geometry(window: CGRect(x: 0, y: 30, width: 1500, height: 1000), toolbarTop: 70, toolbarBottom: 116,
                                      barBottom: nil, onNewTab: false)
    var cbShown = cbHidden; cbShown.barBottom = 150
    func cz(_ x: CGFloat, _ y: CGFloat, _ g: ChromeBar.Geometry) -> ChromeBar.Zone { ChromeBar.zone(CGPoint(x: x, y: y), g, margin: 3) }
    check("탭 줄과 주소창 줄을 나누고, 주소창 줄 위 끝 10pt는 탭 줄로 본다", cz(300, 40, cbHidden) == .tabs && cz(300, 69, cbHidden) == .tabs
          && cz(300, 79, cbHidden) == .tabs && cz(300, 80, cbHidden) == .top && cz(300, 115, cbHidden) == .top)
    check("접혀 있으면 주소창 바로 아래부터 페이지", cz(300, 117, cbHidden) == .page)
    check("펼친 바 위와 그 아래 3pt 안은 바", cz(300, 120, cbShown) == .bar && cz(300, 152, cbShown) == .bar)
    check("바 아래 3pt를 넘으면 페이지", cz(300, 154, cbShown) == .page)
    check("창 바로 위 60pt(메뉴 막대)는 창 위, 그보다 멀면 창 밖", cz(300, 10, cbShown) == .above && cz(300, -29, cbShown) == .above
          && cz(300, -31, cbShown) == .outside)
    check("창 옆과 아래는 창 밖", cz(1600, 60, cbShown) == .outside && cz(-10, 100, cbShown) == .outside
          && cz(300, 1040, cbShown) == .outside && cz(1600, 10, cbShown) == .outside)
    var cd = ChromeBar.Decider()
    func cs(_ zn: ChromeBar.Zone, _ t: TimeInterval, at p: CGPoint = CGPoint(x: 300, y: 95), rise: CGFloat = 0, shown sh: Bool = false,
            hideable hd: Bool = false, buttons b: Bool = false) -> ChromeBar.Action {
        cd.step(zn, at: p, now: t, rise: rise, shown: sh, hideable: hd, buttons: b)
    }
    typealias CPt = (t: TimeInterval, x: CGFloat, y: CGFloat)
    /// from에서 to까지 dur초 동안 곧게 (0.008초마다)
    func cline(_ t0: TimeInterval, _ from: CGPoint, _ to: CGPoint, _ dur: TimeInterval) -> [CPt] {
        let n = max(1, Int((dur / 0.008).rounded()))
        return (1...n).map { i in
            let k = CGFloat(i) / CGFloat(n)
            return (t0 + Double(i) * 0.008, from.x + (to.x - from.x) * k, from.y + (to.y - from.y) * k)
        }
    }
    /// 그 자리에 dur초 동안 (0.008초마다 0.3pt 안쪽으로 떨린다)
    func crest(_ t0: TimeInterval, _ p: CGPoint, _ dur: TimeInterval) -> [CPt] {
        (1...max(1, Int((dur / 0.008).rounded()))).map { i in (t0 + Double(i) * 0.008, p.x + (i % 2 == 0 ? 0.3 : -0.3), p.y) }
    }
    /// 바가 접힌 창에서 경로를 따라가며, 펼쳤으면 그 시각
    func cpath(_ pts: [CPt]) -> TimeInterval? {
        var d = ChromeBar.Decider()
        for q in pts where d.step(cz(q.x, q.y, cbHidden), at: CGPoint(x: q.x, y: q.y), now: q.t, shown: false, hideable: false, buttons: false) == .show {
            return q.t
        }
        return nil
    }
    check("주소창 줄에 0.3초 멈추면 펼친다", cs(.top, 0) == .none && cs(.top, 0.29, at: CGPoint(x: 303, y: 97)) == .none
          && cs(.top, 0.3, at: CGPoint(x: 302, y: 94)) == .show)
    cd.reset()
    check("선 곳에서 6pt 넘게 움직이면 그 자리에서 다시 잰다", cs(.top, 1) == .none && cs(.top, 1.2, at: CGPoint(x: 310, y: 95)) == .none
          && cs(.top, 1.45, at: CGPoint(x: 311, y: 95)) == .none && cs(.top, 1.5, at: CGPoint(x: 312, y: 96)) == .show)
    cd.reset()
    check("탭 줄에서는 멈춰 있어도 펼치지 않는다", cs(.tabs, 2) == .none && cs(.tabs, 3) == .none)
    let cPage = CGPoint(x: 300, y: 400), cTop = CGPoint(x: 300, y: 95), cTab = CGPoint(x: 300, y: 50)
    check("페이지에서 탭으로 지나가면 빠르든 느리든 펼치지 않는다", cpath(cline(0, cPage, cTab, 0.4) + crest(0.4, cTab, 1)) == nil
          && cpath(cline(0, cPage, cTab, 2) + crest(2, cTab, 1)) == nil)
    check("탭에서 페이지로 내려갈 때도 펼치지 않는다", cpath(crest(0, cTab, 0.3) + cline(0.3, cTab, cPage, 1.5) + crest(1.8, cPage, 1)) == nil)
    check("탭으로 가다 주소창 줄에서 0.2초 섰다 가도 펼치지 않는다",
          cpath(cline(0, cPage, cTop, 0.4) + crest(0.4, cTop, 0.2) + cline(0.6, cTop, cTab, 0.15) + crest(0.75, cTab, 1)) == nil)
    check("탭 아래 끝을 넘어 주소창 줄 위 끝 10pt에 머물러도 펼치지 않는다",
          cpath(crest(0, CGPoint(x: 300, y: 76), 1) + cline(1, CGPoint(x: 300, y: 76), CGPoint(x: 500, y: 79), 0.3) + crest(1.3, CGPoint(x: 500, y: 79), 1)) == nil)
    check("페이지에서 올라와 주소창 줄에 멈추면 멈춘 뒤 0.3초쯤에 펼친다",
          cpath(cline(0, cPage, cTop, 0.4) + crest(0.4, cTop, 1)).map { (0.25...0.31).contains($0 - 0.4) } ?? false)
    check("탭에서 내려와 주소창 줄에 멈춰도 0.3초쯤에 펼친다",
          cpath(crest(0, cTab, 0.3) + cline(0.3, cTab, cTop, 0.2) + crest(0.5, cTop, 1)).map { (0.25...0.31).contains($0 - 0.5) } ?? false)
    cd.reset(); _ = cs(.top, 4.5, buttons: true)
    check("버튼을 누르는 동안은 펼치지 않고, 놓으면 펼친다", cs(.top, 4.8, buttons: true) == .none && cs(.top, 4.81) == .show)
    cd.reset()
    check("페이지로 내려가면 0.3초 기다렸다 접는다", cs(.page, 5, shown: true, hideable: true) == .none
          && cs(.page, 5.29, shown: true, hideable: true) == .none && cs(.page, 5.301, shown: true, hideable: true) == .hide)
    cd.reset(); _ = cs(.page, 6, shown: true, hideable: true)
    check("그 안에 바로 돌아오면 그대로 두고, 다시 내려가면 처음부터 잰다", cs(.bar, 6.2, shown: true, hideable: true) == .none
          && cs(.page, 6.25, shown: true, hideable: true) == .none && cs(.page, 6.5, shown: true, hideable: true) == .none
          && cs(.page, 6.551, shown: true, hideable: true) == .hide)
    cd.reset(); _ = cs(.page, 7, shown: true, hideable: true)
    check("주소창 줄로 돌아와도 처음부터 잰다", cs(.top, 7.1, shown: true, hideable: true) == .none
          && cs(.page, 7.2, shown: true, hideable: true) == .none && cs(.page, 7.45, shown: true, hideable: true) == .none)
    cd.reset(); _ = cs(.page, 7.6, shown: true, hideable: true)
    check("펼친 채 탭 줄이나 창 바로 위(메뉴 막대)에 있으면 그대로 둔다", cs(.tabs, 7.8, shown: true, hideable: true) == .none
          && cs(.above, 8.0, shown: true, hideable: true) == .none && cs(.above, 12, shown: true, hideable: true) == .none
          && cs(.tabs, 13, shown: true, hideable: true) == .none)
    cd.reset()
    check("창 옆이나 아래, 멀리 위로 나가거나 다른 창 위로 가면 0.3초 뒤 접는다", cs(.outside, 14, shown: true, hideable: true) == .none
          && cs(.outside, 14.29, shown: true, hideable: true) == .none && cs(.outside, 14.301, shown: true, hideable: true) == .hide)
    cd.reset(); _ = cs(.page, 15, shown: true, hideable: true)
    check("페이지에서 창 밖으로 나가도 이어서 잰다", cs(.outside, 15.2, shown: true, hideable: true) == .none
          && cs(.outside, 15.301, shown: true, hideable: true) == .hide)
    cd.reset()
    check("새 탭에서 Chrome이 보여 주는 바는 그대로 둔다", cs(.page, 16, shown: true) == .none && cs(.outside, 17, shown: true) == .none)
    cd.reset(); _ = cs(.page, 18, shown: true, hideable: true)
    check("버튼을 누르는 동안은 접지 않고, 놓으면 접는다", cs(.page, 18.5, shown: true, hideable: true, buttons: true) == .none
          && cs(.page, 18.6, shown: true, hideable: true) == .hide)
    cd.reset()
    check("펼친 채 주소창 줄에 있으면 할 일 없음", cs(.top, 19, shown: true, hideable: true) == .none && cs(.top, 20, shown: true, hideable: true) == .none)
    cd.reset(); _ = cs(.page, 21, shown: true, hideable: true); _ = cs(.page, 21.31, shown: true, hideable: true); cd.holdHide(now: 21.31)
    check("메뉴나 폴더 때문에 미룬 접기는 닫히는 대로 바로 한다", cs(.page, 21.4, shown: true, hideable: true) == .hide)
    cd.reset(); _ = cs(.page, 22, shown: true, hideable: true); _ = cs(.page, 22.31, shown: true, hideable: true); cd.holdHide(now: 22.31)
    check("미룬 뒤 바로 돌아오면 그대로 둔다", cs(.bar, 22.4, shown: true, hideable: true) == .none && cs(.page, 22.5, shown: true, hideable: true) == .none)
    check("누른 대로 바뀌었으면 바로 확인한다", ChromeBar.verdict(.show, barVisible: true, waited: 0.18) == .took
          && ChromeBar.verdict(.hide, barVisible: false, waited: 0.18) == .took)
    check("아니면 0.6초까지는 기다리고 (그동안 다시 누르지 않는다), 그 뒤엔 놓친 것", ChromeBar.verdict(.show, barVisible: false, waited: 0.59) == .wait
          && ChromeBar.verdict(.show, barVisible: false, waited: 0.6) == .missed && ChromeBar.verdict(.hide, barVisible: true, waited: 0.7) == .missed)
    check("놓치면 1초, 두 번 연달아면 10초 쉰다", ChromeBar.backoff(misses: 1) == 1 && ChromeBar.backoff(misses: 2) == 10)
    var cbNewTab = cbShown; cbNewTab.onNewTab = true
    var cbTyping = cbShown; cbTyping.editing = true
    check("페이지에 보이는 바는 누가 켰든 접는다 (⇧⌘B로 켠 바도)", ChromeBar.canHide(cbShown, newTabSeen: false, shownByUs: false))
    check("접혀 있으면 접을 것이 없다", !ChromeBar.canHide(cbHidden, newTabSeen: false, shownByUs: true))
    check("새 탭의 바는 그대로 두고, 이 앱이 켜 둔 설정만 끈다", !ChromeBar.canHide(cbNewTab, newTabSeen: true, shownByUs: false)
          && ChromeBar.canHide(cbNewTab, newTabSeen: true, shownByUs: true))
    check("새 탭에서 주소를 입력 중이면 아직 새 탭으로 본다", !ChromeBar.canHide(cbTyping, newTabSeen: true, shownByUs: false))
    check("다른 페이지에서 주소를 입력 중이면 접는다", ChromeBar.canHide(cbTyping, newTabSeen: false, shownByUs: false))
    var cbExtTab = cbHidden; cbExtTab.onNewTab = true
    check("확장 프로그램이 바꾼 새 탭(주소창이 비고 바가 없다)은 보통 페이지처럼 다룬다 (누른 뒤 확인한다)",
          !ChromeBar.newTabLike(cbExtTab, newTabSeen: false) && ChromeBar.newTabLike(cbNewTab, newTabSeen: false)
          && !ChromeBar.forcedNewTab(cbExtTab) && ChromeBar.forcedNewTab(cbNewTab))
    check("확장 프로그램 새 탭에서 펼쳐 봐도 바가 안 나오는 브라우저(Aside)는 배운 뒤 그런 탭에서 누르지 않는다",
          !ChromeBar.skipShowOnBlank(cbExtTab, learned: false) && ChromeBar.skipShowOnBlank(cbExtTab, learned: true)
          && !ChromeBar.skipShowOnBlank(cbHidden, learned: true) && !ChromeBar.skipShowOnBlank(cbNewTab, learned: true))
    check("창 테두리가 3pt 안에서 같으면 같은 창", ChromeBar.same(cbShown.window, cbShown.window.insetBy(dx: 1, dy: 1))
          && !ChromeBar.same(cbShown.window, CGRect(x: 0, y: 30, width: 1500, height: 900)))
    var cdInstant = ChromeBar.Decider(); cdInstant.rest = ChromeBar.ShowSpeed.instant.rest
    check("펼치기 전 바로: 움직이는 중이어도 닿자마자", cdInstant.step(.top, at: cTop, now: 0, shown: false, hideable: false, buttons: false) == .show)
    check("펼치기 전 바로여도 위로 지나가는 중에는 펼치지 않는다",
          cdInstant.step(.top, at: cTop, now: 1, rise: 3000, shown: false, hideable: false, buttons: false) == .none)
    var cdLong = ChromeBar.Decider(); cdLong.rest = ChromeBar.ShowSpeed.relaxed.rest
    check("펼치기 전 길게: 0.6초 멈춰야", cdLong.step(.top, at: cTop, now: 0, shown: false, hideable: false, buttons: false) == .none
          && cdLong.step(.top, at: cTop, now: 0.59, shown: false, hideable: false, buttons: false) == .none
          && cdLong.step(.top, at: cTop, now: 0.6, shown: false, hideable: false, buttons: false) == .show)
    check("펼치기 전은 닿자마자, 0.3초, 0.6초 멈춤", ChromeBar.ShowSpeed.allCases.map(\.rest) == [0, 0.3, 0.6])
    check("접기 전은 0.04초, 0.3초, 0.8초", ChromeBar.HideSpeed.allCases.map(\.delay) == [0.04, 0.3, 0.8])
    check("기본은 펼치기 전, 접기 전 모두 짧게", ChromeBar.Decider().hideDelay == ChromeBar.HideSpeed.quick.delay
          && ChromeBar.Decider().rest == ChromeBar.ShowSpeed.quick.rest)

    print("Aside 북마크바 (탭이 옆 사이드바)")
    // 창 위 30, 왼쪽 사이드바 0~280, 주소창 줄 34~76 (280~1500), 펼치면 바 아래 끝 110
    let asHidden = ChromeBar.Geometry(window: CGRect(x: 0, y: 30, width: 1500, height: 1000), toolbarTop: 34, toolbarBottom: 76,
                                      barBottom: nil, onNewTab: false, toolbarSpan: 280...1500)
    var asShown = asHidden; asShown.barBottom = 110
    /// 경로를 따라가며 처음 나온 펼치기나 접기와 그 시각
    func cwalk(_ g: ChromeBar.Geometry, _ pts: [CPt]) -> (a: ChromeBar.Action, t: TimeInterval)? {
        var d = ChromeBar.Decider()
        for q in pts {
            let a = d.step(cz(q.x, q.y, g), at: CGPoint(x: q.x, y: q.y), now: q.t, shown: g.barVisible, hideable: g.barVisible, buttons: false)
            if a != .none { return (a, q.t) }
        }
        return nil
    }
    let aSide = CGPoint(x: 100, y: 300), aTop = CGPoint(x: 600, y: 60), aPage = CGPoint(x: 600, y: 400), aBar = CGPoint(x: 600, y: 90)
    let asideB = ChromeBar.Browser(id: "at.studio.AsideBrowser", name: "Aside")
    check("켜기 전 상태는 브라우저마다 따로 적고, Chrome은 전 이름 그대로",
          ChromeBar(browser: .chrome).pinnedKey == "chromeBarWasPinned" && ChromeBar(browser: .chrome).shownKey == "chromeBarShown"
          && ChromeBar(browser: asideB).pinnedKey == "chromeBarWasPinned.at.studio.AsideBrowser"
          && ChromeBar(browser: asideB).shownKey == "chromeBarShown.at.studio.AsideBrowser"
          && ChromeBar(browser: .init(id: "com.brave.Browser", name: "Brave Browser")).pinnedKey == "chromeBarWasPinned.com.brave.Browser")
    check("Chrome만 Chrome으로 본다 (기록에 이름을 붙이지 않고, 탭 줄이 꼭 있어야 하는 것)", ChromeBar.Browser.chrome.isChrome && !asideB.isChrome
          && !ChromeBar.Browser(id: "com.google.Chrome.canary", name: "Google Chrome Canary").isChrome)

    print("브라우저 알아보기 (목록 없이)")
    let web: [String: Any] = ["CFBundleURLTypes": [["CFBundleURLSchemes": ["http", "https", "file"]]]]
    let figmaLinks: [String: Any] = ["CFBundleURLTypes": [["CFBundleURLSchemes": ["figma"]]]]
    check("웹 링크(http, https)를 연다고 적은 앱만 브라우저 후보", ChromeBar.opensWebLinks(web)
          && ChromeBar.opensWebLinks(["CFBundleURLTypes": [["CFBundleURLSchemes": ["HTTPS"]]]])
          && !ChromeBar.opensWebLinks(figmaLinks) && !ChromeBar.opensWebLinks([:]))
    let fwRoot = FileManager.default.temporaryDirectory.appendingPathComponent("layerhover-selftest-\(ProcessInfo.processInfo.processIdentifier)")
    func fakeFrameworks(_ name: String, pak: Bool) -> URL {
        let dir = fwRoot.appendingPathComponent(name + "/Contents/Frameworks")
        let res = dir.appendingPathComponent(name + " Framework.framework/Resources")
        try? FileManager.default.createDirectory(at: res, withIntermediateDirectories: true)
        if pak { FileManager.default.createFile(atPath: res.appendingPathComponent("resources.pak").path, contents: Data()) }
        return dir
    }
    check("Chrome 엔진은 Frameworks 안 .framework의 Resources/resources.pak로 알아본다",
          ChromeBar.hasChromium(frameworks: fakeFrameworks("Chromish", pak: true))
          && !ChromeBar.hasChromium(frameworks: fakeFrameworks("Plain", pak: false))
          && !ChromeBar.hasChromium(frameworks: fwRoot.appendingPathComponent("None/Contents/Frameworks")))
    try? FileManager.default.removeItem(at: fwRoot)

    print("메뉴 항목 찾기 (단축키를 바꿔도)")
    let sB = MenuFind.Shortcut(char: "B", mods: 1), sUI = MenuFind.Shortcut(char: "\\", mods: 0)
    let menu: [(title: String, keys: MenuFind.Shortcut?)] = [("새 탭", .init(char: "T", mods: 0)), ("북마크바 항상 표시", sB), ("전체 화면", nil)]
    check("처음에는 기본 단축키로 찾고 그 이름을 적어 둔다", MenuFind.choose(menu, standard: sB, learned: nil).map { $0.index == 1 && $0.learn == "북마크바 항상 표시" } ?? false)
    let moved: [(title: String, keys: MenuFind.Shortcut?)] = [("새 탭", sB), ("북마크바 항상 표시", .init(char: "K", mods: 3))]
    check("단축키를 바꿨으면 적어 둔 이름으로 찾고, 기본 단축키를 받은 다른 메뉴는 누르지 않는다",
          MenuFind.choose(moved, standard: sB, learned: "북마크바 항상 표시").map { $0.index == 1 && $0.learn == nil } ?? false)
    check("이름도 단축키도 안 맞으면 못 찾음 (처음부터 단축키가 바뀌어 있었다)",
          MenuFind.choose([("북마크바 항상 표시", .init(char: "K", mods: 3))], standard: sB, learned: nil) == nil)
    check("언어를 바꿔 이름이 안 맞으면 기본 단축키로 다시 찾아 새 이름을 적는다",
          MenuFind.choose([("Always Show Bookmarks Bar", sB)], standard: sB, learned: "북마크바 항상 표시").map { $0.index == 0 && $0.learn == "Always Show Bookmarks Bar" } ?? false)
    check("단축키는 대소문자를 가리지 않는다", MenuFind.Shortcut(char: "b", mods: 1) == sB && MenuFind.Shortcut(char: "\\", mods: 1) != sUI)
    check("수정키: 0은 ⌘만, 1 ⇧, 2 ⌥, 4 ⌃, 8은 ⌘ 없이", sUI.flags == .maskCommand && sB.flags == [.maskCommand, .maskShift]
          && MenuFind.Shortcut(char: "x", mods: 2 | 4).flags == [.maskCommand, .maskAlternate, .maskControl]
          && MenuFind.Shortcut(char: "x", mods: 8 | 1).flags == .maskShift)
    check("영문 자판에서 글자를 치는 키 번호를 찾는다", MenuFind.keyCode(for: "b") != nil && MenuFind.keyCode(for: "\\") != nil)
    let asWin = CGRect(x: 0, y: 30, width: 1500, height: 1000)
    check("주소창 줄이 창 한쪽에서 떨어져 있으면 탭 사이드바가 있는 창",
          ChromeBar.sidebarLayout(toolbar: CGRect(x: 280, y: 34, width: 1220, height: 42), window: asWin)
          && ChromeBar.sidebarLayout(toolbar: CGRect(x: 0, y: 34, width: 1300, height: 42), window: asWin)
          && !ChromeBar.sidebarLayout(toolbar: CGRect(x: 0, y: 70, width: 1500, height: 46), window: asWin)
          && !ChromeBar.sidebarLayout(toolbar: CGRect(x: 80, y: 30, width: 1420, height: 38), window: asWin))
    check("사이드바를 숨긴 창은 주소창 줄이 창 맨 위에 붙어 있어 알아보고, 탭 줄이나 제목 막대 아래 줄은 아니다",
          ChromeBar.topRowLayout(toolbar: CGRect(x: 0, y: 34, width: 1500, height: 42), window: asWin)
          && !ChromeBar.topRowLayout(toolbar: CGRect(x: 0, y: 70, width: 1500, height: 46), window: asWin)
          && !ChromeBar.topRowLayout(toolbar: CGRect(x: 0, y: 58, width: 1500, height: 36), window: asWin))
    check("사이드바는 어디든 탭 줄로 본다", cz(100, 50, asHidden) == .tabs && cz(100, 90, asShown) == .tabs
          && cz(100, 500, asShown) == .tabs && cz(279, 90, asShown) == .tabs)
    check("주소창 줄은 사이드바 오른쪽만, 그 위 끝 10pt는 탭 줄", cz(600, 40, asHidden) == .tabs && cz(600, 45, asHidden) == .top
          && cz(280, 60, asHidden) == .top)
    check("바와 페이지도 사이드바 오른쪽만", cz(600, 90, asShown) == .bar && cz(600, 120, asShown) == .page && cz(600, 80, asHidden) == .page)
    check("창 위 메뉴 막대와 창 밖은 Chrome과 같다", cz(100, 10, asShown) == .above && cz(1600, 60, asShown) == .outside)
    check("페이지에서 사이드바로 가서 멈춰도 펼치지 않는다", cwalk(asHidden, cline(0, aPage, aSide, 0.3) + crest(0.3, aSide, 1)) == nil)
    check("사이드바에서 주소창 줄로 와 멈추면 멈춘 뒤 0.3초쯤에 펼친다",
          cwalk(asHidden, cline(0, aSide, aTop, 0.3) + crest(0.3, aTop, 1)).map { $0.a == .show && (0.25...0.31).contains($0.t - 0.3) } ?? false)
    check("펼친 바에서 사이드바로 가면 그대로 둔다", cwalk(asShown, cline(0, aBar, aSide, 0.3) + crest(0.3, aSide, 2)) == nil)
    check("펼친 바에서 페이지로 내려가면 0.3초 뒤 접는다",
          cwalk(asShown, cline(0, aBar, aPage, 0.1) + crest(0.1, aPage, 1)).map { $0.a == .hide && $0.t < 0.45 } ?? false)
    runFixSelfTests(check)   // 버그를 고친 뒤 더한 시험 (SelfTestFixes.swift)
    runTileSelfTests(check)  // 패널 칸 자리 바꾸기 (SelfTestTiles.swift)
    runScrollAwakeSelfTests(check)  // 부드러운 스크롤, 잠자기 막기 (SelfTestScrollAwake.swift)

    print(failed == 0 ? "\n자동 시험 \(passed)개 모두 통과" : "\n자동 시험 실패 \(failed)개 (통과 \(passed)개)")
    return failed == 0
}
