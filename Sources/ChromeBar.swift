// 브라우저 북마크바 (Chrome과 Chrome 기반 브라우저): 평소엔 숨겨 두고, 주소창 줄에 마우스를 올리면 펼친다. 거기서 벗어나면 잠깐 기다렸다 접는다.
// 패널의 '북마크바' 칸(동그라미 = 켜고 끄기, 이름 = 기다리는 시간)과 설정 창의 '북마크바' 칸에서 정한다.
//
// 다루는 브라우저 (isBrowser, ChromeBars)
// - Chrome과, Chrome을 바탕으로 만든 브라우저 모두 (Aside, Comet, Edge, Brave, 웨일 등). 보기 메뉴(⇧⌘B)와 창 위쪽 도구 막대가 Chrome과 같다.
//   목록 없이 알아본다: 웹 링크(http, https)를 여는 앱이면서 Chrome 엔진(Frameworks 안 resources.pak)이 들어 있으면 브라우저다.
//   Figma, Slack처럼 Chrome 엔진만 있는 앱은 웹 링크를 열지 않아 빠지고, Safari와 Firefox는 엔진이 달라 빠진다.
//   (2026-12-17: Aside에서 안 된다는 말을 듣고 Aside를 목록에 넣었다가, 같은 날 브라우저마다 넣지 말고 한 규칙으로 하자고 해서 목록을 없앴다.)
// - 브라우저마다 엔진을 하나씩 둔다. 떠 있거나 앞으로 온 브라우저만 그때 만든다. 각자 자기 브라우저가 앞에 있을 때만 보고,
//   켜기 전 '항상 표시'였는지도 따로 적는다 (설정이 브라우저마다 따로라서). 한 브라우저에서 다른 브라우저로 가면 떠난 쪽 엔진이 자기 바를 접는다.
// - Aside는 다른 앱이 앞에 있으면 보기 메뉴 항목을 꺼 둔다. 그래서 바를 펼친 채 다른 앱으로 가면 Aside로 돌아올 때까지 바가 남는다.
// - Aside는 탭이 왼쪽 사이드바에 있고 주소창 줄은 그 오른쪽에만 있다. 사이드바는 탭 줄처럼 본다 (펼치지도 접지도 않는다).
//   사이드바를 숨긴 창은 주소창 줄이 창 맨 위에 붙는 것으로 알아본다 (탭을 가로로 두면 Chrome과 같은 탭 줄이 생긴다).
// - 아래 설명의 'Chrome'은 이 브라우저들을 함께 이른다. 기록은 Chrome이 아니면 끝에 [Aside]처럼 이름을 붙인다.
//
// 동작
// - Chrome이 앞에 있을 때만 마우스가 움직일 때마다 바로 본다 (멈춰 있을 때는 0.016초마다).
// - Chrome은 바를 펼치면 페이지를 34pt 밀어 내린다. 바가 자주 나왔다 들어가면 페이지가 위아래로 흔들려 어지럽다.
//   그래서 바를 쓰려는 때만 펼치고, 쓰는 동안 지나다니는 곳에서는 그대로 둔다.
// - 펼치기: 주소창 줄(뒤로 가기, 주소창, 확장 프로그램 버튼이 있는 줄)에 멈추면. 이 줄 위 끝 10pt는 탭 줄로 본다.
//     바로 = 닿자마자, 짧게(기본) = 0.3초 멈추면, 길게 = 0.6초 멈추면. 멈춤 = 처음 선 곳에서 6pt 안에서만 움직인다.
//   탭 줄에서는 펼치지 않는다 (탭을 바꿀 때마다 바가 나오지 않게). 탭으로 가거나 페이지로 내려가며 주소창 줄을 지날 때도 펼치지 않는다.
//   (2026-12-11: 느려지기만 해도 펼치던 규칙은 사람 손 같은 경로 시험에서 페이지에서 탭으로 가는 길의 절반, 탭 사이를 오갈 때의 4분의 1에서
//    바를 펼쳤다. 탭을 겨눈 첫 움직임이 모자라 주소창 줄에서 잠깐 섰다 다시 가는 일이 흔하다. 0.3초 멈춤과 위 끝 10pt에서는 둘 다 0이었다.
//    트랙패드를 두 번 밀다 손가락을 뗀 곳이 주소창 줄이면 아직 8%쯤 펼친다. 길게(0.6초)는 0.)
// - 그대로 두기: 펼친 바는 탭 줄, 주소창 줄, 바 위, 창 바로 위 60pt(메뉴 막대)에 있는 동안 그대로 둔다.
// - 접기: 바 아래 끝에서 3pt 넘게 내려가거나, 창 옆, 아래, 위로 멀리, 다른 창 위로 가면 바로 = 0.04초, 짧게(기본) = 0.3초, 길게 = 0.8초 뒤 접는다.
//   그 안에 돌아오면 그대로 둔다. Chrome에서 다른 앱으로 가면 기다리지 않고 바로 접는다.
// - 켜 두는 동안에는 바가 펼쳐진 채 남지 않는다. ⇧⌘B로 켠 바도 같이 접는다 (늘 펼쳐 두려면 이 기능을 끈다).
//   새 탭 페이지만 예외: Chrome이 설정과 상관없이 바를 보여 준다.
// - 펼치고 접기는 Chrome 보기 메뉴의 '북마크바 항상 표시'(⇧⌘B) 항목을 손쉬운 사용 API로 누른다.
//   메뉴 이름은 언어마다 달라서 단축키(⇧⌘B)로 찾는다. 다른 앱이 앞에 있어도 Chrome에만 간다.
//   이 항목의 체크 표시는 메뉴를 열 때만 바뀌어서 믿지 않고, 바가 실제로 보이는지로 판단한다.
// - 한 번에 하나만 누른다: 누른 뒤 바가 그렇게 바뀐 것을 읽어 확인하기 전에는 다시 누르지 않는다.
//   (확인 전에 다시 누르면 같은 쪽으로 두 번 눌러 설정이 되돌아가고, 바가 0.2초마다 깜빡인다. 2026-12-10에 그랬다.)
//   0.6초 안에 바뀌지 않으면 1초 쉬고, 두 번 연달아 그러면 10초 쉰다.
// - Chrome이 이 항목을 꺼 둔 채 남기는 때가 있다. 그때는 눌러도 '눌렸다'고만 하고 아무 일도 하지 않는다.
//   (창 명령이 모두 꺼지고 앱 명령만 켜진 채 남는다: Chrome 창이 하나도 앞에 없을 때 메뉴를 확인한 흔적. 보기 메뉴를 열거나 ⇧⌘B를 누르면 다시 켜진다.)
//   그래서 누르기 전에 켜져 있는지 보고, 꺼져 있으면 누르지 않고 1초마다 다시 본다.
// - 탭 줄이 없는 창(웹 앱, 팝업, 개발자 도구)은 북마크바가 없어 읽지 않는다 (거기서 누르면 다른 창의 바만 뒤집힌다).
// - Chrome의 떠 있는 창(폴더 메뉴, 우클릭 메뉴, 주소창 제안) 위에 있을 때와 마우스 버튼을 누르고 있을 때는 바꾸지 않는다 (닫거나 놓은 뒤에 한다).
// - 켤 때 '항상 표시'가 켜져 있었으면 끄고, 기능을 끄거나 Layerhover를 끝내면 되돌린다.
//   업데이트나 언어 바꾸기로 곧 다시 열릴 때는 되돌리지 않는다 (keepOnQuit). Chrome이 꺼져 있어 못 되돌렸으면 다음에 Chrome이 앞으로 올 때 한다.
//   펼쳐 둔 채 끝났으면(다시 열림, 갑자기 끝남) 다음에 켤 때 접는다: 이 앱이 펼친 바인지 저장해 둔다.
// - 웹 페이지 안쪽은 읽지 않는다 (창 위쪽 도구 막대와, 주소창이 비었는지, 입력 중인지만 본다). 기록에 주소나 제목을 남기지 않는다.
// - 펼친 뒤 1.5초 동안 마우스가 지나간 자리(tabs, top, bar, page 같은 이름만)를 기록에 남긴다.
//   'top > tabs'처럼 바를 거치지 않고 탭 줄로 갔으면 탭으로 가는 길에 잘못 펼친 것이다.
import AppKit
import ApplicationServices
import Carbon.HIToolbox

final class ChromeBar {
    /// 다루는 브라우저 하나. 모두 Chrome 바탕이라 같은 방식으로 북마크바를 여닫는다.
    struct Browser: Equatable {
        let id: String       // 번들 ID
        let name: String     // 기록에 쓰는 이름
        static let chrome = Browser(id: "com.google.Chrome", name: "Chrome")
        var isChrome: Bool { id == Browser.chrome.id }
    }
    /// Chrome 기반 브라우저가 하나라도 있으면 패널에 칸을 둔다. 처음 물을 때 한 번 찾고, 새 브라우저가 앞으로 오면 켠다.
    static var installed: Bool = !installedBrowserURLs().isEmpty

    /// Chrome 기반 브라우저인가: 웹 링크(http, https)를 여는 앱이면서 Chrome 엔진이 들어 있다. 앱마다 처음 볼 때 한 번만 판단한다.
    static func isBrowser(_ app: NSRunningApplication) -> Bool {
        guard app.activationPolicy == .regular, let id = app.bundleIdentifier, let url = app.bundleURL else { return false }
        if let v = verdicts[id] { return v }
        let v = isBrowser(at: url)
        verdicts[id] = v
        return v
    }
    private static var verdicts: [String: Bool] = [:]

    static func isBrowser(at app: URL) -> Bool {
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any] ?? [:]
        return opensWebLinks(info) && hasChromium(frameworks: app.appendingPathComponent("Contents/Frameworks"))
    }

    /// Info.plist에 http나 https 주소를 연다고 적었다
    static func opensWebLinks(_ info: [String: Any]) -> Bool {
        let types = info["CFBundleURLTypes"] as? [[String: Any]] ?? []
        return types.contains { (($0["CFBundleURLSchemes"] as? [String]) ?? []).contains { ["http", "https"].contains($0.lowercased()) } }
    }

    /// Frameworks 안에 Chrome 엔진이 있다: 어느 .framework든 Resources/resources.pak (Chrome, Aside, Comet, Electron 모두 같은 자리)
    static func hasChromium(frameworks dir: URL) -> Bool {
        let fm = FileManager.default
        return ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).contains {
            $0.hasSuffix(".framework") && fm.fileExists(atPath: dir.appendingPathComponent($0).appendingPathComponent("Resources/resources.pak").path)
        }
    }

    /// 이 Mac에 있는 Chrome 기반 브라우저 (웹 주소를 열 수 있는 앱 가운데)
    static func installedBrowserURLs() -> [URL] {
        guard let web = URL(string: "https://example.com") else { return [] }
        return NSWorkspace.shared.urlsForApplications(toOpen: web).filter { isBrowser(at: $0) }
    }

    static func browser(for app: NSRunningApplication) -> Browser {
        let id = app.bundleIdentifier ?? ""
        return id == Browser.chrome.id ? .chrome : Browser(id: id, name: app.localizedName ?? id)
    }

    static func browser(id: String) -> Browser {
        if id == Browser.chrome.id { return .chrome }
        let info = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).flatMap { Bundle(url: $0)?.infoDictionary }
        return Browser(id: id, name: (info?["CFBundleDisplayName"] ?? info?["CFBundleName"]) as? String ?? id)
    }

    /// 지난번에 되돌릴 일(다시 켜기, 펼쳐 둔 바 접기)을 남긴 브라우저. 켤 때 그 엔진부터 만든다.
    static func savedIDs() -> [String] {
        let d = UserDefaults.standard
        var ids: [String] = []
        if d.bool(forKey: "chromeBarWasPinned") || d.bool(forKey: "chromeBarShown") { ids.append(Browser.chrome.id) }
        for (k, v) in d.dictionaryRepresentation() where (v as? Bool) == true {
            for p in ["chromeBarWasPinned.", "chromeBarShown."] where k.hasPrefix(p) { ids.append(String(k.dropFirst(p.count))) }
        }
        return ids
    }

    /// 시연할 브라우저: 떠 있는 Chrome 기반 브라우저 가운데 이름이나 번들 ID가 같은 것. 없으면 Chrome.
    static func demoBrowser(_ name: String?) -> Browser {
        guard let name else { return .chrome }
        return NSWorkspace.shared.runningApplications.first {
            isBrowser($0) && ($0.localizedName?.lowercased() == name || $0.bundleIdentifier?.lowercased() == name)
        }.map { browser(for: $0) } ?? .chrome
    }

    let browser: Browser
    init(browser: Browser = .chrome) { self.browser = browser }

    /// 곧 다시 열린다 (업데이트, 언어 바꾸기, 권한을 받은 뒤): 끝날 때 바를 되돌리지 않는다. 다시 열린 쪽이 그대로 이어 간다.
    static var keepOnQuit = false
    /// 켜기 전 '항상 표시'였는지, 이 앱이 펼쳐 둔 바인지는 브라우저마다 따로 적는다. Chrome은 1.9.8 때 이름을 그대로 쓴다.
    var pinnedKey: String { browser.isChrome ? "chromeBarWasPinned" : "chromeBarWasPinned." + browser.id }
    var shownKey: String { browser.isChrome ? "chromeBarShown" : "chromeBarShown." + browser.id }

    // MARK: 자리 나누기와 판단 (화면을 읽지 않는 부분이라 자동 시험으로 확인한다)

    /// Chrome 창 위쪽의 생김새. 좌표는 화면 왼쪽 위 기준 (손쉬운 사용 API와 같은 좌표).
    struct Geometry: Equatable {
        var window: CGRect
        var toolbarTop: CGFloat        // 주소창 줄 위 끝. 그 위는 탭 줄
        var toolbarBottom: CGFloat     // 주소창 줄 아래 끝
        var barBottom: CGFloat?        // 북마크바 아래 끝. 바가 없으면 nil
        var onNewTab: Bool             // 새 탭 페이지 (Chrome이 설정과 상관없이 바를 보여 준다)
        var editing = false            // 주소창에 입력 중
        var toolbarSpan: ClosedRange<CGFloat>? = nil   // 탭이 옆 사이드바에 있는 창(Aside): 주소창 줄의 가로 범위. 창 너비 그대로면 nil
        var barVisible: Bool { barBottom != nil }
    }

    enum Zone: Equatable { case tabs, top, bar, page, above, outside }

    /// 창 위로 이만큼까지는 창 바로 위(메뉴 막대)로 본다. 메뉴 막대 높이(24~37pt)에 여유를 둔다.
    static let aboveBand: CGFloat = 60

    /// 주소창 줄 위 끝에서 이만큼은 탭 줄로 본다. 탭을 고르다 탭 아래 끝을 살짝 넘는 일이 잦다 (주소창은 이 줄 위 끝에서 6pt 아래부터).
    static let topGap: CGFloat = 10

    /// tabs: 탭 줄과 주소창 줄 위 끝 topGap, 탭이 있는 옆 사이드바. top: 그 아래 주소창 줄. bar: 펼친 북마크바와 그 아래 margin.
    /// page: 그 아래 페이지. above: 창 바로 위 aboveBand 안 (메뉴 막대). outside: 그 밖의 창 밖.
    static func zone(_ p: CGPoint, _ g: Geometry, margin: CGFloat) -> Zone {
        let w = g.window
        guard p.x >= w.minX, p.x < w.maxX, p.y < w.maxY else { return .outside }
        if p.y < w.minY { return p.y >= w.minY - aboveBand ? .above : .outside }
        if let s = g.toolbarSpan, !s.contains(p.x) { return .tabs }
        if p.y < g.toolbarTop + topGap { return .tabs }
        if p.y < g.toolbarBottom { return .top }
        if let b = g.barBottom, p.y < b + margin { return .bar }
        return .page
    }

    /// 탭이 옆 사이드바에 있는 창인가 (Aside): 주소창 줄이 창 한쪽 끝에서 사이드바만큼 떨어져 시작하거나 끝난다.
    /// Chrome의 주소창 줄은 창 너비 그대로다. 웹 앱 창은 신호등 버튼 옆(80pt쯤)에서 시작해 120에 못 미친다.
    static let sidebarMin: CGFloat = 120
    static func sidebarLayout(toolbar t: CGRect, window w: CGRect) -> Bool {
        t.minX - w.minX >= sidebarMin || w.maxX - t.maxX >= sidebarMin
    }

    /// 주소창 줄이 창 맨 위에 붙어 있는가: 탭을 세로로 둔 Aside 창. 사이드바를 숨겨도 탭 줄이 생기지 않아 이것으로 알아본다.
    /// 팝업과 웹 앱 창은 제목 막대 아래에 줄이 있어 여기에 들지 않는다고 본다. Chrome에는 쓰지 않는다 (늘 탭 줄 아래에 있다).
    static let topRowMax: CGFloat = 8
    static func topRowLayout(toolbar t: CGRect, window w: CGRect) -> Bool { t.minY - w.minY <= topRowMax }

    /// Chrome이 바를 보여 주는 새 탭인가: 주소창이 비었고 바가 보인다. 확장 프로그램이 바꾼 새 탭(서핏 같은 것)도 주소창이
    /// 비지만 Chrome이 바를 보여 주지 않는다. 그런 탭은 보통 페이지처럼 펼치고 접고, 누른 대로 바뀌었는지 확인한다.
    /// (2026-12-21: 이것을 새 탭으로 보아 확인 없이 1초마다 다시 눌러, 바가 켜졌다 꺼졌다만 했다.)
    static func forcedNewTab(_ g: Geometry) -> Bool { g.onNewTab && g.barVisible }

    /// 주소창이 빈 탭에서 펼치지 않는가: 이 브라우저가 그런 탭(확장 프로그램이 바꾼 새 탭)에서는 '항상 표시'를 켜도 바를
    /// 보여 주지 않는다는 것을 이번에 알았다. Aside는 서핏 새 탭에서 켜 두어도 바가 없다 (2026-12-21에 설정 파일과 화면으로 확인).
    /// Chrome은 보여 줄 수 있어서, 한 번 눌러 보고 바뀌지 않았을 때만 배운다.
    static func skipShowOnBlank(_ g: Geometry, learned: Bool) -> Bool { learned && g.onNewTab && !g.barVisible }

    /// 새 탭으로 보아야 하는가: 새 탭이거나, 새 탭에서 주소를 입력 중이다 (주소창이 차 있어도 바는 Chrome이 보여 주는 것).
    static func newTabLike(_ g: Geometry, newTabSeen: Bool) -> Bool { forcedNewTab(g) || (g.editing && newTabSeen) }

    /// 보이는 바를 '항상 표시'를 꺼서 접을 수 있는가. 누가 켰든 접는다.
    /// 새 탭에서는 꺼도 바가 그대로라 이 앱이 켜 둔 것일 때만 끈다 (새 탭을 떠날 때 바가 남지 않게).
    static func canHide(_ g: Geometry, newTabSeen: Bool, shownByUs: Bool) -> Bool {
        g.barVisible && (!newTabLike(g, newTabSeen: newTabSeen) || shownByUs)
    }

    /// 창 테두리가 같은가 (손쉬운 사용 API와 창 목록이 1~2pt 다를 수 있다).
    static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 3 && abs(a.minY - b.minY) < 3 && abs(a.width - b.width) < 3 && abs(a.height - b.height) < 3
    }

    enum Action: Equatable { case none, show, hide }

    /// 누른 뒤 읽은 바가 누른 대로인가. took: 바뀌었다. wait: 아직 움직이는 중일 수 있다. missed: 바뀌지 않았다.
    enum Verdict: Equatable { case took, wait, missed }
    static let verifyWindow: TimeInterval = 0.6

    static func verdict(_ a: Action, barVisible: Bool, waited: TimeInterval) -> Verdict {
        if (a == .show) == barVisible { return .took }
        return waited >= verifyWindow ? .missed : .wait
    }

    /// 누른 대로 바뀌지 않았을 때 쉬는 시간: 한 번은 1초, 두 번 연달아면 10초 (Chrome이 이 설정을 따르지 않는 상태일 수 있다).
    static func backoff(misses: Int) -> TimeInterval { misses >= 2 ? 10 : 1 }

    /// 멈춘 시간으로 펼칠지, 벗어난 시간으로 접을지 정한다.
    struct Decider {
        var rest: TimeInterval = 0.3          // 주소창 줄에서 이만큼 멈춰 있으면 펼친다. 0이면 닿자마자
        var stillRadius: CGFloat = 6          // 처음 선 곳에서 이 안에서만 움직이면 멈춘 것으로 본다
        var riseSpeed: CGFloat = 150          // 닿자마자 펼칠 때: 이보다 빠르게 위로 가는 중이면 탭 줄이나 메뉴 막대로 가는 길로 보고 펼치지 않는다
        var hideDelay: TimeInterval = 0.3     // 바를 벗어난 뒤 (페이지, 창 밖, 다른 창) 접기까지
        private(set) var restAt: CGPoint?     // 주소창 줄에서 멈추기 시작한 곳
        private(set) var restSince: TimeInterval = 0
        private(set) var pageSince: TimeInterval?

        mutating func reset() { restAt = nil; pageSince = nil }

        /// p: 마우스 위치. rise: 위로 가는 빠르기 (pt/초). 아래로 가거나 모르면 0 이하.
        /// shown: 바가 보이는가. hideable: 접을 수 있는 바인가 (새 탭에서 Chrome이 보여 주는 바는 아니다).
        /// buttons: 마우스 버튼을 누르고 있는가 (끌거나 고르는 중에는 바꾸지 않고, 놓은 뒤에 한다).
        mutating func step(_ z: Zone, at p: CGPoint, now: TimeInterval, rise: CGFloat = 0, shown: Bool, hideable: Bool, buttons: Bool) -> Action {
            switch z {
            case .top:
                pageSince = nil
                guard !shown else { restAt = nil; return .none }
                if rest <= 0 { return !buttons && rise <= riseSpeed ? .show : .none }
                // 움직이면 그 자리에서 다시 잰다: 지나가는 길이나 잠깐 섰다 다시 가는 길에는 펼치지 않는다
                if restAt.map({ hypot(p.x - $0.x, p.y - $0.y) > stillRadius }) ?? true { restAt = p; restSince = now }
                if !buttons && now - restSince >= rest { restAt = nil; return .show }
            case .tabs, .bar, .above:
                reset()   // 바를 쓰는 동안 지나다니는 곳: 펼치지도 접지도 않는다
            case .page, .outside:
                restAt = nil
                guard hideable else { pageSince = nil; return .none }
                let since = pageSince ?? now
                pageSince = since
                if !buttons && now - since >= hideDelay { pageSince = nil; return .hide }
            }
            return .none
        }

        /// 접으려다 Chrome의 메뉴나 폴더 때문에 미뤘다: 그 창이 닫히면 더 기다리지 않고 바로 접는다.
        mutating func holdHide(now: TimeInterval) { pageSince = now - hideDelay }
    }

    /// 펼치기 전 [바로|짧게|길게]: 주소창 줄에서 멈춰 있어야 하는 시간. 바로는 닿자마자.
    enum ShowSpeed: Int, CaseIterable {
        case instant, quick, relaxed
        var rest: TimeInterval { [0, 0.3, 0.6][rawValue] }
    }

    /// 접기 전 [바로|짧게|길게]
    enum HideSpeed: Int, CaseIterable {
        case instant, quick, relaxed
        var delay: TimeInterval { [0.04, 0.3, 0.8][rawValue] }
    }

    /// 마우스 아래 맨 앞 창. browser: 지금 보는 Chrome 창. popup: Chrome의 메뉴, 폴더, 주소창 제안 같은 떠 있는 창.
    /// other: 다른 앱 창, 다른 Chrome 창, 바탕화면, 메뉴 막대, Dock.
    enum Under: Equatable { case browser, popup, other }

    // MARK: 엔진

    var decider = Decider()
    let leaveMargin: CGFloat = 3
    /// Chrome이 바를 펼치거나 접는 움직임(0.12~0.15초)이 끝났다고 보는 시간. 그동안은 반쯤 움직인 바를 읽지 않는다.
    let settle: TimeInterval = 0.18
    /// 마우스 위치 (화면 왼쪽 위 기준). 시연 때는 정해 둔 경로로 바꾼다.
    var pointer: () -> CGPoint = ChromeBar.mouse
    var buttonsDown: () -> Bool = { NSEvent.pressedMouseButtons != 0 }
    /// false면 Chrome이 앞에 없어도 돈다 (시연용).
    var requireFront = true
    /// 켜기 전 상태를 저장해 둘지 (시연 때는 저장하지 않는다).
    var remember = true
    var fixedTarget: NSRunningApplication?
    var onPress: ((Action) -> Void)?

    private(set) var running = false
    private var trusted = false
    private var timer: Timer?
    private var monitor: Any?
    private var activation: NSObjectProtocol?
    private var restorePending = false     // Chrome이 꺼져 있어 못 되돌렸다: Chrome이 앞으로 오면 한다
    private var samples: [(t: TimeInterval, p: CGPoint)] = []   // 위로 가는 빠르기를 재려고 최근 0.1초 위치를 둔다
    private var barHeight: CGFloat = 34    // 마지막으로 잰 북마크바 높이. 펼친 직후 바로 그 높이로 본다
    private var cooldownUntil: TimeInterval = 0
    private var skipLogged = false
    private var pid: pid_t = 0
    private var app: AXUIElement?
    private var item: AXUIElement?
    private(set) var geometry: Geometry?
    private var geometryAt: TimeInterval = -10
    private var readMisses = 0             // 연달아 못 읽은 횟수. Chrome이 잠깐 바빠 못 읽었다고 바를 접지 않게 세 번까지는 전에 읽은 모양을 쓴다
    private var newTabSeen = false         // 마지막으로 본 탭이 새 탭이었다
    private var blankTabNoBar = false      // 이 브라우저는 주소창이 빈 탭(확장 프로그램 새 탭)에서 바를 보여 주지 않는다 (눌러 보고 배웠다)
    private var prefOn: Bool?              // '항상 표시'가 켜져 있다고 믿는 값
    private var checked = false            // 켜기 전 상태(항상 표시였는지)를 확인했는가
    private var busyUntil: TimeInterval = 0
    private var lastPress: (action: Action, at: TimeInterval)?   // 누르고 아직 확인하지 않은 것. 있는 동안은 다시 누르지 않는다
    private var misses = 0                 // 누른 대로 바뀌지 않은 횟수 (연달아)
    private var pauseUntil: TimeInterval = 0   // 누를 때마다 엇나가면 설정을 계속 뒤집지 않게 잠깐 쉰다
    private var stalled = false            // Chrome이 메뉴 항목을 꺼 두어 누르지 않고 기다리는 중
    private var afterShow: (until: TimeInterval, path: [Zone])?   // 펼친 뒤 마우스가 지나간 자리. 잘못 펼쳤는지 기록으로 보려고
    private var windowsCache: (at: TimeInterval, frames: [CGRect])?
    private var pinnedInMemory = false
    private var shownInMemory = false

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// 켜기 전에 '항상 표시'였는가. 끌 때 되돌린다. 앱이 갑자기 끝나도 남도록 저장한다.
    private var wasPinned: Bool {
        get { remember ? UserDefaults.standard.bool(forKey: pinnedKey) : pinnedInMemory }
        set { if remember { UserDefaults.standard.set(newValue, forKey: pinnedKey) } else { pinnedInMemory = newValue } }
    }

    /// 이 앱이 펼쳐 둔 바. 펼친 채 끝나도(업데이트로 다시 열림, 갑자기 끝남) 다음에 알 수 있게 저장한다.
    private var shownByUs: Bool {
        get { remember ? UserDefaults.standard.bool(forKey: shownKey) : shownInMemory }
        set { if remember { UserDefaults.standard.set(newValue, forKey: shownKey) } else { shownInMemory = newValue } }
    }

    static func mouse() -> CGPoint {
        let m = NSEvent.mouseLocation
        return CGPoint(x: m.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - m.y)
    }

    /// 기록. Chrome이 아니면 끝에 브라우저 이름을 붙인다 ('chrome: show (address bar row) [Aside]').
    private func note(_ s: String) { log(browser.isChrome ? s : s + " [\(browser.name)]") }

    /// 시작할 때: 켜 두었으면 켜고, 꺼 두었는데 되돌릴 일이 남았으면(지난번에 Chrome이 꺼져 있었다, 펼쳐 둔 채 끝났다) 지금 하거나 Chrome이 앞으로 올 때 한다.
    func setup(enabled: Bool) {
        if enabled { start(); return }
        guard wasPinned || shownByUs else { return }
        restore()
        if restorePending { observeActivation() }
    }

    func start() {
        guard !running else { return }
        running = true; checked = false; restorePending = false
        note("chrome: on")
        observeActivation()
        frontChanged()
        if timer == nil && trusted { collapse() }   // Chrome이 뒤에 있다: 앞으로 올 때까지 기다리지 않고 지금 본다
    }

    /// 끈다. restore면 켜기 전 상태로 되돌린다.
    func stop(restore: Bool = true) {
        guard running else { return }
        running = false
        unwatch()
        if restore { self.restore() } else { checked = false; lastPress = nil }
        if !restorePending, let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation); self.activation = nil }
        note("chrome: off")
    }

    private func observeActivation() {
        guard activation == nil else { return }
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.frontChanged()
        }
    }

    /// Chrome이 앞에 있을 때만 본다. 마우스가 움직이면 그때마다 바로, 멈춰 있으면 0.016초마다 (머문 시간을 재려고).
    func frontChanged() {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == browser.id
        if restorePending && !running && front {
            restore()
            if !restorePending, let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation); self.activation = nil }
            return
        }
        if running { trusted = AXIsProcessTrusted() }
        let want = running && trusted && (front || !requireFront)
        if want, timer == nil {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common); timer = t
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged,
                                                                   .otherMouseDragged, .leftMouseUp, .rightMouseUp]) { [weak self] e in self?.event(e) }
        } else if !want, timer != nil {
            leaveChrome()
        }
    }

    /// Chrome을 떠났다 (다른 앱이 앞으로 왔다): 보기를 멈추고, 펼쳐 둔 바는 기다리지 않고 접는다.
    func leaveChrome() {
        unwatch()
        if running && trusted { collapse() }
    }

    private func unwatch() {
        timer?.invalidate(); timer = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil; samples.removeAll(); decider.reset()
        if let s = afterShow { note("chrome: after show: \(s.path.map { "\($0)" }.joined(separator: " > ")) > left Chrome"); afterShow = nil }
    }

    private func event(_ e: NSEvent) {
        // 다른 창을 눌렀다: 앞 창이 바뀌었을 수 있어 생김새를 바로 다시 읽는다
        if e.type == .leftMouseUp || e.type == .rightMouseUp, let g = geometry, !g.window.contains(pointer()) { geometryAt = -10 }
        tick()
    }

    private func target() -> NSRunningApplication? {
        if let fixedTarget { return fixedTarget.isTerminated ? nil : fixedTarget }
        let f = NSWorkspace.shared.frontmostApplication
        return f?.bundleIdentifier == browser.id ? f : nil
    }

    private func canHide(_ g: Geometry) -> Bool { ChromeBar.canHide(g, newTabSeen: newTabSeen, shownByUs: shownByUs) }

    private func tick() {
        guard trusted, let chrome = target() else { decider.reset(); return }
        attach(chrome.processIdentifier)
        let now = ChromeBar.now
        let p = pointer()
        let rise = track(p, now)
        guard now >= busyUntil else { return }
        if needsGeometry(p, now) { refresh(now) }
        // 누른 것이 그렇게 바뀐 것을 확인하기 전에는 다시 누르지 않는다. 1초가 지나도 못 읽으면(바가 없는 창이 앞에 있다) 더 기다리지 않는다.
        if let last = lastPress {
            guard now - last.at >= 1 else { return }
            lastPress = nil
        }
        let paused = now < pauseUntil
        let buttons = buttonsDown()
        guard let g = geometry else {
            // 바가 없는 창(웹 앱, 개발자 도구 같은)이 앞에 있다: 이 앱이 펼친 바가 뒤의 다른 창에 남지 않게 접는다
            if decider.step(.outside, at: p, now: now, shown: true, hideable: shownByUs && !paused, buttons: buttons) == .hide,
               now >= cooldownUntil { press(.hide, now, why: "window without a bar") }
            return
        }
        let z = ChromeBar.zone(p, g, margin: leaveMargin)
        if var s = afterShow {
            if s.path.last != z { s.path.append(z) }
            if now >= s.until { note("chrome: after show: \(s.path.map { "\($0)" }.joined(separator: " > "))"); afterShow = nil } else { afterShow = s }
        }
        let a = decider.step(z, at: p, now: now, rise: rise, shown: g.barVisible || paused || ChromeBar.skipShowOnBlank(g, learned: blankTabNoBar), hideable: canHide(g) && !paused, buttons: buttons)
        guard a != .none, now >= cooldownUntil else { return }
        let u = under(p, g)
        switch u {
        case .browser:
            break
        case .popup:
            // Chrome의 메뉴, 폴더, 주소창 제안 위: 바를 쓰는 중일 수 있어 그대로 두고, 닫히면 바로 접는다. 기록은 한 번만.
            if !skipLogged { note("chrome: \(a) held, a Chrome menu or popup is under the pointer"); skipLogged = true }
            if a == .hide { decider.holdHide(now: now) }
            cooldownUntil = now + 0.08
            return
        case .other:
            // 다른 앱 창, 다른 Chrome 창, 바탕화면, Dock 위: 접기만 한다 (가려진 곳에서는 펼치지 않는다)
            guard a == .hide else { cooldownUntil = now + 0.08; return }
        }
        skipLogged = false
        if press(a, now, why: a == .show ? "address bar row" : u == .other ? "another window" : z == .page ? "page" : "outside"), a == .show {
            afterShow = (now + 1.5, [z])
        }
    }

    /// 최근 0.025초 동안 위로 가는 빠르기 (pt/초). 잰 기록이 모자라면 0 (모른다).
    private func track(_ p: CGPoint, _ now: TimeInterval) -> CGFloat {
        samples.append((now, p))
        while samples.count > 64 || (samples.first.map { now - $0.t > 0.1 } ?? false) { samples.removeFirst() }
        guard let ref = samples.last(where: { now - $0.t >= 0.025 }) ?? samples.first, now - ref.t >= 0.008 else { return 0 }
        return (ref.p.y - p.y) / CGFloat(now - ref.t)
    }

    func attach(_ p: pid_t) {
        guard p != pid else { return }
        pid = p
        let a = AXUIElementCreateApplication(p)
        AXUIElementSetMessagingTimeout(a, 0.3)   // Chrome이 바쁠 때 Layerhover까지 멈추지 않게
        app = a; item = nil; geometry = nil; geometryAt = -10; readMisses = 0; windowsCache = nil; decider.reset()
        _ = menuItem()   // 처음 찾을 때 60ms쯤 걸려서 미리 찾아 둔다
    }

    private func needsGeometry(_ p: CGPoint, _ now: TimeInterval) -> Bool {
        if let last = lastPress {
            if now - last.at < settle { return false }             // 바가 움직이는 중에는 읽지 않는다 (반쯤 펼친 바를 읽지 않게)
            return geometryAt < last.at + settle || now - geometryAt >= 0.08   // 움직임이 끝나면 바로, 확인할 때까지 자주 읽는다
        }
        guard let g = geometry else { return now - geometryAt >= 0.25 }
        let nearTop = g.window.insetBy(dx: -40, dy: -40).contains(p) && p.y < (g.barBottom ?? g.toolbarBottom) + 160
        return now - geometryAt >= (nearTop ? 0.25 : 1.5)
    }

    /// 생김새를 다시 읽는다. Chrome이 잠깐 바빠 못 읽었으면 세 번까지는 전에 읽은 모양을 그대로 쓴다.
    private func refresh(_ now: TimeInterval) {
        geometryAt = now
        guard let g = readGeometry() else {
            readMisses += 1
            if readMisses >= 3 { geometry = nil }
            return
        }
        readMisses = 0
        geometry = g
        // 확인 중인 읽기는 바가 아직 움직이는 중일 수 있어 높이를 적어 두지 않는다
        if lastPress == nil, let b = g.barBottom, (20...80).contains(b - g.toolbarBottom) { barHeight = b - g.toolbarBottom }
        sync(now)
    }

    /// 앞 창 위쪽에서 도구 막대만 찾는다. 웹 페이지 쪽으로는 내려가지 않는다.
    /// 탭 줄도 탭 사이드바도 없는 창(웹 앱, 팝업, 개발자 도구)은 북마크바가 없어 nil: 거기서 누르면 보이지 않는 다른 창의 바만 뒤집힌다.
    /// 사이드바를 숨긴 Aside 창만은 받는다.
    func readGeometry() -> Geometry? {
        guard let app, let win = app.element(kAXMainWindowAttribute) else { return nil }
        let wv = win.values([kAXSubroleAttribute, kAXPositionAttribute, kAXSizeAttribute])
        guard (wv[0] as? String) == "AXStandardWindow", let wf = axRect(wv[1], wv[2]) else { return nil }
        var bars: [(el: AXUIElement, f: CGRect)] = []
        var tabs = false
        var queue = [win], visits = 0
        while !queue.isEmpty && visits < 60 {
            let e = queue.removeFirst(); visits += 1
            for c in e.children {
                let v = c.values([kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute])
                guard let role = v[0] as? String, let f = axRect(v[1], v[2]) else { continue }
                if role == "AXToolbar" { bars.append((c, f)) }
                else if role == "AXTabGroup" { tabs = true }
                else if role == "AXGroup" && f.minY - wf.minY <= 60 && f.height >= 30 { queue.append(c) }
            }
        }
        bars.sort { $0.f.minY < $1.f.minY }
        guard let main = bars.first(where: { $0.f.height >= 30 && $0.f.minY >= wf.minY && $0.f.minY - wf.minY <= 80 }) else { return nil }
        // 위에 탭 줄이 있거나(Chrome), 탭이 옆 사이드바에 있거나(Aside: 주소창 줄이 사이드바 옆에서 시작한다),
        // 사이드바를 숨긴 Aside 창이다 (탭 줄 없이 주소창 줄이 창 맨 위에 붙는다)
        let side = ChromeBar.sidebarLayout(toolbar: main.f, window: wf)
        guard tabs || side || (!browser.isChrome && ChromeBar.topRowLayout(toolbar: main.f, window: wf)) else { return nil }
        let bar = bars.first { $0.f.height > 1 && abs($0.f.minY - main.f.maxY) <= 2 }
        let box = omnibox(main.el)
        return Geometry(window: wf, toolbarTop: main.f.minY, toolbarBottom: main.f.maxY, barBottom: bar.map { $0.f.maxY },
                        onNewTab: box.empty, editing: box.focused, toolbarSpan: side ? main.f.minX...main.f.maxX : nil)
    }

    /// 주소창이 비었으면 새 탭 페이지로 본다. 주소는 비었는지만 보고 남기지 않는다.
    private func omnibox(_ toolbar: AXUIElement) -> (empty: Bool, focused: Bool) {
        var queue = [toolbar], visits = 0
        while !queue.isEmpty && visits < 12 {
            let e = queue.removeFirst(); visits += 1
            for c in e.children {
                let role = c.role
                if role == "AXTextField" {
                    let v = c.values([kAXValueAttribute, kAXFocusedAttribute])
                    return (((v[0] as? String) ?? "").isEmpty, (v[1] as? Bool) ?? false)
                }
                if role == "AXGroup" { queue.append(c) }
            }
        }
        return (false, false)
    }

    /// 바가 실제로 보이는지로 믿는 값을 맞춘다. 새 탭은 설정과 상관없이 바가 보이므로 맞추지 않는다.
    private func sync(_ now: TimeInterval) {
        guard let g = geometry else { return }
        if ChromeBar.forcedNewTab(g) { newTabSeen = true } else if !g.editing { newTabSeen = false }
        let newTab = ChromeBar.newTabLike(g, newTabSeen: newTabSeen)
        if let last = lastPress {
            let waited = now - last.at
            guard waited >= settle else { return }
            if newTab {
                // 새 탭은 설정과 상관없이 바가 보여 확인할 수 없다: 움직임이 끝날 만큼만 기다린다
                if waited >= ChromeBar.verifyWindow { lastPress = nil }
                return
            }
            switch ChromeBar.verdict(last.action, barVisible: g.barVisible, waited: waited) {
            case .took:
                lastPress = nil; misses = 0
            case .wait:
                return
            case .missed where last.action == .show && g.onNewTab && !g.barVisible:
                // 주소창이 빈 탭에서 펼쳤는데 바가 없다: 이 브라우저는 이런 탭에 바를 보여 주지 않는다.
                // 켜 버린 '항상 표시'를 바로 되돌리고, 이런 탭에서는 더 누르지 않는다.
                lastPress = nil; misses = 0
                blankTabNoBar = true
                note("chrome: no bar on a blank new tab here, undoing and not pressing on such tabs")
                press(.hide, now, why: "undo on blank tab")
                return
            case .missed:
                lastPress = nil
                misses += 1
                pauseUntil = now + ChromeBar.backoff(misses: misses)
                note("chrome: \(last.action) did not take, pausing \(Int(ChromeBar.backoff(misses: misses)))s")
                if misses >= 2 { misses = 0 }
            }
        }
        guard !newTab else { return }
        if !checked { checkPinned(g, now); return }
        prefOn = g.barVisible
        if !g.barVisible { shownByUs = false }
    }

    /// 켠 뒤 처음 볼 때 바가 보이면 접는다. 이 앱이 펼쳐 둔 채 끝난 바가 아니면 '항상 표시'였던 것이라, 끌 때 되돌리도록 적어 둔다.
    private func checkPinned(_ g: Geometry, _ now: TimeInterval) {
        checked = true
        prefOn = g.barVisible
        guard g.barVisible else { shownByUs = false; return }
        if shownByUs { note("chrome: left open last time, hiding") }
        else { wasPinned = true; note("chrome: was pinned, hiding (restores when turned off)") }
        press(.hide, now, why: "")
    }

    /// 지금 바로 접는다 (Chrome을 떠났을 때, 켤 때 Chrome이 뒤에 있을 때). 마우스가 어디 있든 보이는 바를 접는다.
    private func collapse() {
        guard let chrome = fixedTarget ?? NSRunningApplication.runningApplications(withBundleIdentifier: browser.id).first else { return }
        attach(chrome.processIdentifier)
        let now = ChromeBar.now
        if let last = lastPress, now - last.at < ChromeBar.verifyWindow {
            // 방금 누른 것을 아직 확인하지 못했다: 모르는 채 누르면 거꾸로 뒤집을 수 있어, 확인할 수 있을 때 다시 본다.
            // 그새 Chrome으로 돌아왔으면(보기가 다시 돌고 있으면) 그쪽에 맡긴다.
            DispatchQueue.main.asyncAfter(deadline: .now() + ChromeBar.verifyWindow + 0.05 - (now - last.at)) { [weak self] in
                guard let self, self.running, self.timer == nil else { return }
                self.collapse()
            }
            return
        }
        geometryAt = now
        geometry = readGeometry()
        sync(now)   // 방금 누른 것을 확인하고, 켠 뒤 처음 보는 것이면 '항상 표시'였는지 확인하고 접는다
        if let last = lastPress {
            guard geometry == nil else { return }   // sync가 이미 다시 눌렀다 (켠 뒤 처음 볼 때)
            if now - last.at >= ChromeBar.verifyWindow { lastPress = nil }   // 못 읽어 확인할 수 없다
        }
        if geometry.map({ canHide($0) }) ?? shownByUs { press(.hide, now, why: "left Chrome") }
    }

    /// 보기 메뉴의 '북마크바 항상 표시'를 누른다. 눌렀으면 true.
    /// why: 기록에 남길 까닭 (어디에 있어서 눌렀는지. 주소나 제목은 남기지 않는다).
    @discardableResult
    private func press(_ a: Action, _ now: TimeInterval, why: String) -> Bool {
        guard var it = menuItem() else {
            note("chrome: menu item not found")
            pauseUntil = max(pauseUntil, now + 10)   // 단축키가 바뀌어 못 찾았다: 매번 메뉴를 다 뒤지지 않게 쉰다
            decider.reset()
            return false
        }
        var enabled = it.value(kAXEnabledAttribute) as? Bool
        if enabled == nil, let fresh = menuItem(fresh: true) { it = fresh; enabled = it.value(kAXEnabledAttribute) as? Bool }
        // Chrome이 이 항목을 꺼 두었다: 눌러도 '눌렸다'고만 하고 아무 일도 하지 않으니 누르지 않고 1초 뒤 다시 본다
        guard enabled != false else {
            if !stalled { stalled = true; note("chrome: menu item disabled by Chrome, waiting") }
            pauseUntil = max(pauseUntil, now + 1)
            decider.reset()
            return false
        }
        if stalled { stalled = false; note("chrome: menu item enabled again") }
        var r = AXUIElementPerformAction(it, kAXPressAction as CFString)
        // 메뉴가 새로 만들어져 전에 찾은 항목이 낡았으면 다시 찾아 누른다. Chrome이 바빠 답이 늦은 것(cannotComplete)은
        // 눌렸을 수도 있어 다시 누르지 않는다 (두 번 뒤집힌다). 바가 움직임을 마친 뒤 실제 모양으로 확인한다.
        if r != .success && r != .cannotComplete, let again = menuItem(fresh: true) { r = AXUIElementPerformAction(again, kAXPressAction as CFString) }
        guard r == .success || r == .cannotComplete else {
            note("chrome: press failed (\(r.rawValue))")
            pauseUntil = max(pauseUntil, now + 1)
            return false
        }
        if r == .cannotComplete { note("chrome: Chrome slow to answer, will check") }
        shownByUs = a == .show
        prefOn = a == .show
        lastPress = (a, now)
        busyUntil = now + 0.05
        decider.reset()
        // Chrome이 바를 다 밀어낼 때까지 기다리지 않고 바로 그 상태로 보고 판단을 이어 간다. 움직임이 끝나면 실제 모양을 다시 읽는다.
        if var g = geometry { g.barBottom = a == .show ? g.toolbarBottom + barHeight : nil; geometry = g }
        note("chrome: \(a)" + (why.isEmpty ? "" : " (\(why))"))
        onPress?(a)
        return true
    }

    /// 보기 메뉴의 '북마크바 항상 표시'. 기본 단축키 ⇧⌘B로 찾고, 그때 이름을 브라우저마다 적어 둔다.
    /// 사용자가 단축키를 바꾸면 적어 둔 이름으로 찾는다 (MenuFind). 메뉴는 읽히는데 못 찾으면 menuMissing.
    private func menuItem(fresh: Bool = false) -> AXUIElement? {
        if let item, !fresh { return item }
        item = nil
        guard let app else { return nil }
        switch MenuFind.find(in: app, standard: .init(char: "B", mods: 1), titleKey: "menuTitle.\(browser.id).bookmarksBar") {
        case .found(let it, _): item = it; setMenuMissing(false); return it
        case .missing: setMenuMissing(true); return nil
        case .unreadable: return nil
        }
    }

    /// 메뉴는 읽히는데 '북마크바 항상 표시'를 못 찾았다 (처음부터 단축키가 바뀌어 있었다). 패널 칸에 '단축키 확인'을 보인다.
    private(set) var menuMissing = false
    private func setMenuMissing(_ v: Bool) { if menuMissing != v { menuMissing = v; ChromeBars.menuStateChanged?() } }

    /// 마우스 아래 맨 앞 창이 무엇인가 (Under).
    func under(_ p: CGPoint, _ g: Geometry) -> Under {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let n = NSWindow.windowNumber(at: NSPoint(x: p.x, y: top - p.y), belowWindowWithWindowNumber: 0)
        guard n > 0, let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(n)) as? [[String: Any]])?.first,
              (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid else { return .other }
        guard let d = info[kCGWindowBounds as String] as? NSDictionary,
              let b = CGRect(dictionaryRepresentation: d as CFDictionary) else { return .popup }
        if ChromeBar.same(b, g.window) { return .browser }
        if (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0, browserWindows().contains(where: { ChromeBar.same($0, b) }) { return .other }
        return .popup
    }

    /// Chrome의 보통 창(탭이 있는 창)들의 테두리. 1초 동안은 전에 읽은 것을 쓴다.
    private func browserWindows() -> [CGRect] {
        let now = ChromeBar.now
        if let c = windowsCache, now - c.at < 1 { return c.frames }
        let frames = (app?.value(kAXWindowsAttribute) as? [AXUIElement] ?? []).compactMap { w -> CGRect? in
            let v = w.values([kAXSubroleAttribute, kAXPositionAttribute, kAXSizeAttribute])
            guard (v[0] as? String) == "AXStandardWindow" else { return nil }
            return axRect(v[1], v[2])
        }
        windowsCache = (now, frames)
        return frames
    }

    /// 켜기 전 상태로 되돌린다: '항상 표시'였으면 다시 켜고, 이 앱이 펼쳐 둔 바는 접는다.
    /// 이번에 건드린 적이 없으면(checked 아님) 지난번에 못 다 한 일(다시 켜기, 펼쳐 둔 채 끝난 바 접기)만 한다.
    private func restore() {
        let touched = checked
        defer { checked = false; lastPress = nil; busyUntil = 0 }
        let want = wasPinned
        guard touched || want || shownByUs else { restorePending = false; return }
        guard AXIsProcessTrusted(),
              let chrome = fixedTarget ?? NSRunningApplication.runningApplications(withBundleIdentifier: browser.id).first else {
            restorePending = want || shownByUs; return
        }
        attach(chrome.processIdentifier)
        var on = touched ? prefOn : (shownByUs ? true : nil)
        // 방금 눌렀으면 바가 아직 움직이는 중이라 읽은 모양을 믿지 않는다 (방금 누른 대로 믿는다)
        let moving = lastPress.map { ChromeBar.now - $0.at < 0.5 } ?? false
        if !moving, let g = readGeometry(), !ChromeBar.newTabLike(g, newTabSeen: newTabSeen) { on = g.barVisible }
        guard let on else { restorePending = want || shownByUs; return }       // 모양을 못 읽었다 (창이 없거나 새 탭): 다음에
        // 못 눌렀으면 (Chrome이 메뉴 항목을 꺼 두었다) 다음에 Chrome이 앞으로 올 때 다시 한다
        if on != want, !press(want ? .show : .hide, ChromeBar.now, why: "restore") { restorePending = true; return }
        wasPinned = false
        shownByUs = false
        restorePending = false
        note(want ? "chrome: restored, pinned" : "chrome: restored, hidden")
    }
}

// MARK: - 메뉴 항목 찾기 (MenuFind)

/// 앱 메뉴에서 항목을 찾는다. 메뉴 이름은 언어마다 달라 기본 단축키로 찾고, 찾으면 그 이름을 적어 둔다.
/// 사용자가 단축키를 바꾸면(시스템 설정 > 키보드 > 단축키) 적어 둔 이름으로 찾는다. 이름을 적어 둔 뒤에는 이름을 먼저 본다:
/// 기본 단축키를 다른 메뉴에 준 경우 그 메뉴를 누르지 않게. 언어를 바꿔 이름이 안 맞으면 다시 기본 단축키로 찾아 새로 적는다.
enum MenuFind {
    /// 단축키. mods는 손쉬운 사용 API 값: 1 ⇧, 2 ⌥, 4 ⌃, 8 ⌘ 없음 (0 = ⌘만).
    struct Shortcut: Equatable {
        var char: String
        var mods: Int
        var virtualKey: Int? = nil        // 글자가 아닌 키(F 키, 화살표)는 키 번호로 온다
        static func == (a: Shortcut, b: Shortcut) -> Bool { a.char.uppercased() == b.char.uppercased() && a.mods == b.mods && a.virtualKey == b.virtualKey }
        var flags: CGEventFlags {
            var f: CGEventFlags = mods & 8 == 0 ? .maskCommand : []
            if mods & 1 != 0 { f.insert(.maskShift) }
            if mods & 2 != 0 { f.insert(.maskAlternate) }
            if mods & 4 != 0 { f.insert(.maskControl) }
            return f
        }
    }
    enum Result { case found(AXUIElement, Shortcut?), missing, unreadable }

    /// 고르기 (화면을 읽지 않는 부분이라 자동 시험으로 확인한다). 고른 자리와 새로 적을 이름.
    static func choose(_ items: [(title: String, keys: Shortcut?)], standard: Shortcut, learned: String?) -> (index: Int, learn: String?)? {
        if let learned, let i = items.firstIndex(where: { $0.title == learned }) { return (i, nil) }
        if let i = items.firstIndex(where: { $0.keys == standard }) { return (i, items[i].title.isEmpty ? nil : items[i].title) }
        return nil
    }

    static func find(in app: AXUIElement, standard: Shortcut, titleKey: String) -> Result {
        guard let bar = app.element(kAXMenuBarAttribute) else { return .unreadable }
        var els: [AXUIElement] = []
        var items: [(title: String, keys: Shortcut?)] = []
        for top in bar.children { for menu in top.children { for it in menu.children {
            let v = it.values([kAXTitleAttribute, "AXMenuItemCmdChar", "AXMenuItemCmdModifiers", "AXMenuItemCmdVirtualKey"])
            let ch = v[1] as? String, vk = (v[3] as? NSNumber)?.intValue
            let keys = (ch?.isEmpty == false || vk != nil) ? Shortcut(char: ch ?? "", mods: (v[2] as? NSNumber)?.intValue ?? 0, virtualKey: ch?.isEmpty == false ? nil : vk) : nil
            els.append(it); items.append(((v[0] as? String) ?? "", keys))
        } } }
        guard !items.isEmpty else { return .unreadable }
        guard let pick = choose(items, standard: standard, learned: UserDefaults.standard.string(forKey: titleKey)) else { return .missing }
        if let t = pick.learn { UserDefaults.standard.set(t, forKey: titleKey) }
        return .found(els[pick.index], items[pick.index].keys)
    }

    /// 지금 키보드(영문 자판)에서 이 글자를 치는 키 번호
    static func keyCode(for char: String) -> CGKeyCode? {
        guard let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        let want = char.lowercased()
        return data.withUnsafeBytes { raw -> CGKeyCode? in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            for code in 0..<128 {
                var dead: UInt32 = 0, len = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let r = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                                       OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
                if r == noErr, len > 0, String(utf16CodeUnits: chars, count: len).lowercased() == want { return CGKeyCode(code) }
            }
            return nil
        }
    }

    /// 단축키를 키 입력으로 보낸다: 수정키를 누르고, 키를 눌렀다 떼고, 수정키를 거꾸로 뗀다. to를 주면 그 앱에만.
    @discardableResult
    static func send(_ s: Shortcut, to pid: pid_t?) -> Bool {
        guard let code = s.virtualKey.map({ CGKeyCode($0) }) ?? keyCode(for: s.char) else { return false }
        let source = CGEventSource(stateID: .hidSystemState)
        let mods: [(CGKeyCode, CGEventFlags)] = [(55, .maskCommand), (56, .maskShift), (58, .maskAlternate), (59, .maskControl)]
            .filter { s.flags.contains($0.1) }
        var steps: [(CGKeyCode, Bool, CGEventFlags)] = []
        var held: CGEventFlags = []
        for m in mods { held.insert(m.1); steps.append((m.0, true, held)) }
        steps += [(code, true, held), (code, false, held)]
        for m in mods.reversed() { held.remove(m.1); steps.append((m.0, false, held)) }
        for (c, down, f) in steps {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: c, keyDown: down) else { continue }
            e.flags = f
            if let pid { e.postToPid(pid) } else { e.post(tap: .cghidEventTap) }
        }
        return true
    }
}

// MARK: - 브라우저마다 엔진 하나 (ChromeBars)

/// 브라우저마다 엔진(ChromeBar)을 하나씩 둔다. 목록은 없다: Chrome 기반 브라우저가 떠 있거나 앞으로 오면 그때 엔진을 만든다.
/// 켜고 끄기와 기다리는 시간은 여기서 정해 두고, 나중에 만드는 엔진에도 같게 준다.
final class ChromeBars {
    /// 어느 엔진이 메뉴를 못 찾거나 다시 찾았을 때 (패널을 다시 그린다)
    static var menuStateChanged: (() -> Void)?
    /// 메뉴는 읽히는데 '북마크바 항상 표시'를 못 찾은 브라우저가 있다
    var menuMissing: Bool { engines.contains { $0.menuMissing } }
    private(set) var engines: [ChromeBar] = []
    private var enabled = false
    private var rest = ChromeBar.ShowSpeed.quick.rest
    private var hideDelay = ChromeBar.HideSpeed.quick.delay
    private var watch: NSObjectProtocol?

    /// 앱을 켤 때: 지난번에 되돌릴 일을 남긴 브라우저와 지금 떠 있는 브라우저의 엔진을 만들고, 그 뒤로는 앞으로 오는 앱을 본다.
    func setup(enabled on: Bool) {
        enabled = on
        for id in ChromeBar.savedIDs() { add(ChromeBar.browser(id: id)) }
        for app in NSWorkspace.shared.runningApplications where ChromeBar.isBrowser(app) { add(ChromeBar.browser(for: app)) }
        guard watch == nil else { return }
        watch = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  ChromeBar.isBrowser(app), let b = self.add(ChromeBar.browser(for: app)) else { return }
            b.frontChanged()   // 새 엔진은 이 브라우저가 앞으로 온 알림을 받기 전에 생겼다
        }
    }

    /// 엔진을 만든다. 이미 있으면 nil.
    @discardableResult
    private func add(_ br: ChromeBar.Browser) -> ChromeBar? {
        guard !br.id.isEmpty, !engines.contains(where: { $0.browser.id == br.id }) else { return nil }
        let b = ChromeBar(browser: br)
        b.decider.rest = rest; b.decider.hideDelay = hideDelay
        engines.append(b)
        ChromeBar.installed = true
        b.setup(enabled: enabled)
        return b
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        for b in engines { if on { b.start() } else { b.stop() } }
    }

    func setSpeeds(rest r: TimeInterval, hideDelay h: TimeInterval) {
        rest = r; hideDelay = h
        for b in engines { b.decider.rest = r; b.decider.hideDelay = h }
    }

    /// 끝낼 때. restore면 켜기 전 상태로 되돌린다.
    func stopAll(restore: Bool) { for b in engines { b.stop(restore: restore) } }
}

// MARK: - 시연 (--chrome-demo)

extension ChromeBar {
    /// 실제 Chrome 창에서 정해 둔 마우스 경로로 펼치고 접기를 해 보고 걸린 시간을 잰다.
    /// 진짜 마우스는 움직이지 않고, 가짜 위치를 엔진에 준다. 끝나면 시작 전 상태로 되돌린다. 손쉬운 사용 권한이 있는 곳에서 실행한다.
    static func runDemo(_ b: Browser = .chrome) {
        guard AXIsProcessTrusted() else { print("손쉬운 사용 권한이 없어요"); exit(1) }
        guard let chrome = NSRunningApplication.runningApplications(withBundleIdentifier: b.id).first else { print("\(b.name) 앱이 꺼져 있어요"); exit(1) }
        let e = ChromeBar(browser: b)
        e.requireFront = false; e.remember = false; e.fixedTarget = chrome
        e.attach(chrome.processIdentifier)
        guard let g0 = e.readGeometry() else { print("\(b.name) 창 위쪽을 못 읽었어요"); exit(1) }
        if ChromeBar.forcedNewTab(g0) { print("새 탭 페이지예요. 다른 페이지에서 해 주세요"); exit(1) }
        let hide = e.decider.hideDelay
        let barH = g0.barBottom.map { $0 - g0.toolbarBottom } ?? 34
        let w = g0.window
        let tb = g0.toolbarBottom, barBottom = tb + barH
        // 탭 줄: 창 위 끝에서 14pt. 주소창 줄이 창 위 끝에 붙은 창(Aside)은 그 줄 위 끝 topGap 안
        let tabY = min(w.minY + 14, g0.toolbarTop + topGap - 4)
        let topY = tb - 18, barY = tb + barH / 2, pageY = barBottom + 80, dipY = barBottom + 30, aboveY = w.minY - 12
        // 탭 사이드바 (Aside): 사이드바 가운데, 주소창 줄 아래 끝보다 10pt 아래 (오가는 길이 페이지를 오래 지나지 않게)
        let sideX = g0.toolbarSpan.map { s in s.lowerBound - w.minX >= w.maxX - s.upperBound ? (w.minX + s.lowerBound) / 2 : (s.upperBound + w.maxX) / 2 }
        let sideY = tb + 10
        print("주소창 줄 \(Int(g0.toolbarTop - w.minY))~\(Int(tb - w.minY))pt, 바 \(g0.barVisible ? "보임" : "숨김") (높이 \(Int(barH))pt), 접기 전 \(hide)초"
              + (sideX == nil ? "" : ", 탭 사이드바 있음"))

        // 모든 높이에서 맨 앞 창이 이 창인 가로 위치를 찾는다 (다른 창에 가려 있으면 엔진이 건너뛰므로). 주소창 줄의 가로 범위 안에서.
        var found: CGFloat?
        search: for dx in stride(from: CGFloat(0), through: w.width / 2 - 60, by: 40) {
            for cx in [w.midX + dx, w.midX - dx] where (g0.toolbarSpan?.contains(cx) ?? true)
                && [topY, barY, pageY, dipY, tabY].allSatisfy({ e.under(CGPoint(x: cx, y: $0), g0) == .browser }) {
                found = cx; break search
            }
        }
        guard let x = found else { print("\(b.name) 창 위쪽이 다른 창에 가려 있어요"); exit(1) }
        if let sideX, e.under(CGPoint(x: sideX, y: sideY), g0) != .browser { print("\(b.name) 탭 사이드바가 다른 창에 가려 있어요"); exit(1) }

        // 가짜 마우스: from에서 to까지 일정한 빠르기로 곧게 움직이고 멈춘다
        var from = CGPoint(x: x, y: pageY), to = from, moveStart = now, moveDur: TimeInterval = 0
        func position(_ t: TimeInterval) -> CGPoint {
            let k = moveDur > 0 ? min(1, max(0, (t - moveStart) / moveDur)) : 1
            return CGPoint(x: from.x + (to.x - from.x) * CGFloat(k), y: from.y + (to.y - from.y) * CGFloat(k))
        }
        e.pointer = { position(now) }
        e.buttonsDown = { false }

        enum Ref { case none, arrival, crossBar, leave }
        struct Step {
            let name: String; let y: CGFloat; let speed: CGFloat; let hold: TimeInterval; let expect: Bool; let ref: Ref; let slide: Bool
            var leave = false   // 다른 앱으로 간 것처럼 보기를 멈춘다 (마지막 단계에만)
            var x: CGFloat? = nil   // 가로로도 움직일 때 (탭 사이드바)
        }
        var steps = [
            Step(name: "페이지에서 시작", y: pageY, speed: 0, hold: 0.6, expect: false, ref: .none, slide: false),
            Step(name: "주소창 줄과 탭 줄을 빠르게 지나 창 위로 (1500pt/초)", y: aboveY, speed: 1500, hold: 0.25, expect: false, ref: .none, slide: false),
            Step(name: "다시 빠르게 페이지로 (1500pt/초)", y: pageY, speed: 1500, hold: 0.3, expect: false, ref: .none, slide: false),
            Step(name: "탭 줄로 천천히 올라가 멈춤 (250pt/초): 펼치지 않는다", y: tabY, speed: 250, hold: 0.5, expect: false, ref: .none, slide: false),
            Step(name: "페이지로 내려감", y: pageY, speed: 900, hold: 0.2, expect: false, ref: .none, slide: false),
            Step(name: "탭으로 가다 주소창 줄에서 0.2초 섬: 펼치지 않는다", y: topY, speed: 900, hold: 0.2, expect: false, ref: .none, slide: false),
            Step(name: "이어서 탭 줄로", y: tabY, speed: 600, hold: 0.5, expect: false, ref: .none, slide: false),
            Step(name: "주소창 줄로 내려와 멈춤 (900pt/초)", y: topY, speed: 900, hold: 0.75, expect: true, ref: .arrival, slide: true),
            Step(name: "펼친 바 위로 내려옴", y: barY, speed: 300, hold: 0.3, expect: true, ref: .none, slide: false),
            Step(name: "바 아래로 살짝 지나침 (900pt/초)", y: dipY, speed: 900, hold: 0.1, expect: true, ref: .none, slide: false),
            Step(name: "바로 돌아옴: 그대로 둔다", y: barY, speed: 900, hold: hide + 0.3, expect: true, ref: .none, slide: false),
            Step(name: "탭 줄로 올라감: 그대로 둔다", y: tabY, speed: 600, hold: hide + 0.3, expect: true, ref: .none, slide: false),
            Step(name: "창 위 메뉴 막대로 나감: 그대로 둔다", y: aboveY, speed: 600, hold: hide + 0.3, expect: true, ref: .none, slide: false),
            Step(name: "바 아래 페이지로 빠르게 내려감 (1500pt/초)", y: pageY, speed: 1500, hold: hide + 0.4, expect: false, ref: .crossBar, slide: true),
            Step(name: "주소창 줄로 올라가 멈춤 (900pt/초)", y: topY, speed: 900, hold: 0.75, expect: true, ref: .arrival, slide: false),
            Step(name: "주소창 줄에 둔 채 다른 앱으로 감", y: topY, speed: 0, hold: 0.8, expect: false, ref: .leave, slide: false, leave: true),
        ]
        // 탭 사이드바 (Aside): 접혀 있을 때 사이드바에 멈춰도 펼치지 않고, 펼친 바는 사이드바로 가도 그대로 둔다
        if let sideX {
            if let i = steps.firstIndex(where: { $0.name == "이어서 탭 줄로" }) {
                steps.insert(Step(name: "탭 사이드바로 가서 멈춤: 펼치지 않는다", y: sideY, speed: 600, hold: 0.5, expect: false, ref: .none, slide: false, x: sideX), at: i + 1)
            }
            if let i = steps.firstIndex(where: { $0.name == "탭 줄로 올라감: 그대로 둔다" }) {
                steps.insert(Step(name: "탭 사이드바로 감: 그대로 둔다", y: sideY, speed: 600, hold: hide + 0.3, expect: true, ref: .none, slide: false, x: sideX), at: i + 1)
            }
        }

        var passed = 0, refTime: TimeInterval?, refLabel = ""
        var latencies: [String] = []
        var slideWanted = false

        /// Chrome이 바를 미는 움직임: 누른 뒤 바 높이를 0.008초마다 잰다.
        func sampleSlide(_ a: Action, start: TimeInterval) {
            var done: TimeInterval?
            func sample(_ k: Int) {
                let h = e.readGeometry().map { g in g.barBottom.map { $0 - g.toolbarBottom } ?? 0 } ?? -1
                let t = now - start
                if done == nil && (a == .show ? h >= barH - 0.5 : h <= 0.5) { done = t }
                if done == nil && k < 40 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { sample(k + 1) } }
                else { print(String(format: "      Chrome이 바를 %@ 데 %.3f초", a == .show ? "다 펼치는" : "다 접는", done ?? t)) }
            }
            sample(0)
        }
        e.onPress = { a in
            let t = now
            if let refTime {
                let line = String(format: "%@ 뒤 %.3f초", refLabel, t - refTime)
                print("      → \(a == .show ? "펼침" : "접음") (\(line))")
                latencies.append("\(a == .show ? "펼침" : "접음"): \(line)")
            } else {
                print("      → \(a == .show ? "펼침" : "접음")")
            }
            if slideWanted { slideWanted = false; sampleSlide(a, start: t) }
        }

        func run(_ i: Int) {
            guard i < steps.count else { finish(); return }
            let s = steps[i]
            let t = now
            from = position(t); to = CGPoint(x: s.x ?? x, y: s.y)
            moveDur = s.speed > 0 ? TimeInterval(hypot(to.x - from.x, to.y - from.y) / s.speed) : 0
            moveStart = t
            slideWanted = s.slide
            switch s.ref {
            case .none: refTime = nil
            case .arrival: refTime = t + moveDur; refLabel = "멈춘"
            case .crossBar: refTime = t + TimeInterval((barBottom + e.leaveMargin - from.y) / s.speed); refLabel = "바 아래 끝을 지난"
            case .leave: refTime = t; refLabel = "다른 앱으로 간"
            }
            print(s.name)
            if s.leave { e.leaveChrome() }
            DispatchQueue.main.asyncAfter(deadline: .now() + moveDur + s.hold) {
                let shown = e.readGeometry()?.barVisible ?? false
                let ok = shown == s.expect
                if ok { passed += 1 }
                print("      바 \(shown ? "보임" : "숨김")  \(ok ? "맞음" : "틀림 (기대: \(s.expect ? "보임" : "숨김"))")")
                run(i + 1)
            }
        }
        func finish() {
            e.stop()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                let shown = e.readGeometry()?.barVisible ?? false
                let back = shown == g0.barVisible
                print("되돌림: 바 \(shown ? "보임" : "숨김") \(back ? "(시작 전과 같음)" : "(시작 전과 다름!)")")
                print("시연 \(steps.count)단계 중 \(passed)단계 맞음")
                latencies.forEach { print("  \($0)") }
                exit(passed == steps.count && back ? 0 : 1)
            }
        }
        e.start()
        run(0)
    }
}
