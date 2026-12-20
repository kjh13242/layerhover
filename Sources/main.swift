// Layerhover — Figma 데스크톱 앱에서 접어 두거나(Minimize UI) 숨긴(Show/Hide UI) 패널을,
// 마우스가 화면 끝에 닿으면 펼치고 패널을 벗어나면 다시 접어 주는 메뉴 막대 앱.
//
// 동작 원리: macOS 손쉬운 사용(Accessibility) API로 Figma 창 안의
// "Expand UI" / "Minimize UI" 버튼을 직접 누르거나, UI를 숨긴 화면에는 ⌘\\ 키를 보낸다. 패널의 실제 상태와
// 폭을 읽기 때문에 추측이 없고, 분할 화면에서도 마우스가 있는 쪽만 반응한다.

import AppKit
import ApplicationServices
import ServiceManagement
import SwiftUI
import Combine
import Carbon

let figmaBundleID = "com.figma.Desktop"
/// 화면 언어: 설정 > 일반 > 언어 (자동이면 macOS 언어를 따른다). 바꾸면 앱이 다시 시작해 적용한다.
let appLanguage = UserDefaults.standard.string(forKey: "appLanguage") ?? "auto"
let isKorean = appLanguage == "auto" ? (Locale.preferredLanguages.first ?? "en").hasPrefix("ko") : appLanguage == "ko"
func L(_ ko: String, _ en: String) -> String { isKorean ? ko : en }

let args = CommandLine.arguments
let verbose = args.contains("--verbose") || args.contains("--simulate")
/// 화면 확인용: LAYERHOVER_UI_PREVIEW=1 로 켜면 손쉬운 사용 권한 없이도 아이콘, 패널, 환영 창을 권한이 있는 것처럼 보여 준다.
/// Figma를 다루는 동작(패널 꺼내기, 단축키)은 돌리지 않는다. 설치된 앱과 함께 켜도 서로 부딪히지 않는다.
let uiPreview = ProcessInfo.processInfo.environment["LAYERHOVER_UI_PREVIEW"] == "1"
func uiTrusted() -> Bool { uiPreview || AXIsProcessTrusted() }
/// 파일이 바뀐 시각. FileManager.attributesOfItem 보다 훨씬 가볍다 (속성 사전을 만들지 않는다). 없으면 nil.
func fileModified(_ path: String) -> Date? {
    var st = stat()
    guard stat(path, &st) == 0 else { return nil }
    return Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec) + TimeInterval(st.st_mtimespec.tv_nsec) / 1e9)
}

/// 손쉬운 사용 권한 여부. 0.04초 확인마다 여러 곳에서 묻는데 한 번에 권한 확인을 거치므로, 2초 동안은 지난 답을 쓴다.
/// (권한이 바뀌는 것은 드물고, 2초 늦게 알아도 된다. 권한을 받고 다시 켜는 감시는 따로 바로 묻는다.)
enum AXTrust {
    private static var cached = false, at: TimeInterval = -10
    static var ok: Bool {
        let now = ProcessInfo.processInfo.systemUptime
        if now - at > 2 { cached = AXIsProcessTrusted(); at = now }
        return cached
    }
}
/// 날씨 장면 시험용 (화면 확인 모드에서만): LAYERHOVER_UI_PREVIEW=1 LAYERHOVER_WEATHER_DEMO=1 로 켜면
/// 위치, 날씨를 받지 않고 8개 장면을 예시 온도와 함께 6초씩 돌려 보여 준다. 설치된 앱과 함께 켜 둘 수 있다.
let weatherDemo = uiPreview && ProcessInfo.processInfo.environment["LAYERHOVER_WEATHER_DEMO"] == "1"
var weatherDemoScene: (mark: String, temp: Int) = ("wx-clear", 24)
// 문제가 생겼을 때 원인을 볼 수 있게 동작 기록을 ~/Library/Logs/Layerhover.log 에 남긴다.
// 1MB를 넘으면 Layerhover.old.log 로 옮기고 새로 시작한다.
let logFile: FileHandle? = {
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs")
    let url = dir.appendingPathComponent("Layerhover.log")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 1_000_000 {
        let old = dir.appendingPathComponent("Layerhover.old.log")
        try? FileManager.default.removeItem(at: old)
        try? FileManager.default.moveItem(at: url, to: old)
    }
    if !FileManager.default.fileExists(atPath: url.path) {
        FileManager.default.createFile(atPath: url.path, contents: nil)
    }
    let handle = try? FileHandle(forWritingTo: url)
    _ = try? handle?.seekToEnd()
    return handle
}()
let logFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "MM-dd HH:mm:ss.SS"
    return f
}()

var logBytes = 0
func log(_ s: @autoclosure () -> String) {
    let line = logFormatter.string(from: Date()) + " " + s() + "\n"
    guard let data = line.data(using: .utf8) else { return }
    logFile?.write(data)
    // 켜 둔 채로도 1MB를 넘지 않게: 넘으면 내용을 비우고 새로 시작한다 (지난 내용은 old 파일로 옮긴다).
    logBytes += data.count
    if logBytes > 200_000 {
        logBytes = 0
        if let size = try? logFile?.seekToEnd(), size > 1_000_000 {
            let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs")
            try? FileManager.default.removeItem(at: dir.appendingPathComponent("Layerhover.old.log"))
            try? FileManager.default.copyItem(at: dir.appendingPathComponent("Layerhover.log"),
                                              to: dir.appendingPathComponent("Layerhover.old.log"))
            try? logFile?.truncate(atOffset: 0)
        }
    }
    if verbose { FileHandle.standardError.write(data) }
}

/// 같은 내용이 반복되면 0.5초에 한 번만 남긴다.
var lastTrace: (String, TimeInterval) = ("", 0)
func trace(_ s: String) {
    let now = ProcessInfo.processInfo.systemUptime
    if s == lastTrace.0 && now - lastTrace.1 < 0.5 { return }
    lastTrace = (s, now)
    log(s)
}

// MARK: - 손쉬운 사용 API 도우미

extension AXUIElement {
    func value(_ name: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(self, name as CFString, &v) == .success ? v : nil
    }
    func element(_ name: String) -> AXUIElement? {
        guard let v = value(name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    var role: String { value(kAXRoleAttribute) as? String ?? "" }
    var desc: String { value(kAXDescriptionAttribute) as? String ?? "" }
    var children: [AXUIElement] { value(kAXChildrenAttribute) as? [AXUIElement] ?? [] }
    var domID: String { value("AXDOMIdentifier") as? String ?? "" }
    var domClasses: [String] { value("AXDOMClassList") as? [String] ?? [] }
    /// 여러 속성을 요청 하나로 묻는다. Figma(Electron)는 요청마다 드는 비용이 커서, 한 요소의 속성을 하나씩 물을 때보다
    /// 한 번에 묻는 편이 훨씬 싸다 (같은 화면 구조 읽기에서 요청 수 3분의 1, Figma 본체 CPU 57%↓). 없는 속성, 실패는 nil.
    func values(_ names: [String]) -> [AnyObject?] {
        var out: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(self, names as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &out) == .success,
              let arr = out as? [AnyObject], arr.count == names.count else { return Array(repeating: nil, count: names.count) }
        return arr.map { v in
            if v is NSNull { return nil }
            if CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetType(v as! AXValue) == .axError { return nil }
            return v
        }
    }
    /// 화면 구조를 걸을 때 쓰는 네 가지(역할, DOM 클래스, DOM id, 자식)를 요청 하나로.
    var snap: AXSnap {
        let v = values([kAXRoleAttribute, "AXDOMClassList", "AXDOMIdentifier", kAXChildrenAttribute])
        return AXSnap(role: v[0] as? String ?? "", classes: v[1] as? [String] ?? [], id: v[2] as? String ?? "",
                      children: v[3] as? [AXUIElement] ?? [])
    }
    var frame: CGRect? {
        let v = values([kAXPositionAttribute, kAXSizeAttribute])
        return axRect(v[0], v[1])
    }
    @discardableResult func press() -> Bool {
        AXUIElementPerformAction(self, kAXPressAction as CFString) == .success
    }
}

func hasClass(_ classes: [String], _ part: String) -> Bool { classes.contains { $0.contains(part) } }

/// 한 요소의 역할, DOM 클래스, DOM id, 자식 (AXUIElement.snap 으로 한 번에 읽는다)
struct AXSnap { let role: String; let classes: [String]; let id: String; let children: [AXUIElement] }
/// 위치, 크기 값 두 개를 사각형으로. 어느 하나라도 없으면 nil.
func axRect(_ p: AnyObject?, _ s: AnyObject?) -> CGRect? {
    guard let p, let s, CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
    var pt = CGPoint.zero, sz = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &pt)
    AXValueGetValue(s as! AXValue, .cgSize, &sz)
    return CGRect(origin: pt, size: sz)
}
func axElement(_ v: AnyObject?) -> AXUIElement? {
    guard let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
}

// MARK: - Figma 화면 구조 읽기

/// 파일 하나(분할 화면이면 한쪽)의 패널 상태.
struct PaneLayout {
    var expandButton: AXUIElement?    // UI가 접혀 있을 때만 있는 "Expand UI" 버튼
    var minimizeButton: AXUIElement?  // UI가 펼쳐져 있을 때의 "Minimize UI" 버튼
    var leftPanel: CGRect?            // 펼쳐진 왼쪽 패널
    var rightPanel: CGRect?           // 펼쳐진 오른쪽 패널
    var toolbar: CGRect?              // 아래쪽 가운데 도구 막대
    var filePill: CGRect?             // UI가 접혀 있을 때 왼쪽 위의 파일 이름 칸 (페이지 버튼을 그 아래 같은 폭으로 둔다)
    var floating = false              // 메뉴, 팝업, 색상 선택기 같은 떠 있는 UI가 열려 있음
    var menuElsewhere = false         // 떠 있는 층(web_stacking) 밖에서 메뉴를 찾음 (빠른 확인으로는 못 보는 자리)
    var stackParent: AXUIElement?     // 떠 있는 층들의 부모. 0.5초마다 이 아래만 빠르게 본다
    var loaded = false                // 편집 화면의 패널 구조가 만들어져 있음 (로딩 중이 아님)
    /// 팝업(메뉴, 대화상자)이 열려 나머지 화면이 손쉬운 사용에서 가려졌다. Figma 126의 팝업은 aria-modal 이라
    /// Chrome 엔진이 그동안 패널과 버튼을 내보내지 않는다. 이때는 패널 상태를 알 수 없으니 판단을 미룬다.
    var modal = false
    var isMinimized: Bool { expandButton != nil }
    var isExpanded: Bool { leftPanel != nil }
    var isHidden: Bool { !modal && !isMinimized && !isExpanded }  // ⌘\ 로 UI 전체를 숨긴 상태
}

/// 왼쪽 패널 페이지 목록의 한 줄.
struct PageRow {
    let title: String
    let divider: Bool
    let active: Bool
    let element: AXUIElement
}

/// 페이지를 가리키는 값. 이름이 같은 페이지가 있을 수 있어 목록 안 순서도 함께 기억한다.
struct PageEntry: Hashable {
    let title: String
    let index: Int
    var label: String { title.trimmingCharacters(in: .whitespaces) }
}

/// 파일 하나의 페이지 목록과 이동 기록.
final class PageBook {
    var pages: [PageEntry] = []
    var current: PageEntry?
    var back: [PageEntry] = []
    var forward: [PageEntry] = []
    var recent: [PageEntry] = []    // 최근에 간 페이지, 가장 최근이 앞
    var fromDisk = false            // 지난번에 저장해 둔 값 (아직 패널에서 다시 확인하지 않음)
    var ids: [String: String] = [:] // 파일 주소의 페이지 번호(node-id) → 페이지 이름. 가 본 페이지마다 하나씩 배운다

    /// 파일별로 저장해 두는 값: 페이지 목록, 지금 페이지, 최근 페이지 (순서 번호)
    var saved: [String: Any] {
        ["pages": pages.map(\.title), "current": current?.index ?? -1, "recent": recent.map(\.index),
         "ids": ids, "at": Date().timeIntervalSince1970]
    }
    convenience init?(saved d: [String: Any]) {
        guard var titles = d["pages"] as? [String], !titles.isEmpty else { return nil }
        self.init()
        // 1.3.0까지는 목록이 통째로 두 번 저장되는 문제가 있었다. 앞 절반과 뒤 절반이 같으면 절반만 쓴다.
        let half = titles.count / 2
        let doubled = titles.count % 2 == 0 && half > 0 && Array(titles[..<half]) == Array(titles[half...])
        if doubled { titles = Array(titles[..<half]) }
        func fix(_ i: Int) -> Int { doubled ? i % half : i }
        pages = titles.enumerated().map { PageEntry(title: $1, index: $0) }
        if let c = d["current"] as? Int, pages.indices.contains(fix(c)), c >= 0 { current = pages[fix(c)] }
        var seen = Set<Int>()
        recent = (d["recent"] as? [Int] ?? []).map(fix).filter { pages.indices.contains($0) && seen.insert($0).inserted }
            .map { pages[$0] }
        ids = d["ids"] as? [String: String] ?? [:]
        fromDisk = true
    }

    /// 뒤로, 앞으로 기록은 50개까지만 둔다.
    func trimHistory() {
        if back.count > 50 { back.removeFirst(back.count - 50) }
        if forward.count > 50 { forward.removeFirst(forward.count - 50) }
    }

    func noteVisit(_ e: PageEntry) {
        recent.removeAll { $0 == e }
        recent.insert(e, at: 0)
        if recent.count > 8 { recent.removeLast() }
    }

    /// 목록이 바뀌었을 수 있으니 이름과 순서로 지금 목록의 페이지를 다시 찾는다.
    func resolve(_ e: PageEntry) -> PageEntry? {
        let same = pages.filter { $0.title == e.title }
        return same.min { abs($0.index - e.index) < abs($1.index - e.index) }
    }
}

enum FigmaReader {
    /// 파일 주소(…?node-id=6312-52872&…)에 들어 있는 지금 페이지 번호. 패널이 접혀 있어도 읽힌다.
    /// 읽기만 한다. (이 주소를 열어서 이동하면 파일 탭을 새로 불러오므로 이동에는 쓰지 않는다)
    static func pageID(of webArea: AXUIElement) -> String? {
        guard let url = webArea.value("AXURL") as? URL,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        return items.first { $0.name == "node-id" }?.value
    }

    /// 펼쳐진 왼쪽 패널에서 페이지 목록을 읽는다. 패널이 접혀 있으면 nil.
    /// 레이어 목록, 캔버스, 접근성용 문서 트리처럼 큰 부분은 건너뛴다.
    /// 파일 주소(https://www.figma.com/design/<고유값>/이름)의 고유값. 이름이 같은 파일도 서로 다르다.
    static func fileID(of webArea: AXUIElement) -> String? {
        guard let url = webArea.value("AXURL") as? URL, url.host?.hasSuffix("figma.com") == true else { return nil }
        let parts = url.pathComponents   // ["/", "design", "<고유값>", "이름"]
        return parts.count > 2 ? parts[2] : nil
    }

    static func pageRows(in webArea: AXUIElement) -> [PageRow]? {
        var budget = 3000
        var rows: [PageRow] = []
        var listDone = false
        /// "Ready for dev" 같은 상태 아이콘의 이름이 제목 뒤에 붙어 나온다.
        func cleanTitle(_ button: AXUIElement, _ children: [AXUIElement]) -> String {
            var title = button.value(kAXTitleAttribute) as? String ?? ""
            for c in children {
                let cv = c.values([kAXRoleAttribute, kAXChildrenAttribute, kAXDescriptionAttribute])
                let kids = cv[1] as? [AXUIElement] ?? []
                guard (cv[0] as? String) == "AXImage" || !kids.isEmpty else { continue }
                for d in [cv[2] as? String ?? ""] + kids.map(\.desc) where !d.isEmpty && title.hasSuffix(" " + d) {
                    title = String(title.dropLast(d.count + 1))
                }
            }
            return title
        }
        /// Figma 126의 페이지 표 한 줄(AXRow → 칸 → … → AXButton)에서 누를 버튼을 찾는다.
        func rowButton(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
            guard depth <= 5 else { return nil }
            let n = e.snap
            if n.role == "AXButton" { return e }
            for c in n.children { if let hit = rowButton(c, depth + 1) { return hit } }
            return nil
        }
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth <= 40, budget > 0, !listDone else { return }
            budget -= 1
            let n = e.snap
            // 표는 같은 칸을 줄(AXRow)로 한 번, 열(AXColumn)로 한 번 더 내보낸다. 열 쪽은 건너뛴다.
            if n.role == "AXColumn" { return }
            let classes = n.classes
            let id = n.id
            if id == "fullscreen-root" || id == "hidden-input-activedescendant" { return }
            if hasClass(classes, "web_stacking--layer") || hasClass(classes, "properties_panel--drillDownContainer")
                || hasClass(classes, "positioned_design_toolbelt") { return }
            if hasClass(classes, "pageRowButton") {
                if rows.contains(where: { CFEqual($0.element, e) }) { return }  // 같은 줄이 두 번 잡히지 않게
                rows.append(PageRow(title: cleanTitle(e, n.children), divider: hasClass(classes, "Divider"),
                                    active: hasClass(classes, "pageRowActive"), element: e))
                return
            }
            // Figma 126: 이름표가 없어져서 "Pages" 머리말과 같은 칸에 든, 머리말 뒤의 첫 표를 페이지 목록으로 본다.
            // 머리말은 찾기 버튼(id canvas-search-icon-button)을 품고 있어 언어와 상관없이 알아볼 수 있다.
            // 페이지 칸을 접어 두었으면 그 칸에 표가 없으니, 뒤에 오는 레이어 표를 잘못 잡지 않고 그만둔다.
            if let h = n.children.firstIndex(where: { c in
                let s = c.snap
                return s.role == "AXHeading" && s.children.contains { $0.snap.id == "canvas-search-icon-button" }
            }) {
                for sibling in n.children[(h + 1)...] {
                    if let table = findTable(sibling, 0) { collect(table); break }
                }
                listDone = true
                return
            }
            for c in n.children { walk(c, depth + 1) }
            if hasClass(classes, "pagesList") { listDone = true }
        }
        func findTable(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
            guard depth <= 8, budget > 0 else { return nil }
            budget -= 1
            let n = e.snap
            if n.role == "AXTable" { return e }
            if n.role == "AXRow" || n.role == "AXButton" { return nil }
            for c in n.children { if let hit = findTable(c, depth + 1) { return hit } }
            return nil
        }
        func collect(_ table: AXUIElement) {
            for row in table.snap.children where row.snap.role == "AXRow" {
                guard let button = rowButton(row, 0) else { continue }
                let v = button.values([kAXDescriptionAttribute, "AXARIACurrent"])
                let title = cleanTitle(button, button.snap.children)
                // 구분선은 버튼 설명이 "Page divider" 처럼 제목과 같다 (보통 페이지는 설명이 비어 있다).
                let desc = v[0] as? String ?? ""
                // 지금 페이지는 aria-current="page" 로 표시된다.
                rows.append(PageRow(title: title, divider: !desc.isEmpty && desc == title,
                                    active: (v[1] as? String) == "page", element: button))
            }
        }
        walk(webArea, 0)
        return rows.isEmpty ? nil : rows
    }

    /// 창 안의 웹 화면(탭 막대, 파일 편집 화면)을 찾는다. 웹 화면 안쪽으로는 들어가지 않는다.
    static func webAreas(in window: AXUIElement) -> [AXUIElement] {
        var out: [AXUIElement] = []
        var budget = 300
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth <= 16, budget > 0 else { return }
            budget -= 1
            let v = e.values([kAXRoleAttribute, kAXChildrenAttribute])
            if (v[0] as? String) == "AXWebArea" { out.append(e); return }
            for c in v[1] as? [AXUIElement] ?? [] { walk(c, depth + 1) }
        }
        walk(window, 0)
        return out
    }

    /// 왼쪽 위 파일 이름 칸: "Expand UI" 버튼을 품은 가장 가까운 조상 중, 화면 왼쪽 위에 붙은 낮고 넓은 칸.
    static func filePill(around button: AXUIElement, pane: CGRect) -> CGRect? {
        let bv = button.values([kAXPositionAttribute, kAXSizeAttribute, kAXParentAttribute])
        guard let b = axRect(bv[0], bv[1]) else { return nil }
        var e = axElement(bv[2])
        for _ in 0..<6 {
            guard let cur = e else { return nil }
            let v = cur.values([kAXPositionAttribute, kAXSizeAttribute, kAXParentAttribute])
            if let f = axRect(v[0], v[1]), f.width >= b.width + 40, f.width <= 600, f.height <= 72, f.minX - pane.minX < 40, f.minY - pane.minY < 40 {
                return f
            }
            e = axElement(v[2])
        }
        return nil
    }

    /// 편집 화면 하나에서 좌우 패널과 접기/펼치기 버튼을 찾는다.
    /// 레이어 목록처럼 큰 하위 트리는 건너뛰어서 가볍게 유지한다.
    static func layout(of webArea: AXUIElement) -> PaneLayout {
        var result = PaneLayout()
        var budget = 900
        let paneFrame = webArea.frame ?? .zero
        let leaves: Set<String> = ["AXStaticText", "AXImage", "AXLink", "AXPopUpButton", "AXToolbar",
                                   "AXTextField", "AXTextArea", "AXHeading", "AXSlider", "AXSplitter"]
        // Figma 126부터 화면 코드의 이름표(CSS 클래스)가 대부분 자동 생성 이름으로 바뀌었다. 예전 이름표를 먼저 보고,
        // 없으면 손쉬운 사용 이름과 DOM id(바뀌지 않았다)로 찾는다.
        let fileName = (webArea.value(kAXTitleAttribute) as? String ?? "").replacingOccurrences(of: " – Figma", with: "")
        var expandByName: AXUIElement?   // 이름표가 번역되어 "Expand UI" 로 시작하지 않을 때: 파일 이름이 든 첫 버튼
        func walk(_ e: AXUIElement, _ depth: Int, _ parent: AXUIElement?) {
            guard depth <= 14, budget > 0 else { return }
            budget -= 1
            let n = e.snap
            let role = n.role
            if role == "AXMenu" { result.floating = true; result.menuElsewhere = true; return }
            // 팝업 대화상자(공동 작업 도구 같은 것). 웹 화면 바로 아래에 붙는다.
            if depth <= 3, role == "AXGroup", let sub = e.value(kAXSubroleAttribute) as? String,
               sub == "AXApplicationDialog" || sub == "AXDialog" {
                result.floating = true; result.menuElsewhere = true; return
            }
            let classes = n.classes
            // 아래쪽 가운데 도구 막대. 예전에는 감싼 칸, 지금은 AXToolbar 자체에 이름표가 있다.
            if hasClass(classes, "toolbelt--toolbeltWrapper") || hasClass(classes, "toolbelt--root") { result.toolbar = e.frame; return }
            if leaves.contains(role) { return }
            // 캔버스와, 화면 읽기 프로그램용으로 문서를 그대로 옮겨 둔 숨은 트리는 건너뛴다 (패널, 버튼, 메뉴가 없다).
            // 페이지 목록, 에이전트 찾기는 원래 건너뛰었는데 여기서만 들어가서, 0.5초마다 읽는 일의 40%쯤을 차지했다.
            let id = n.id
            // 숨은 문서 트리는 파일을 다 불러온 뒤에만 있고, UI를 숨겨도(⌘\) 남는다 (예전의 left_panel_positioner 자리).
            if id == "hidden-input-activedescendant" { result.loaded = true; return }
            if id == "fullscreen-root" { return }
            if hasClass(classes, "web_stacking--layer") {
                if result.stackParent == nil { result.stackParent = parent }
                if hasFloatingContent(e, pane: paneFrame) { result.floating = true }
                return
            }
            if role == "AXButton" {
                let title = e.value(kAXTitleAttribute) as? String ?? ""
                if hasClass(classes, "toggle_expanded_sidebar_button") || title.hasPrefix("Expand UI") {
                    if result.expandButton == nil { result.expandButton = e }
                } else if expandByName == nil, !fileName.isEmpty, title.contains(fileName) {
                    expandByName = e
                }
                return
            }
            if hasClass(classes, "left_panel_positioner") { result.loaded = true }
            if id == "left-panel-container" {
                if let f = e.frame, f.height > 100 {
                    result.leftPanel = f
                    result.minimizeButton = minimizeButton(in: e, panel: f)
                }
                return
            }
            if hasClass(classes, "properties_panel--drillDownContainer") {
                if let f = e.frame, f.height > 100 { result.rightPanel = f }
                return
            }
            for c in n.children { walk(c, depth + 1, e) }
        }
        walk(webArea, 0, nil)
        // 팝업이 떠 있는데 패널 구조가 하나도 안 보이면 팝업이 나머지를 가린 것이다.
        result.modal = result.floating && result.leftPanel == nil && result.expandButton == nil && expandByName == nil && !result.loaded
        // 펼쳐져 있으면 파일 이름 버튼은 왼쪽 패널 안에만 있어 위에서 잡히지 않는다. 그래도 펼친 화면에서는 쓰지 않는다.
        if result.expandButton == nil, result.leftPanel == nil { result.expandButton = expandByName }
        if let button = result.expandButton {
            result.loaded = true
            result.filePill = filePill(around: button, pane: paneFrame)
        }
        return result
    }

    /// 떠 있는 메뉴, 팝업이 있는지만 빠르게 본다. 지난번 전체 읽기에서 찾아 둔 떠 있는 층(web_stacking)들의 부모 아래만 본다
    /// (전체 읽기는 손쉬운 사용 호출이 200번쯤, 이것은 20번쯤). 층을 하나도 못 찾으면(화면이 다시 만들어졌으면) nil.
    static func popupOpen(under parent: AXUIElement, pane: CGRect) -> Bool? {
        var sawLayer = false
        for c in parent.children where hasClass(c.domClasses, "web_stacking--layer") {
            sawLayer = true
            if hasFloatingContent(c, pane: pane) { return true }
        }
        return sawLayer ? false : nil
    }

    /// 편집 화면의 키보드 포커스를 받는 요소 (캔버스).
    static func focusTarget(in webArea: AXUIElement) -> AXUIElement? {
        var budget = 400
        func walk(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
            guard depth <= 10, budget > 0 else { return nil }
            budget -= 1
            let v = e.values(["AXDOMClassList", kAXChildrenAttribute, "AXDOMIdentifier", kAXRoleAttribute])
            let classes = v[0] as? [String] ?? []
            if hasClass(classes, "focus-target") { return e }
            // Figma 126에서는 캔버스 칸(fullscreen-root 안)이 패널들 뒤에 온다. 큰 패널은 건너뛰어 그 전에 바닥나지 않게.
            let id = v[2] as? String ?? "", role = v[3] as? String ?? ""
            if id == "left-panel-container" || id == "hidden-input-activedescendant" || role == "AXButton" || role == "AXToolbar"
                || hasClass(classes, "properties_panel--") || hasClass(classes, "web_stacking--") { return nil }
            for c in v[1] as? [AXUIElement] ?? [] { if let hit = walk(c, depth + 1) { return hit } }
            return nil
        }
        return walk(webArea, 0)
    }

    /// 지금 선택. Figma가 화면 읽기 프로그램용으로 두는 숨은 트리(hidden-input-activedescendant)에서 읽는다.
    /// 맨 위 설명이 "Figma Design, 1 item selected" 꼴이라 처음 나오는 숫자가 선택한 개수다 (언어가 달라도 숫자는 있다).
    /// name: 선택한 레이어의 이름 (설명 "microphone, Design frame" 의 마지막 쉼표 앞).
    /// signature: 숨은 트리의 설명을 모두 이은 것. 선택이 바뀌면 달라진다 (이름이 같은 형제도 자식 이름까지 보면 대개 가려진다).
    struct Selection: Equatable { var count: Int; var name: String; var signature: String }
    static func selection(in webArea: AXUIElement) -> Selection? {
        var budget = 400
        func find(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
            guard depth <= 14, budget > 0 else { return nil }
            budget -= 1
            let n = e.snap
            if n.id == "hidden-input-activedescendant" { return e }
            if n.id == "fullscreen-root" || n.role == "AXStaticText" || n.role == "AXRow" { return nil }
            for c in n.children { if let hit = find(c, depth + 1) { return hit } }
            return nil
        }
        guard let root = find(webArea, 0) else { return nil }
        var descs: [String] = [], left = 80
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth <= 6, left > 0 else { return }
            left -= 1
            let v = e.values([kAXDescriptionAttribute, kAXChildrenAttribute])
            if let d = v[0] as? String, !d.isEmpty { descs.append(d) }
            for c in v[1] as? [AXUIElement] ?? [] { walk(c, depth + 1) }
        }
        walk(root, 0)
        guard let head = descs.first else { return nil }
        let count = selectedCount(head)
        let item = descs.dropFirst().first ?? ""
        let name = item.range(of: ", ", options: .backwards).map { String(item[..<$0.lowerBound]) } ?? item
        return Selection(count: count, name: name, signature: descs.joined(separator: "\u{1}"))
    }
    /// "Figma Design, 3 items selected" → 3. 숫자가 없으면 0.
    static func selectedCount(_ s: String) -> Int {
        guard let r = s.range(of: "[0-9]+", options: .regularExpression) else { return 0 }
        return Int(s[r]) ?? 0
    }

    /// 왼쪽 패널 안의 줄(레이어, 페이지) 이름과 자리. 레이어 목록은 보이는 근처의 줄만 그려 두므로 다 나오지 않는다.
    struct PanelRow { var element: AXUIElement; var title: String; var frame: CGRect; var selected: Bool }
    static func panelRows(in webArea: AXUIElement) -> (panel: CGRect, rows: [PanelRow])? {
        var budget = 900
        func find(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
            guard depth <= 14, budget > 0 else { return nil }
            budget -= 1
            let n = e.snap
            if n.id == "left-panel-container" { return e }
            if n.id == "fullscreen-root" || n.id == "hidden-input-activedescendant" || n.role == "AXButton" { return nil }
            for c in n.children { if let hit = find(c, depth + 1) { return hit } }
            return nil
        }
        guard let container = find(webArea, 0), let panel = container.frame else { return nil }
        var rows: [PanelRow] = [], left = 1500
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth <= 40, left > 0 else { return }
            left -= 1
            let v = e.values([kAXRoleAttribute, kAXChildrenAttribute])
            if v[0] as? String == "AXRow" {
                let t = e.values([kAXTitleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXSelectedAttribute])
                if let f = axRect(t[1], t[2]) { rows.append(PanelRow(element: e, title: t[0] as? String ?? "", frame: f, selected: (t[3] as? Bool) == true)) }
                return
            }
            for c in v[1] as? [AXUIElement] ?? [] { walk(c, depth + 1) }
        }
        walk(container, 0)
        return (panel, rows)
    }

    /// Figma는 메뉴, 팝업을 별도의 겹침 레이어에 그린다. 그 안에 눈에 보이는 크기의
    /// 요소가 있으면 무언가 열려 있는 것으로 본다 (툴팁, 알림처럼 낮은 것은 제외).
    private static func hasFloatingContent(_ layer: AXUIElement, pane: CGRect) -> Bool {
        var budget = 150
        func walk(_ e: AXUIElement, _ depth: Int) -> Bool {
            guard depth <= 7, budget > 0 else { return false }
            budget -= 1
            let v = e.values([kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute])
            if (v[0] as? String) == "AXMenu" { return true }
            if depth > 0, let f = axRect(v[1], v[2]), f.width >= 80, f.height >= 80,
               !(f.width >= pane.width * 0.9 && f.height >= pane.height * 0.9) {
                return true
            }
            return (v[3] as? [AXUIElement] ?? []).contains { walk($0, depth + 1) }
        }
        return walk(layer, 0)
    }

    /// 왼쪽 패널 머리말의 "Minimize UI" 버튼. 이름이 번역되어 있어도 찾도록
    /// 위치(패널 오른쪽 위 구석의 작은 버튼)로도 찾는다.
    private static func minimizeButton(in container: AXUIElement, panel: CGRect) -> AXUIElement? {
        var byPosition: AXUIElement?
        var budget = 120
        func walk(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
            guard depth <= 3, budget > 0 else { return nil }
            budget -= 1
            let v = e.values([kAXRoleAttribute, kAXChildrenAttribute])
            if (v[0] as? String) == "AXButton" {
                let b = e.values([kAXDescriptionAttribute, kAXPositionAttribute, kAXSizeAttribute])
                if (b[0] as? String) == "Minimize UI" { return e }
                if byPosition == nil, let f = axRect(b[1], b[2]), f.width <= 40, f.height <= 40,
                   f.maxX >= panel.maxX - 30, f.minY <= panel.minY + 24 {
                    byPosition = e
                }
                return nil
            }
            for c in v[1] as? [AXUIElement] ?? [] { if let hit = walk(c, depth + 1) { return hit } }
            return nil
        }
        return walk(container, 0) ?? byPosition
    }
}

// MARK: - 동작 엔진

/// Layerhover가 패널을 어떤 방법으로 꺼냈는지. 넣을 때 같은 방법을 되돌린다.
enum OpenedVia { case expandButton, showUI }

final class Pane {
    let element: AXUIElement
    var frame: CGRect
    var present = true
    var autoOpened = false          // Layerhover가 펼친 경우에만 자동으로 접는다
    var openedAt: TimeInterval = 0
    var leftMaxX: CGFloat?          // 펼쳐진 왼쪽 패널의 오른쪽 끝
    var rightMinX: CGFloat?         // 펼쳐진 오른쪽 패널의 왼쪽 끝
    var edgeSince: TimeInterval?
    var edgeLatched = false         // 한 번 끝에 닿으면 떠날 때까지 다시 반응하지 않음
    var recheckAt: TimeInterval?    // 머무는 시간이 다 차는 순간에 한 번 더 보도록 잡아 둔 시각
    var outSince: TimeInterval?
    var regionsKnown = false
    var via = OpenedVia.expandButton
    var expandRetry = 0             // 펼치기를 눌렀는데 안 펼쳐져서 다른 방법으로 다시 시도한 횟수
    var lateExpandUntil: TimeInterval = 0   // 펼치기를 포기한 뒤 이때까지: Figma가 늦게 펼치면 Layerhover가 펼친 것으로 이어받는다
    var deselectAt: TimeInterval?    // 선택이 비었다고 처음 본 때 (잠깐 뒤 다시 보고 접는다)
    var bySelection = false         // 캔버스에서 무언가를 골라서 펼쳤다: 선택을 풀 때까지 펼쳐 둔다
    var revealTries = 0             // 펼친 뒤 선택한 레이어를 목록에 보이게 하는 일을 몇 번 더 볼지 (목록이 늦게 그려질 수 있다)
    // 처음 본 화면을 최소화 모드로 맞추는 작업 (화면마다 한 번만)
    var defaultDone = false
    var firstSeen: TimeInterval = 0
    var shownForDefault = false
    // 페이지 바로가기
    var fileKey = ""                 // 파일 이름 (화면에 보이는 이름, 작업 기록에 쓴다)
    var fileID: String?              // 주소에 들어 있는 파일 고유값. 이름이 같은 파일을 가려낸다
    var bookKey: String { fileID ?? fileKey }   // 페이지 기록을 나눠 두는 열쇠
    var mode = Mode.unknown
    var lastPagesRead: TimeInterval = 0
    var pageIDAtRowsRead: String?                // 페이지 목록을 마지막으로 읽었을 때의 주소 페이지 번호
    var toolbar: CGRect?
    var filePill: CGRect?
    var pageID: String?                          // 마지막으로 읽은 주소의 페이지 번호
    var popupOpen = false                        // Figma 메뉴, 팝업이 열려 있다 (그동안 페이지 버튼은 비켜 준다)
    var menuElsewhere = false                    // 마지막 전체 읽기에서 떠 있는 층 밖의 메뉴를 봤다
    var stackParent: AXUIElement?                // 떠 있는 층들의 부모 (빠른 팝업 확인에 쓴다)
    var lastFullLayout: TimeInterval = 0         // 마지막으로 화면 구조 전체를 읽은 때
    var needsLayout = false                      // 창, 화면이 움직여서 도구 막대, 파일 칸 자리를 다시 읽어야 한다
    // 패널이 펼쳐지고 접히는 순간을 바로 알아채려고 붙잡아 두는 버튼들.
    // 접혀 있을 때는 "펼치기" 버튼이, 펼쳐져 있을 때는 "접기" 버튼이 화면에 있다. 사라지면 상태가 바뀐 것이다.
    var expandElement: AXUIElement?
    var lastX: CGFloat?             // 직전 확인 때 마우스 x (끝으로 달려가는 속도를 재려고)
    var lastT: TimeInterval = 0
    var minimizeElement: AXUIElement?
    // Layerhover가 펼치기를 누른 직후: Figma가 패널을 그리기 전이라 아직 "접힘"으로 읽힌다.
    // 이 시각까지는 접힘으로 읽혀도 믿지 않는다 (버튼이 사라졌다 다시 나오는 깜빡임을 막는다).
    var expectExpandedUntil: TimeInterval = 0
    // 패널 상태가 바뀌는 중: 이 시각까지는 매 확인마다 화면 구조를 다시 읽는다
    // (바뀌는 도중에는 접힘도 펼침도 아닌 상태로 읽혀서, 다음 정기 확인까지 버튼이 늦게 돌아왔다).
    var settlingUntil: TimeInterval = 0
    // Layerhover가 접기를 누른 직후: 이 시각까지는 매 확인(0.04초)마다 붙잡아 둔 접기 버튼이 사라졌는지 본다
    // (버튼 하나만 묻는 가벼운 확인). 사라진 순간이 실제로 접힌 순간이라, 그때 구조를 읽어 페이지 버튼을 돌려놓는다.
    // 누르기, 키 입력 없이 Layerhover가 스스로 바꾼 것이라, 이 표시가 없으면 조용한 빠르기(2초)로만 알아챈다.
    var collapseUntil: TimeInterval = 0
    var pendingTitle: (String, TimeInterval)?    // 방금 누른 페이지: 주소가 바뀌면 그 번호를 이 이름으로 배운다
    enum Mode { case unknown, minimized, expanded, hidden }
    init(element: AXUIElement, frame: CGRect, now: TimeInterval) {
        self.element = element; self.frame = frame; self.firstSeen = now
    }

    /// 이 화면에서 무언가 진행 중인가: 그동안은 입력이 없어도 바쁜 빠르기로 읽는다.
    func inTransition(_ now: TimeInterval) -> Bool {
        present && (!defaultDone || autoOpened || edgeSince != nil
                    || now < settlingUntil || now < expectExpandedUntil || now < collapseUntil
                    || (mode == .unknown && now - firstSeen < 15)             // 파일을 여는 중
                    || (pendingTitle.map { now - $0.1 < 3 } ?? false))        // 방금 페이지를 옮김
    }

    /// 0.04초 확인이 필요한가: 펼쳐 둔 동안, 끝에 머무는 동안, 패널이 바뀌는 동안, 처음 본 화면을 접기 전.
    func needsQuickTick(_ now: TimeInterval) -> Bool {
        present && (!defaultDone || autoOpened || edgeSince != nil || now < settlingUntil || now < collapseUntil)
    }
}

/// 접힌 화면에서 페이지를 옮기는 작업: 잠깐 펼쳐서 누르고 다시 접는다.
final class PageJob {
    enum Phase { case waitRows, waitMinimize }
    let pane: Pane
    let target: PageEntry?          // nil이면 목록만 읽어 온다
    let move: PageMove
    var phase = Phase.waitRows
    var started: TimeInterval
    var lastCount = -1              // 패널이 펼쳐지는 동안 목록이 덜 그려져 있을 수 있어, 개수가 같게 두 번 읽힐 때까지 기다린다
    init(pane: Pane, target: PageEntry?, move: PageMove, now: TimeInterval) {
        self.pane = pane; self.target = target; self.move = move; self.started = now
    }
}

enum PageMove { case jump, back, forward }

/// Figma를 읽는 빠르기. 화면 구조(패널, 팝업, 창 자리, 주소)는 사용자가 누르거나 키를 칠 때 바뀌고,
/// 마우스를 움직이기만 하거나 가만히 있을 때는 거의 바뀌지 않는다. 예전에는 늘 같은 간격으로 읽어서,
/// Figma를 앞에 두고 아무것도 하지 않아도 Layerhover CPU 1.5%, Figma CPU 1.6%p를 썼다.
enum ReadPace: Equatable {
    case busy   // 누르거나 키를 친 뒤 2초 안, 또는 무언가 진행 중 (패널이 열려 있음, 바뀌는 중, 페이지 이동 중): 예전과 같은 빠르기
    case calm   // 그 밖: 마우스만 움직이거나 잠깐 쉬는 중. 입력 없이도 바뀔 수 있는 것만 가끔 다시 본다
    case away   // 30초 넘게 아무 입력이 없음

    static func choose(structuralAge: TimeInterval, anyAge: TimeInterval, inTransition: Bool) -> ReadPace {
        if inTransition || structuralAge < 2 { return .busy }
        return anyAge > 30 ? .away : .calm
    }
    private func pick(_ b: TimeInterval, _ c: TimeInterval, _ a: TimeInterval) -> TimeInterval { self == .busy ? b : self == .calm ? c : a }
    var refresh: TimeInterval { pick(0.7, 4, 15) }      // 화면(탭, 분할) 목록
    var frames: TimeInterval { pick(0.11, 2, 10) }      // 창, 화면 자리, 붙잡아 둔 버튼
    var address: TimeInterval { pick(0.2, 1, 10) }      // 주소의 페이지 번호
    var watch: TimeInterval { pick(0.5, 4, 15) }        // 떠 있는 메뉴, 팝업
    var layout: TimeInterval { pick(3, 15, 60) }        // 화면 구조 전체
    var rows: TimeInterval { pick(6, 20, 120) }         // 펼친 패널의 페이지 목록
    /// 확인 주기. 누른 것, 키 친 것을 0.1초 안에 알아채려고 이만큼은 깨어난다.
    /// 포인터를 가까이서 봐야 할 때만 Engine.quickTick(0.04초)으로 당긴다. 한 번 깨어나 확인하는 데 드는 고정 비용이
    /// 0.65ms쯤이라(읽을 것이 없어도), 예전처럼 늘 0.04초로 돌면 그것만으로 CPU 1.6%를 썼다.
    var tick: TimeInterval { self == .away ? 0.5 : 0.1 }
}

/// 끝 닿음 감지. Figma가 앞에 있는 동안 마우스 이동을 따로 된 스레드에서 듣고, 커서가 패널 끝 가까이(±9pt)
/// 왔을 때만 주 스레드를 깨운다. 0.04초 정기 확인만으로는 끝에 닿은 뒤 누르기까지 0~50ms가 더 걸렸고,
/// 움직일 때마다 주 스레드를 깨우는 방식(NSEvent 전역 감시)은 마우스를 움직이는 동안 CPU를 4%쯤 더 썼다.
final class EdgeWatch {
    private var tap: CFMachPort?
    private let lock = NSLock()
    private var edges: [CGFloat] = []
    private var wanted = false      // 켜 두기를 원하는지. 시스템이 꺼 버린 것만 다시 켜고, 일부러 끈 것은 그대로 둔다
    // 확인 주기를 늦춰 둔 동안: 마우스가 감시하는 끝 가까이(wakeZone)에서 움직이는 첫 순간에 주 스레드를 한 번 깨운다.
    // 자리를 비운 동안(wakeAnywhere)에는 어디서 움직이든 깨운다 (돌아온 것을 바로 알아채려고).
    private var wakeArmed = false, wakeAnywhere = false
    /// 이 거리 안에서 움직이는 동안만 0.04초로 확인한다. 미리 누르기는 끝에서 60pt 안에서 속도를 보고 정하는데,
    /// 아주 빠른 손놀림(초당 8,000pt)도 400pt를 지나는 데 0.05초가 걸려서 그 전에 한 번은 확인할 수 있다.
    static let wakeZone: CGFloat = 400
    var onEdge: ((CGPoint) -> Void)?
    var onWake: (() -> Void)?
    fileprivate var wantOn: Bool { lock.lock(); defer { lock.unlock() }; return wanted }

    /// 알릴 경계 x 좌표 (화면 좌표). 확인 때마다 엔진이 넘겨준다.
    func setEdges(_ xs: [CGFloat]) { lock.lock(); edges = xs; lock.unlock() }
    /// 다음에 끝 가까이에서(anywhere 면 어디서든) 마우스가 움직이면 한 번 깨워 달라고 해 둔다.
    func armWake(anywhere: Bool) { lock.lock(); wakeArmed = true; wakeAnywhere = anywhere; lock.unlock() }
    /// (끝에 닿았는가 ±9pt, 깨워야 하는가). 시험할 수 있게 값만으로 판단한다.
    static func verdict(x: CGFloat, edges: [CGFloat], armed: Bool, anywhere: Bool) -> (near: Bool, wake: Bool) {
        var near = false, close = false
        for e in edges { let d = abs(e - x); if d <= 9 { near = true }; if d <= wakeZone { close = true } }
        return (near, armed && (anywhere || close))
    }
    fileprivate func check(_ x: CGFloat) -> (near: Bool, wake: Bool) {
        lock.lock(); defer { lock.unlock() }
        let v = EdgeWatch.verdict(x: x, edges: edges, armed: wakeArmed, anywhere: wakeAnywhere)
        if v.wake { wakeArmed = false }
        return v
    }

    private var active = false, unavailable = false
    /// 끝 감시가 돌고 있는가. 만들 수 없었으면 false: 그때는 정기 확인이 끝 닿음까지 봐야 한다.
    var running: Bool { active && tap != nil }
    func setActive(_ on: Bool) {   // 0.04초 확인마다 불리므로 바뀔 때만 시스템에 알린다
        guard on != active, !unavailable else { return }
        if on && tap == nil { start() }
        guard let tap else { unavailable = true; return }   // 만들 수 없으면 다시 시도하지 않고 정기 확인만 쓴다
        lock.lock(); wanted = on; lock.unlock()
        CGEvent.tapEnable(tap: tap, enable: on); active = on
    }

    private func start() {
        let mask = CGEventMask(1 << CGEventType.mouseMoved.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                        eventsOfInterest: mask, callback: { _, type, event, info in
            let me = Unmanaged<EdgeWatch>.fromOpaque(info!).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                // 시스템이 꺼 버린 경우(응답이 늦었을 때)만 다시 켠다. 끌 때도 이 신호가 와서, 예전엔 Figma가 뒤로 가도
                // 곧바로 다시 켜져 다른 앱을 쓰는 동안에도 마우스 움직임을 계속 받았다 (그동안 CPU 1%쯤).
                if me.wantOn, let t = me.tap { CGEvent.tapEnable(tap: t, enable: true) }
            } else {
                let p = event.location, c = me.check(p.x)
                if c.near { DispatchQueue.main.async { me.onEdge?(p) } }
                else if c.wake { DispatchQueue.main.async { me.onWake?() } }
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            log("edge watch unavailable; using the 0.04s check only"); return
        }
        tap = t
        let source = CFMachPortCreateRunLoopSource(nil, t, 0)
        let thread = Thread { CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes); CFRunLoopRun() }
        thread.name = "edge-watch"; thread.qualityOfService = .userInteractive
        thread.start()
    }
}

final class Engine {
    // 조절값
    let hardEdgeZone: CGFloat = 2      // 화면 끝과 맞닿은 경계: 커서가 멈추므로 좁게
    let softEdgeZone: CGFloat = 8      // 분할 화면 경계나 창 모드: 조금 넓게
    var hardDwell: TimeInterval = 0.06  // 끝에 닿은 뒤 펼치기까지 머무는 시간
    var softDwell: TimeInterval = 0.18
    // 접히는 속도. 다시 빌드하지 않고도 바꿀 수 있게 설정(defaults)에서 읽는다.
    //   defaults write app.layerhover.Layerhover collapseDelay -float 0.15
    //   defaults write app.layerhover.Layerhover leaveMargin -float 12
    var leaveMargin: CGFloat = 12      // 패널 밖으로 이만큼 나가야 접기 시작
    var collapseDelay: TimeInterval = 0.12
    let settleTime: TimeInterval = 0.35  // 펼친 뒤 패널 위치를 읽기까지 기다리는 시간

    var enabled = true
    var rightEdge = false  // 오른쪽 속성 패널은 Figma가 선택 시 띄우므로 기본은 왼쪽 끝만
    var minimizeByDefault = true
    var requireFrontmost = true
    var mouse: () -> CGPoint = { CGEvent(source: nil)?.location ?? .zero }
    let edgeWatch = EdgeWatch()

    // 읽는 빠르기 (ReadPace 설명 참고)
    /// 그 종류의 입력이 마지막으로 있은 뒤 흐른 시간. 시험에서 바꿔 끼울 수 있게 둔다. (값만 읽는다: 어떤 키인지는 보지 않는다)
    var inputAge: (CGEventType) -> TimeInterval = { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }
    /// 화면 구조를 바꿀 수 있는 입력: 누르기, 끌기, 키. (마우스 이동, 스크롤, 확대는 구조를 바꾸지 않는다)
    static let structuralInputs: [CGEventType] = [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .keyDown]
    static let anyInput = CGEventType(rawValue: ~0)!
    private(set) var pace = ReadPace.busy
    private var busyUntil: TimeInterval = 0     // 자리를 비웠다 돌아온 직후: 이 시각까지는 바쁜 빠르기로 다시 읽는다
    private var lastMove: TimeInterval = 0      // 마우스가 감시하는 끝 가까이에서 마지막으로 움직인 때 (끝 감시를 못 쓸 때는 어디서든)
    /// 포인터를 가까이서 봐야 할 때의 확인 주기: 끝으로 달려가는 속도를 재고(미리 누르기), 펼친 패널에서 벗어나는지 본다.
    static let quickTick: TimeInterval = 0.04
    private static let slack: TimeInterval = 0.02   // 확인이 0.1초마다일 때 0.11초, 0.2초짜리 읽기가 한 박자씩 밀리지 않게
    private var cameFromBackground = true       // Figma가 막 앞으로 나왔다 (또는 처음 확인한다): 곧바로 다 읽는다
    /// 확인 주기를 당겨야 할 일이 확인 사이에 생겼을 때 (패널을 막 펼쳤을 때, 페이지 이동을 시작할 때) 불린다.
    var onHurry: (() -> Void)?

    /// 마우스가 끝 가까이에서 움직였다고 알려 둔다 (확인 주기를 0.04초로 되돌리는 데 쓴다).
    func noteMove() { lastMove = ProcessInfo.processInfo.systemUptime }

    /// 지금 필요한 확인 주기. 포인터를 가까이서 봐야 할 때만 0.04초:
    ///  - 마우스가 감시하는 끝 가까이에서 움직이는 동안 (끝으로 달려가는 속도를 잰다. 끝 감시를 못 쓸 때는 어디서 움직이든)
    ///  - 패널을 펼쳐 둔 동안, 끝에 머무는 동안, 패널이 바뀌는 동안, 처음 본 화면을 접는 동안, 페이지 이동 중
    /// 그 밖에는 바쁘든 조용하든 0.1초 (읽는 간격은 따로 정한다), 자리를 비우면 0.5초.
    var tickInterval: TimeInterval {
        let now = ProcessInfo.processInfo.systemUptime
        if pageJob != nil || coverPending || now - lastMove < 0.3
            || panes.contains(where: { $0.needsQuickTick(now) }) { return Engine.quickTick }
        return pace.tick
    }

    /// 무언가 진행 중인가: 그동안은 입력이 없어도 바쁜 빠르기로 읽는다.
    private func inTransition(_ now: TimeInterval) -> Bool {
        if pageJob != nil || coverPending || now < busyUntil { return true }
        return panes.contains { $0.inTransition(now) }
    }

    /// 조용하다가 바빠진 순간: 밀린 읽기를 한꺼번에 하지 않고 0.25초에 걸쳐 나눠 한다.
    /// (사용자가 막 누른 순간이라 Figma도 바쁘고, 어차피 Figma 화면은 누른 뒤 조금 있다가 바뀐다)
    private func spreadReads(_ now: TimeInterval) {
        let b = ReadPace.busy
        lastFrameTrack = max(lastFrameTrack, now + 0.05 - b.frames)
        lastURLCheck = max(lastURLCheck, now + 0.10 - b.address)
        lastWatch = max(lastWatch, now + 0.15 - b.watch)
        lastRefresh = max(lastRefresh, now + 0.25 - b.refresh)
    }

    private var figma: NSRunningApplication?
    private var lastLookup: TimeInterval = -10
    // Figma가 켜져 있는지, 앞에 있는지. NSRunningApplication 의 isTerminated, isActive 는 부를 때마다 시스템 앱 목록
    // (LaunchServices)에 물어보는 일이 잦아서, 0.04초 확인마다 여러 번 부르면 Layerhover CPU의 4분의 1쯤을 썼다.
    // 앱 전환, 실행, 종료 알림으로만 바꾸고, 2초에 한 번 실제 값과 맞춰 본다 (알림을 놓쳐도 곧 바로잡히게).
    private var figmaAlive = false
    private var figmaFront = false
    private var figmaFrontAt: TimeInterval = 0          // Figma가 마지막으로 앞에 온 때
    private var lastWork = ProcessInfo.processInfo.systemUptime   // Figma를 앞에 두고 마지막으로 무언가 한 때 (backToWork)
    private var figmaPid: pid_t = 0
    /// 시험용: LAYERHOVER_FAKE_DEAD_EXPAND=1 이면 펼치기를 누른 척만 한다 (Figma가 누르기를 무시하는 경우를 흉내 낸다).
    /// 2 면 다시 찾은 버튼도 누른 척만 해서 마지막 방법(⇧⌘\\)까지 간다. 보통 때는 0.
    static let deadPress = Int(ProcessInfo.processInfo.environment["LAYERHOVER_FAKE_DEAD_EXPAND"] ?? "") ?? 0
    private var lastAppCheck: TimeInterval = 0

    init() {
        let nc = NSWorkspace.shared.notificationCenter
        func figmaIn(_ n: Notification) -> NSRunningApplication? {
            guard let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  a.bundleIdentifier == figmaBundleID else { return nil }
            return a
        }
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self else { return }
            if let a = figmaIn(n) {
                figma = a; figmaPid = a.processIdentifier; figmaAlive = true; figmaFront = true
                figmaFrontAt = ProcessInfo.processInfo.systemUptime
            } else { figmaFront = false }
        }
        nc.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            if figmaIn(n) != nil { self?.figmaFront = false }
        }
        nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            if let a = figmaIn(n) { self?.figma = a; self?.figmaPid = a.processIdentifier; self?.figmaAlive = true }
        }
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let a = figmaIn(n), a.processIdentifier == figmaPid else { return }
            figmaAlive = false; figmaFront = false
        }
        // 누르거나 키를 치지 않아도 창 자리가 바뀌는 일: 데스크톱(Space) 전환, 화면 구성 변경(모니터 연결, 해제, 해상도), 잠에서 깨어남.
        // 그 직후 3초는 바쁜 빠르기로 다시 읽는다 (조용할 때는 창 자리를 2초에 한 번만 보기 때문에).
        let reread: (Notification) -> Void = { [weak self] _ in
            guard let self else { return }
            busyUntil = max(busyUntil, ProcessInfo.processInfo.systemUptime + 3)
            onHurry?()
        }
        nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main, using: reread)
        nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: reread)
        nc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main, using: reread)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: reread)
    }
    private var pid: pid_t = 0
    private var app: AXUIElement?
    private var panes: [Pane] = []
    private var lastRefresh: TimeInterval = 0
    private var lastFrameTrack: TimeInterval = 0
    private(set) var windowFrame: CGRect?   // Figma 창 (페이지 버튼 그림자가 창 밖으로 나가지 않게 자른다)
    private var windowElement: AXUIElement?

    /// 창 크기, 분할 경계가 바뀌는 것을 매 확인(0.04초)마다 본다. 화면 목록 전체를 다시 읽는 것(0.7초마다)과 달리
    /// 이미 아는 화면의 위치만 읽어서 가볍다. 바뀌면 페이지 버튼 위치를 바로 다시 맞춘다.
    private func trackFrames() {
        var changed = false
        if let w = windowElement?.frame, w != windowFrame { windowFrame = w; changed = true; panes.forEach { $0.needsLayout = true } }
        for pane in panes where pane.present {
            if let f = pane.element.frame, f != pane.frame { pane.frame = f; changed = true; pane.needsLayout = true }
            // 패널 상태: 붙잡아 둔 버튼이 사라졌으면 펼쳐졌거나 접힌 것이다. 그때만 화면 구조를 다시 읽는다.
            // (버튼 하나의 위치만 물어보므로 가볍다. 0.5초마다 전체를 읽는 것만으로는 버튼이 늘 한 박자 늦었다.)
            if pageJob?.pane !== pane {
                let now = ProcessInfo.processInfo.systemUptime
                let gone: Bool
                switch pane.mode {
                case .minimized: gone = pane.expandElement.map { $0.frame == nil } ?? false
                case .expanded: gone = pane.minimizeElement.map { $0.frame == nil } ?? false
                default: gone = false
                }
                if gone { pane.settlingUntil = now + 1.0; pane.collapseUntil = 0 }
                if gone || now < pane.settlingUntil {
                    if updateLayout(pane) { changed = true }
                    // 접힘이나 펼침으로 자리를 잡았으면 매번 읽기를 그만둔다
                    if !gone && (pane.mode == .minimized || pane.mode == .expanded) && now >= pane.expectExpandedUntil {
                        pane.settlingUntil = 0
                    }
                }
            }
        }
        if changed { onPagesChanged?() }
    }

    /// 화면 구조를 읽어 패널 상태, 도구 막대 위치, 팝업 여부를 갱신한다. 바뀐 것이 있으면 true.
    @discardableResult
    private func updateLayout(_ pane: Pane) -> Bool {
        var changed = false
        let layout = FigmaReader.layout(of: pane.element)
        var mode: Pane.Mode = layout.modal ? pane.mode   // 팝업이 가린 동안은 지난 상태 그대로
            : layout.isMinimized ? .minimized : layout.isExpanded ? .expanded
            : layout.loaded ? .hidden : .unknown
        let now = ProcessInfo.processInfo.systemUptime
        if now < pane.expectExpandedUntil {
            if mode == .expanded { pane.expectExpandedUntil = 0 }   // 펼쳐진 것을 확인했다
            else { mode = .expanded }                                // 아직 그려지는 중: 펼침으로 본다
        }
        if mode != pane.mode { log("panel \(pane.mode) -> \(mode) x=\(Int(pane.frame.minX))"); pane.mode = mode; changed = true }
        if layout.toolbar != pane.toolbar { pane.toolbar = layout.toolbar; changed = true }
        if let f = layout.filePill, f != pane.filePill { log("file pill \(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))"); pane.filePill = f; changed = true }
        if layout.floating != pane.popupOpen { log("popup \(layout.floating) x=\(Int(pane.frame.minX))"); pane.popupOpen = layout.floating; changed = true }
        pane.menuElsewhere = layout.menuElsewhere
        pane.stackParent = layout.stackParent
        pane.lastFullLayout = now
        pane.needsLayout = false
        pane.expandElement = mode == .minimized ? layout.expandButton : nil
        pane.minimizeElement = layout.minimizeButton
        return changed
    }

    func tick() {
        guard AXTrust.ok else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if figma == nil || !figmaAlive {
            guard now - lastLookup > 1 else { return }
            lastLookup = now
            figma = NSRunningApplication.runningApplications(withBundleIdentifier: figmaBundleID).first
            figmaAlive = figma != nil; figmaFront = figma?.isActive ?? false; figmaPid = figma?.processIdentifier ?? 0; lastAppCheck = now
            app = nil; panes = []
        } else if now - lastAppCheck > 2, let f = figma {
            lastAppCheck = now
            let alive = !f.isTerminated, front = alive && f.isActive
            if alive != figmaAlive || front != figmaFront {
                log("figma state corrected: running=\(alive) front=\(front)")
                if front && !figmaFront { figmaFrontAt = now }
                figmaAlive = alive; figmaFront = front
            }
        }
        guard figma != nil, figmaAlive else { return }
        if requireFrontmost && !figmaFront {
            // 페이지를 읽거나 옮기려고 펼친 패널은 Figma가 뒤로 가도 마저 접는다 (열린 채 남지 않게).
            if let job = pageJob, app != nil { stepPageJob(job, now) }
            if panes.contains(where: { $0.autoOpened }) { trace("waiting: Figma is not frontmost") }
            cameFromBackground = true
            return
        }
        if app == nil || pid != figmaPid {
            pid = figmaPid
            let ax = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(ax, 0.3)
            // Electron 앱은 이 값을 켜야 웹 화면 내부를 손쉬운 사용 API로 내보낸다.
            AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            app = ax; panes = []; lastRefresh = 0
        }
        // 읽는 빠르기를 정한다: 방금 누르거나 키를 쳤는지, 무언가 진행 중인지, 자리를 비웠는지.
        let anyAge = inputAge(Engine.anyInput), moveAge = inputAge(.mouseMoved)
        if pace == .away && anyAge < 5 { busyUntil = now + 2 }     // 돌아왔다: 그동안 바뀐 것을 바로 다시 읽는다
        let structuralAge = Engine.structuralInputs.reduce(TimeInterval.infinity) { min($0, inputAge($1)) }
        if cameFromBackground {
            // Figma가 막 앞으로 나왔다: 예전처럼 곧바로 다 읽고, 2초 동안은 바쁜 빠르기로 본다 (입력 없이 앞으로 나온 경우에도)
            cameFromBackground = false
            busyUntil = max(busyUntil, now + 2)
            pace = .busy
        } else {
            let next = ReadPace.choose(structuralAge: structuralAge, anyAge: anyAge, inTransition: inTransition(now))
            if next == .busy && pace != .busy { spreadReads(now) }
            pace = next
        }
        let slack = Engine.slack
        if now - lastRefresh > pace.refresh - slack { refreshPanes(); lastRefresh = now }
        // 창 위치, 버튼 상태는 바쁠 때 0.12초마다 본다 (Figma에 묻는 일이라 0.04초마다 하면 CPU를 꽤 쓴다).
        // 페이지 이동 중이거나 패널이 막 바뀌는 중에는 매번 본다. 마우스 확인은 아래에서 매번 한다.
        if pageJob != nil || panes.contains(where: { now < $0.settlingUntil || now < $0.collapseUntil }) || now - lastFrameTrack >= pace.frames - slack {
            trackFrames(); lastFrameTrack = now
        }
        if now - lastURLCheck > pace.address - slack { watchAddresses(now); lastURLCheck = now }
        if let job = pageJob { stepPageJob(job, now) }
        if now - lastWatch > pace.watch - slack { watchPages(now); lastWatch = now }
        guard enabled else { return }
        // 자리를 비웠다 돌아왔으면 펼쳐 두고 간 패널을 접는다 (backToWork). Figma를 앞에 두고 무언가 하는 때를 작업 중으로 본다.
        if figmaFront && anyAge < 1 {
            if minimizeByDefault, Engine.isBack(lastWork: lastWork, now: now) { backToWork(now) }
            lastWork = now
        }
        // 닫혀 있는 화면의 끝만 감시한다 (펼친 화면은 이 확인에서 접기를 본다)
        let edges = panes.filter { $0.present && $0.defaultDone && !$0.autoOpened }
            .flatMap { rightEdge ? [$0.frame.minX, $0.frame.maxX] : [$0.frame.minX] }
        edgeWatch.setEdges(edges)
        let p = mouse()
        // 마우스가 감시하는 끝 가까이에서 움직이는 동안만 0.04초로 확인한다 (끝으로 달려가는 속도를 재야 한다).
        // 끝 감시를 못 쓸 때는 이 확인이 끝 닿음도 봐야 하므로, 어디서 움직이든 0.04초로 본다.
        if moveAge < 0.5 && (!edgeWatch.running || edges.contains { abs($0 - p.x) <= EdgeWatch.wakeZone }) {
            lastMove = max(lastMove, now - moveAge)
        }
        if openOnSelect, pageJob == nil { watchSelection(p, now) }
        for pane in panes where pane.present && pageJob?.pane !== pane {
            if !pane.defaultDone {
                if minimizeByDefault { applyDefault(pane, now) } else { pane.defaultDone = true }
                continue
            }
            if !pane.autoOpened, pane.mode == .expanded, now < pane.lateExpandUntil { adoptLateExpand(pane, p, now) }
            if pane.autoOpened { whileOpen(pane, p, now) } else { whileClosed(pane, p, now) }
        }
    }

    private func refreshPanes() {
        guard let app else { return }
        guard let window = app.element(kAXFocusedWindowAttribute) ?? app.element(kAXMainWindowAttribute) else {
            trace("cannot read Figma window (accessibility)")
            panes.forEach { $0.present = false }; return
        }
        windowElement = window
        windowFrame = window.frame
        var found: [(AXUIElement, CGRect)] = []
        for area in FigmaReader.webAreas(in: window) {
            if let f = area.frame, f.width > 200, f.height > 200 { found.append((area, f)) }
        }
        // 탭 막대가 있는 바깥 웹 화면은 편집 화면을 통째로 감싸므로 제외한다.
        let editors = found.filter { outer in
            !found.contains { inner in !CFEqual(inner.0, outer.0) && outer.1.contains(inner.1) }
        }
        if editors.isEmpty { trace("no Figma file panes found") }
        panes.forEach { $0.present = false }
        for (el, f) in editors {
            let title = (el.value(kAXTitleAttribute) as? String ?? "")
                .replacingOccurrences(of: " – Figma", with: "")
            let fileID = FigmaReader.fileID(of: el)
            if let known = panes.first(where: { CFEqual($0.element, el) }) {
                known.frame = f; known.present = true; known.fileKey = title
                if let fileID { known.fileID = fileID }
            } else {
                let pane = Pane(element: el, frame: f, now: ProcessInfo.processInfo.systemUptime)
                pane.fileKey = title
                pane.fileID = fileID
                panes.append(pane)
                log("new pane \(f) (total \(panes.count))")
            }
        }
        // 닫힌 탭의 기록이 쌓이지 않게 정리 (자동으로 펼쳐 둔 것은 돌아올 때까지 기억)
        if panes.count > 24 { panes.removeAll { !$0.present && !$0.autoOpened } }
    }

    /// Show/Hide UI(⌘\\)를 그 편집 화면에 보낸다. 분할 화면에서는 키 입력이 포커스된 쪽으로
    /// 가므로 먼저 그 화면의 캔버스에 포커스를 준다. (보기 메뉴 항목을 프로그램으로 누르는 방식은
    /// 분할 화면에서 엉뚱한 화면에 적용되는 경우가 있어 실제 키 입력을 쓴다.)
    /// ⌘\\ 키 입력은 포커스를 옮긴 뒤 조금 늦게 보내므로, 이어서 다른 화면에 보내면 포커스가
    /// 겹쳐 한 화면에 두 번 들어갈 수 있다. 한 번 보낸 뒤 잠시 다음 입력을 막는다.
    private var uiToggleBusyUntil: TimeInterval = 0
    private var canToggleUI: Bool { ProcessInfo.processInfo.systemUptime >= uiToggleBusyUntil }

    /// minimize 가 true 면 ⌘\ 대신 ⇧⌘\ (Minimize UI 를 켜고 끄는 Figma 단축키)를 보낸다.
    private func toggleUI(focusing pane: Pane, minimize: Bool = false) -> Bool {
        guard canToggleUI else { return false }
        uiToggleBusyUntil = ProcessInfo.processInfo.systemUptime + 0.6
        guard let target = FigmaReader.focusTarget(in: pane.element) else { log("focus target not found"); return false }
        AXUIElementSetAttributeValue(target, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        let pid = figmaPid
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { Engine.sendShowHideUI(shift: minimize, to: minimize ? pid : nil) }
        return true
    }

    /// to: 주면 그 앱에만 보낸다 (⇧⌘\\ 는 Figma에만 — 다른 앱이 앞에 있어도 엉뚱한 앱에 가지 않게).
    static func sendShowHideUI(shift: Bool = false, to pid: pid_t? = nil) {
        let source = CGEventSource(stateID: .hidSystemState)
        let command: CGKeyCode = 55, backslash: CGKeyCode = 42, shiftKey: CGKeyCode = 56
        let held: CGEventFlags = shift ? [.maskCommand, .maskShift] : .maskCommand
        var steps: [(CGKeyCode, Bool, CGEventFlags)] = [
            (command, true, held), (backslash, true, held),
            (backslash, false, held), (command, false, shift ? .maskShift : []),
        ]
        if shift { steps.insert((shiftKey, true, .maskShift), at: 0); steps.append((shiftKey, false, [])) }
        for (code, down, flags) in steps {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
            event.flags = flags
            if let pid { event.postToPid(pid) } else { event.post(tap: .cghidEventTap) }
        }
    }

    /// 마우스가 움직일 때마다 불린다 (Figma가 앞에 있는 동안만 듣는다). 끝에 닿았는지를 0.04초 확인을 기다리지 않고 바로 본다.
    /// 정기 확인만으로는 끝에 닿은 뒤 펼치기를 누르기까지 0~50ms(확인 주기 0.04초 + 타이머 여유 0.01초)가 더 걸렸다.
    func mouseMoved(_ location: CGPoint?) {
        let now = ProcessInfo.processInfo.systemUptime
        lastMove = now
        guard enabled, app != nil, figma != nil, figmaAlive, !requireFrontmost || figmaFront else { return }
        let p = location ?? mouse()
        for pane in panes where pane.present && pane.defaultDone && !pane.autoOpened && pageJob?.pane !== pane {
            whileClosed(pane, p, now, fromEvent: true)
        }
        onHurry?()   // 끝에 닿았거나 막 펼쳤으면 확인 주기를 바로 당긴다
    }

    /// 머무는 시간이 다 차는 순간에 한 번 더 본다. 커서가 끝에 멈춰 있으면 이벤트가 더 오지 않아서,
    /// 다음 0.04초 확인을 기다리면 그만큼 늦게 펼쳐진다.
    private func recheck(_ pane: Pane, in wait: TimeInterval) {
        let at = ProcessInfo.processInfo.systemUptime + wait
        if let planned = pane.recheckAt, planned <= at + 0.002 { return }
        pane.recheckAt = at
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self, weak pane] in
            if pane?.recheckAt == at { pane?.recheckAt = nil }
            self?.mouseMoved(nil)
        }
    }

    private func isHardEdge(_ x: CGFloat, _ y: CGFloat) -> Bool {
        var count: UInt32 = 0
        CGGetDisplaysWithPoint(CGPoint(x: x, y: y), 0, nil, &count)
        return count == 0
    }

    private func whileClosed(_ pane: Pane, _ p: CGPoint, _ now: TimeInterval, fromEvent: Bool = false) {
        let f = pane.frame
        guard p.y >= f.minY, p.y <= f.maxY else { pane.edgeSince = nil; pane.edgeLatched = false; return }
        // 끝에서 멀면 볼 것이 없다: 미리 누르기는 끝에서 60pt 안, 끝 반응은 2~8pt 안에서만 일어난다.
        // 화면 끝인지 묻는 일(한 번에 15~20µs, 두 번)을 하기 전에 걸러 낸다. 속도를 재려고 자리는 계속 적어 둔다.
        let reach = max(60, hardEdgeZone, softEdgeZone)
        if p.x < f.minX - 1 || p.x > f.maxX + 1 || (p.x > f.minX + reach && p.x < f.maxX - reach) {
            if !fromEvent { pane.lastX = p.x; pane.lastT = now }
            pane.edgeSince = nil; pane.edgeLatched = false
            return
        }

        let leftHard = isHardEdge(f.minX - 2, p.y)
        let rightHard = isHardEdge(f.maxX + 2, p.y)
        // 페이지 버튼이 왼쪽 아래 끝 가까이에 있다. 버튼을 누르러 가다 끝에 닿아 패널이 펼쳐지지 않게,
        // 버튼이 있는 아래쪽 띠에서는 왼쪽 끝 반응을 끈다.
        let inButtonBand = protectButtonBand && (buttonBandAtTop
            ? (p.y >= f.minY + PageChipPlace.topLeftY - 16 && p.y <= f.minY + PageChipPlace.topLeftY + ChipModel.height + 16)
            : p.y >= f.maxY - Engine.buttonBand)
        // 미리 누르기 ("바로"일 때만): 마우스가 화면 왼쪽 끝으로 빠르게 달려가고 있으면 닿기 직전에 누른다.
        // Figma가 패널을 그리는 데 0.25~0.35초 걸려서, 닿은 뒤에 누르면 한 박자 늦게 느껴진다.
        // 미리 누르기와 그 속도 재기는 0.04초 정기 확인에서만 한다. 마우스 이벤트(몇 ms 간격)로 재면 판단이 예전보다
        // 훨씬 자주, 일찍 일어나서, 끝 가까이에서 멈추려던 손놀림에도 패널이 열릴 수 있다. 이벤트로는 실제로 닿았는지만 본다.
        var heading = false
        if !fromEvent {
            let vx: CGFloat = pane.lastX.map { now > pane.lastT ? ($0 - p.x) / CGFloat(now - pane.lastT) : 0 } ?? 0   // 왼쪽으로 가는 속도 (pt/초)
            pane.lastX = p.x; pane.lastT = now
            let dist = p.x - f.minX
            heading = hardDwell == 0 && leftHard && !inButtonBand && dist > hardEdgeZone && dist <= 60
                && vx > 900 && dist / vx < 0.07
        }
        let atLeft = heading || (!inButtonBand && p.x >= f.minX - 1 && p.x <= f.minX + (leftHard ? hardEdgeZone : softEdgeZone))
        let atRight = rightEdge && p.x <= f.maxX + 1 && p.x >= f.maxX - (rightHard ? hardEdgeZone : softEdgeZone)
        guard atLeft || atRight else { pane.edgeSince = nil; pane.edgeLatched = false; return }
        guard !pane.edgeLatched, NSEvent.pressedMouseButtons == 0 else { return }

        let since = pane.edgeSince ?? now
        pane.edgeSince = since
        let hard = atLeft ? leftHard : rightHard
        let wait = (hard ? hardDwell : softDwell) - (now - since)
        guard wait <= 0 else { recheck(pane, in: wait); return }

        pane.edgeLatched = true
        pane.edgeSince = nil
        let side = heading ? "left, early" : atLeft ? "left" : "right"
        var opened = false
        let t0 = ProcessInfo.processInfo.systemUptime
        // 빠른 길: 정기 확인 때 찾아 둔 "펼치기" 버튼을 바로 누른다. 화면 구조를 다시 읽는 데 큰 파일에서는
        // 0.1초 넘게 걸려서, 끝에 닿은 뒤 펼쳐지기까지 늦게 느껴졌다. 누르기가 실패할 때만 다시 읽는다.
        if let cached = pane.expandElement, Engine.deadPress > 0 || cached.press() {
            opened = true
            pane.via = .expandButton
            log("expand (\(side) edge) cached \(Int((ProcessInfo.processInfo.systemUptime - t0) * 1000))ms")
        }
        let layout = opened ? PaneLayout() : FigmaReader.layout(of: pane.element)
        if opened {
        } else if let button = layout.expandButton {
            opened = button.press()
            pane.via = .expandButton
            log("expand (\(side) edge) pressed=\(opened) \(Int((ProcessInfo.processInfo.systemUptime - t0) * 1000))ms")
        } else if layout.modal {
            log("edge hit, popup open: wait")
        } else if layout.isHidden {
            guard canToggleUI else { pane.edgeLatched = false; return }  // 잠시 뒤 다시 시도
            opened = toggleUI(focusing: pane)
            pane.via = .showUI
            log("show UI (\(side) edge) pressed=\(opened)")
        } else {
            log("edge hit, nothing to expand (expanded=\(layout.isExpanded))")
        }
        if opened {
            ActivityLog.shared.note(.reveal)
            // 패널이 펼쳐지는 것과 동시에 페이지 버튼이 비키도록, 확인을 기다리지 않고 바로 알린다.
            if pane.via == .expandButton {
                // 펼치기를 누른 뒤 Figma가 패널을 그리기까지 0.2~0.3초 걸린다. 누르는 순간에 페이지 버튼을 숨기면
                // 그동안 왼쪽 아래가 비어 보인다. 버튼은 그대로 두고, 패널이 실제로 나타나는 순간(매 확인마다 봄)에 숨긴다.
                pane.minimizeElement = nil          // 지난번에 붙잡아 둔 것은 이미 없는 버튼이다
                pane.settlingUntil = now + 1.0
            }
            pane.autoOpened = true
            pane.openedAt = now
            pane.expandRetry = 0
            pane.bySelection = false
            pane.revealTries = 40           // 목록이 그려지는 대로 (0.04초마다, 최대 1.6초) 선택한 레이어를 보이게 한다
            pane.regionsKnown = false; pane.outSince = nil
        }
    }

    /// 처음 본 편집 화면(새로 연 파일, 처음 보는 탭, Layerhover 시작 시 열려 있던 화면)을
    /// 한 번만 최소화 모드(Minimize UI)로 맞춘다. 그 뒤에 사용자가 바꾼 모드는 건드리지 않는다.
    private func applyDefault(_ pane: Pane, _ now: TimeInterval) {
        let layout = FigmaReader.layout(of: pane.element)
        if layout.isMinimized {
            pane.defaultDone = true
        } else if layout.isExpanded {
            if let button = layout.minimizeButton {
                if let rows = FigmaReader.pageRows(in: pane.element) { absorb(rows, pane, now) }
                log("default: minimize pressed=\(button.press())")
                pane.mode = .expanded; pane.minimizeElement = button
                pane.collapseUntil = now + 1.0   // 접히자마자 페이지 버튼이 나오게 (whileOpen 과 같다)
                pane.defaultDone = true
                pane.edgeLatched = true
            }
        } else if layout.loaded && !pane.shownForDefault && now - pane.firstSeen > 0.8 && canToggleUI {
            // ⌘\ 로 UI를 숨긴 화면: 먼저 다시 보이게 한 뒤, 펼쳐지면 위에서 최소화한다.
            log("default: show hidden UI pressed=\(toggleUI(focusing: pane))")
            pane.shownForDefault = true
            pane.firstSeen = now
        }
        // 로딩이 끝나지 않거나 반응이 없으면 포기한다.
        if !pane.defaultDone && now - pane.firstSeen > 8 {
            log("default: gave up")
            pane.defaultDone = true
        }
    }

    /// 사용자가 Layerhover보다 먼저 직접 넣어 버렸는지.
    private func closedByUser(_ pane: Pane, _ layout: PaneLayout) -> Bool {
        switch pane.via {
        case .expandButton: return layout.isMinimized || layout.isHidden
        case .showUI: return layout.isHidden
        }
    }

    private func storeRegions(_ pane: Pane, _ layout: PaneLayout) {
        pane.leftMaxX = layout.leftPanel?.maxX
        pane.rightMinX = layout.rightPanel?.minX
        pane.regionsKnown = true
    }

    private func insidePanels(_ pane: Pane, _ p: CGPoint) -> Bool {
        guard pane.frame.insetBy(dx: -2, dy: -2).contains(p) else { return false }
        if let l = pane.leftMaxX, p.x <= l + leaveMargin { return true }
        if let r = pane.rightMinX, p.x >= r - leaveMargin { return true }
        return false
    }

    /// Layerhover가 펼친 것으로 이어받는다: 평소처럼 커서가 패널을 벗어나면 접는다.
    /// keepSelection: 선택해서 펼쳤던 화면이고 아직 무언가 골라져 있으면 선택을 풀 때까지 둔다.
    private func adopt(_ pane: Pane, _ now: TimeInterval, keepSelection: Bool) {
        pane.autoOpened = true
        pane.via = .expandButton
        pane.openedAt = now
        pane.expandRetry = 2                // 다시 누르지 않는다
        pane.revealTries = 0
        pane.deselectAt = nil
        if pane.bySelection, !keepSelection || (FigmaReader.selection(in: pane.element)?.count ?? 0) == 0 { pane.bySelection = false }
        pane.regionsKnown = false; pane.outSince = nil
    }

    /// 다시 작업을 시작할 때는 패널을 접은 채로 시작한다 (새 파일을 열 때처럼). 끝에 대서 펼치는 사람에게 지난번에 펼쳐 두고 간
    /// 패널이 계속 펼쳐져 있으면 고장처럼 보인다. 펼쳐져 있는 패널은 Layerhover가 펼친 것으로 이어받아 커서가 패널 밖에 있으면 접는다.
    /// 오래 뒤에 있던 Figma는 앞으로 오는 순간 패널을 스스로 펼칠 때가 있어서 (기록에서 0.4~0.9초 뒤, 그대로 몇 시간 펼친 채 남았다)
    /// 돌아온 뒤 5초 동안 펼쳐지는 것도 이어받는다 (사용자가 직접 펼친 것이 아니면, adoptLateExpand).
    private func backToWork(_ now: TimeInterval) {
        var adopted = 0
        for pane in panes where pane.present && pane.defaultDone && !pane.autoOpened && pageJob?.pane !== pane {
            pane.lateExpandUntil = max(pane.lateExpandUntil, now + 5)
            if pane.mode == .expanded { adopt(pane, now, keepSelection: false); adopted += 1 }
        }
        log("back after \(Int(now - lastWork))s, open panels adopted=\(adopted)")
    }

    /// 펼치기를 포기한 뒤, 또는 돌아온 직후에 패널이 Layerhover 없이 펼쳐졌다. 사용자가 직접 펼친 것이면 그대로 두고,
    /// 아니면 Layerhover가 펼친 것으로 이어받아 평소처럼 커서가 패널을 벗어나면 접는다. 한 번만 판단한다.
    private func adoptLateExpand(_ pane: Pane, _ p: CGPoint, _ now: TimeInterval) {
        pane.lateExpandUntil = 0
        let keyAge = Engine.keyAgeInFigma(inputAge(.keyDown), frontFor: now - figmaFrontAt)
        if Engine.expandedByUser(pointer: p, filePill: pane.filePill, clickAge: inputAge(.leftMouseUp), keyAge: keyAge) {
            log("expanded later: by user, left open")
            return
        }
        adopt(pane, now, keepSelection: true)
        log("expanded later: closes when the pointer leaves")
    }

    /// Layerhover 없이 펼쳐진 패널을 사용자가 직접 펼쳤는가. 방금(1초 안에) 펼치기 단추가 있는 파일 칸을 눌렀거나
    /// Figma에 키를 쳤으면 (Minimize UI 단축키 ⇧⌘\ 일 수 있다) 사용자가 펼친 것으로 본다.
    static func expandedByUser(pointer p: CGPoint, filePill: CGRect?, clickAge: TimeInterval, keyAge: TimeInterval) -> Bool {
        if let pill = filePill, clickAge < 1, pill.insetBy(dx: -8, dy: -8).contains(p) { return true }
        return keyAge < 1
    }

    /// Figma가 앞에 온 뒤에 친 키만 Figma에 친 키로 본다 (⌘Tab 처럼 Figma로 오면서 다른 앱에서 친 키는 뺀다).
    static func keyAgeInFigma(_ keyAge: TimeInterval, frontFor: TimeInterval) -> TimeInterval {
        keyAge < frontFor ? keyAge : .infinity
    }

    /// 다시 작업을 시작했는가: Figma에서 마지막으로 무언가 한 뒤 5분 넘게 지났다 (다른 앱에 가 있었든, 자리를 비웠든).
    static let awayGap: TimeInterval = 300
    static func isBack(lastWork: TimeInterval, now: TimeInterval) -> Bool { now - lastWork >= awayGap }

    private func whileOpen(_ pane: Pane, _ p: CGPoint, _ now: TimeInterval) {
        if pane.revealTries > 0, pageJob?.pane !== pane { revealSelection(pane) }
        guard now - pane.openedAt >= settleTime else { return }
        if !pane.regionsKnown {
            let layout = FigmaReader.layout(of: pane.element)
            if layout.modal { pane.openedAt = now; return }   // 팝업이 가려 펼쳐졌는지 알 수 없다: 닫힐 때까지 기다린다
            if layout.isExpanded {
                storeRegions(pane, layout)
                pane.lateExpandUntil = 0
                log("panels: leftMaxX=\(pane.leftMaxX.map { "\(Int($0))" } ?? "-") rightMinX=\(pane.rightMinX.map { "\(Int($0))" } ?? "-")")
            } else if pane.via == .showUI, let button = layout.expandButton {
                // UI를 다시 보이게 했더니 접힌(Minimize UI) 상태로 돌아온 경우: 마저 펼친다.
                log("shown but minimized, expanding pressed=\(button.press())")
                pane.openedAt = now
                return
            } else {
                // 펼치기를 눌렀는데 펼쳐지지 않았다. Figma는 손쉬운 사용 누르기에 "성공"이라고 답하고도 아무 일도
                // 하지 않을 때가 있다 (Figma를 다시 켠 뒤 붙잡아 둔 버튼, 또는 Figma 화면이 버튼을 다시 만든 뒤).
                // 그래서 0.45초 안에 안 펼쳐지면 붙잡아 둔 버튼을 버리고 새로 찾은 버튼을 누르고, 그래도 안 되면
                // Figma의 Minimize UI 단축키(⇧⌘\)를 보낸다. 접을 때는 그대로 Minimize UI 버튼을 누른다.
                if pane.via == .expandButton, pane.expandRetry < 2, now - pane.openedAt > 0.45, layout.isMinimized {
                    pane.expandElement = nil
                    if pane.expandRetry == 0, let button = layout.expandButton {
                        log("not expanded, pressing fresh expand button pressed=\(Engine.deadPress > 1 || button.press())")
                    } else if canToggleUI {
                        log("not expanded, minimize shortcut sent=\(toggleUI(focusing: pane, minimize: true))")
                    } else { return }
                    pane.expandRetry += 1
                    pane.openedAt = now
                    return
                }
                // 펼쳐지지 않았거나 사용자가 바로 다시 넣은 경우
                if now - pane.openedAt > 2.0 {
                    pane.autoOpened = false
                    // Figma가 바쁘면 누른 것을 몇 초 뒤에 처리한다. 그때 펼쳐지면 사용자가 펼친 것처럼 보여서 다시 접지 않았다
                    // (펼친 채 고정). 15초 안에 펼쳐지면 이어받는다 (adoptLateExpand).
                    pane.lateExpandUntil = now + 15
                    log("gave up: not expanded")
                }
                return
            }
        }
        if insidePanels(pane, p) || NSEvent.pressedMouseButtons != 0 {
            trace("hold: pane x=\(Int(pane.frame.minX))..\(Int(pane.frame.maxX)) mouse=(\(Int(p.x)),\(Int(p.y))) " +
                  "inside=\(insidePanels(pane, p)) buttons=\(NSEvent.pressedMouseButtons) " +
                  "leftMaxX=\(pane.leftMaxX.map { "\(Int($0))" } ?? "-") rightMinX=\(pane.rightMinX.map { "\(Int($0))" } ?? "-")")
            pane.outSince = nil
            return
        }

        if pane.bySelection {
            pane.outSince = nil
            // 선택을 풀었다: 잠깐 뒤 한 번 더 보고 그래도 비어 있으면 접는다 (다른 것을 바로 고르는 중이면 그대로 둔다).
            // 기다리는 시간은 '넣는 속도' 설정을 따른다: 바로 0초, 빠르게 0.12초, 여유 있게 0.25초.
            guard let d = pane.deselectAt, now - d >= min(0.25, collapseDelay) else { return }
            pane.deselectAt = nil
            if let sel = FigmaReader.selection(in: pane.element), sel.count > 0 { return }
            pane.bySelection = false
            pane.outSince = now - collapseDelay     // 패널 밖에 있으면 바로 접는다 (아래로 이어서 이번 확인에서 접는다)
            log("selection cleared: close panels")
        }
        guard let since = pane.outSince else {
            // 패널을 막 벗어났을 때 폭을 다시 읽는다 (사용자가 폭을 바꿨을 수 있음)
            let layout = FigmaReader.layout(of: pane.element)
            if closedByUser(pane, layout) { pane.autoOpened = false; log("already closed by user"); return }
            if layout.isExpanded { storeRegions(pane, layout) }
            if !insidePanels(pane, p) { pane.outSince = now }
            return
        }
        guard now - since >= collapseDelay else { return }

        let layout = FigmaReader.layout(of: pane.element)
        if closedByUser(pane, layout) { pane.autoOpened = false; log("already closed by user"); return }
        // 패널에서 연 메뉴, 팝업이 떠 있거나 이름을 편집하는 중이면 넣지 않고 조금 뒤에 다시 본다.
        let canClose = pane.via == .showUI ? canToggleUI : layout.minimizeButton != nil
        guard !layout.floating, !isEditingText(in: pane), canClose else {
            log("hold: floating=\(layout.floating) minimizeButton=\(layout.minimizeButton != nil)")
            pane.outSince = now
            return
        }
        switch pane.via {
        case .expandButton:
            // 접기 버튼을 붙잡아 둔다. 이 버튼이 화면에서 사라지는 순간(= 실제로 접힌 순간) 페이지 버튼이 나온다.
            pane.mode = .expanded
            pane.minimizeElement = layout.minimizeButton
            pane.expectExpandedUntil = 0
            log("minimize pressed=\(layout.minimizeButton!.press())")
        case .showUI: log("hide UI pressed=\(toggleUI(focusing: pane))")
        }
        pane.collapseUntil = now + 1.0   // 접히는 동안은 매번 확인해서, 접히자마자 버튼을 돌려놓는다
        pane.autoOpened = false
        pane.outSince = nil
        pane.edgeLatched = true  // 접힌 직후 같은 자리에서 다시 펼쳐지지 않게
    }

    /// 캔버스에서 무언가를 고르면 양쪽 패널을 바로 펼치고, 선택을 풀면(빈 곳 클릭, Esc) 접는다.
    /// Figma도 최소화 모드에서 무언가를 고르면 오른쪽 속성 패널을 띄우고 풀면 거둔다. 그것을 왼쪽 레이어 목록까지 넓힌 것이다.
    /// 클릭(뗀 순간)이나 키가 있은 뒤 0.06초에 한 번만 선택을 읽는다 (가만히 있을 때는 읽지 않는다).
    /// 펼치는 것은 캔버스를 눌렀을 때만이다 (오른쪽 속성 패널, 도구 막대를 누르는 중에 패널이 펼쳐져 자리가 바뀌지 않게).
    /// 사용자가 직접 펼쳐 둔 화면이나 UI를 숨긴(⌘\) 화면은 건드리지 않는다.
    /// 클릭과 키 입력 감시(AppDelegate)가 부른다: 정기 확인(바쁠 때 0.1초, 한가할 때 0.5초)을 기다리지 않고 바로 본다.
    func selectionInput() {
        guard enabled, openOnSelect, pageJob == nil, app != nil else { return }
        watchSelection(mouse(), ProcessInfo.processInfo.systemUptime)
    }

    private func watchSelection(_ p: CGPoint, _ now: TimeInterval) {
        // 시스템이 알려 주는 마지막 입력 시각(CGEventSource)은 0.5초쯤 늦게 갱신될 때가 많다. 클릭, 키 감시가 직접 받은 시각을 먼저 쓴다.
        let clickAge = min(inputAge(.leftMouseUp), now - lastClickUp), keyAge = min(inputAge(.keyDown), now - lastKeyDown)
        let at = now - min(clickAge, keyAge)
        guard at > lastSelectInput + 0.001, now - at >= 0.06 else { return }
        lastSelectInput = at
        guard now - at < 1.0 else { return }    // 시작하기 전이나 오래전 입력은 보지 않는다
        let byClick = clickAge <= keyAge
        guard let pane = panes.first(where: { $0.present && $0.defaultDone && $0.frame.contains(p) })
                ?? (byClick ? nil : panes.first(where: { $0.present && $0.defaultDone })) else { return }
        let t0 = ProcessInfo.processInfo.systemUptime
        guard let sel = FigmaReader.selection(in: pane.element) else { log("select: unreadable"); return }
        trace("select: \(sel.count) read in \(Int((ProcessInfo.processInfo.systemUptime - t0) * 1000))ms, input \(Int((now - at) * 1000))ms ago")
        if pane.autoOpened {
            if pane.bySelection, now - pane.openedAt > 2.5, FigmaReader.layout(of: pane.element).isMinimized {
                pane.autoOpened = false; pane.bySelection = false; log("already closed by user"); return
            }
            if sel.count > 0, !pane.bySelection {
                pane.bySelection = true; log("selection \(sel.count): keep panels open")
            } else if sel.count == 0, pane.bySelection, pane.deselectAt == nil {
                pane.deselectAt = now                   // 잠깐 뒤 다시 보고 접는다 (whileOpen)
            } else if sel.count > 0 {
                pane.deselectAt = nil
            }
            return
        }
        guard sel.count > 0, byClick, NSEvent.pressedMouseButtons == 0 else { return }
        let layout = FigmaReader.layout(of: pane.element)
        guard layout.isMinimized, let button = layout.expandButton else { return }
        for r in [layout.rightPanel, layout.toolbar, layout.filePill].compactMap({ $0 }) where r.insetBy(dx: -4, dy: -4).contains(p) { return }
        openForSelection(pane, button, sel.count, now, "release")
    }

    /// 마우스를 누르는 순간 (빨리 떼면 떼기를 기다리지 않는다. 누른 채 끌면 뗄 때 펼친다). Figma는 누를 때 고르고, 접힌 화면에서는 곧바로 오른쪽에 떠 있는 작은 속성 패널을 띄운다.
    /// 떼고 나서 펼치면 그 작은 패널이 먼저 보이고 꽉 찬 패널이 뒤따라 두 번에 나오는 것처럼 보인다.
    /// 그래서 누르자마자 선택이 생기는지 0.02초 간격으로 잠깐 보고, 생기면 바로 펼친다. 펼치기가 먹히지 않으면 whileOpen 이 다시 누른다.
    func selectionPressed() {
        guard enabled, openOnSelect, pageJob == nil, app != nil else { return }
        let p = mouse()
        guard let pane = panes.first(where: { $0.present && $0.defaultDone && $0.frame.contains(p) }), !pane.autoOpened else { return }
        let layout = FigmaReader.layout(of: pane.element)
        guard layout.isMinimized, layout.expandButton != nil else { return }
        for r in [layout.rightPanel, layout.toolbar, layout.filePill].compactMap({ $0 }) where r.insetBy(dx: -4, dy: -4).contains(p) { return }
        let before = FigmaReader.selection(in: pane.element)?.signature
        pollPress(pane, before: before, tries: 10)
    }

    private func pollPress(_ pane: Pane, before: String?, tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [self] in
            guard !pane.autoOpened, pane.present else { return }
            if let sel = FigmaReader.selection(in: pane.element), sel.count > 0, sel.signature != before || tries < 7 {
                // 아직 누르고 있으면 끌어서 옮기는 중일 수 있다. 이때 펼치면 Figma가 끌기를 놓친다. 손을 뗄 때까지 기다린다.
                // (누른 채 Minimize UI 단축키를 보내는 방법은 쓰지 않는다: ⇧⌘ 가 눌린 것으로 읽혀 선택이 바뀌고 화면이 튄다.)
                if Engine.mouseHeld() { awaitRelease(pane, waits: 1500); return }
                openAfterPress(pane, "press")
                return
            }
            if tries > 1 { pollPress(pane, before: before, tries: tries - 1) }
        }
    }

    /// 손을 뗀 직후: 선택 때문에 펼쳐 둔 패널이 있고 선택이 비었으면 곧바로 접기를 시작한다.
    /// (빈 곳을 누르면 Figma는 누르는 순간 선택을 푼다. 0.1초 뒤의 확인을 기다리지 않는다.)
    func selectionReleased() {
        guard enabled, openOnSelect, pageJob == nil, app != nil, !Engine.mouseHeld() else { return }
        let now = ProcessInfo.processInfo.systemUptime
        var found = false
        for pane in panes where pane.present && pane.autoOpened && pane.bySelection && pane.deselectAt == nil {
            if let sel = FigmaReader.selection(in: pane.element), sel.count == 0 { pane.deselectAt = now; found = true }
        }
        if found { onHurry?() }
    }

    /// 왼쪽 단추를 누르고 있는지
    static func mouseHeld() -> Bool { NSEvent.pressedMouseButtons & 1 != 0 }

    /// 누른 채 끄는 동안은 펼치지 않고, 손을 떼면 그때 선택이 남아 있으면 펼친다 (0.02초마다, 30초까지 본다).
    private func awaitRelease(_ pane: Pane, waits: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [self] in
            guard !pane.autoOpened, pane.present else { return }
            if Engine.mouseHeld() { if waits > 1 { awaitRelease(pane, waits: waits - 1) }; return }
            // 뗀 바로 그 순간 누르면 Figma가 펼치기를 무시할 때가 많다. 떼기를 다 처리하도록 조금 뒤에 누른다.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [self] in
                guard !pane.autoOpened, pane.present, !Engine.mouseHeld() else { return }
                openAfterPress(pane, "release")
            }
        }
    }

    private func openAfterPress(_ pane: Pane, _ how: String) {
        guard let sel = FigmaReader.selection(in: pane.element), sel.count > 0 else { return }
        let layout = FigmaReader.layout(of: pane.element)
        let now = ProcessInfo.processInfo.systemUptime
        guard layout.isMinimized, let button = layout.expandButton else { return }
        openForSelection(pane, button, sel.count, now, how)
    }

    private func openForSelection(_ pane: Pane, _ button: AXUIElement, _ count: Int, _ now: TimeInterval, _ how: String) {
        guard button.press() else { log("select: expand press failed"); return }
        log("selection \(count): expand on \(how)")
        markOpenedBySelection(pane, now)
    }

    private func markOpenedBySelection(_ pane: Pane, _ now: TimeInterval) {
        ActivityLog.shared.note(.reveal)
        pane.via = .expandButton
        pane.minimizeElement = nil
        pane.settlingUntil = now + 1.0
        pane.autoOpened = true
        pane.openedAt = now
        pane.expandRetry = 0
        pane.bySelection = true
        pane.revealTries = 40
        pane.regionsKnown = false; pane.outSince = nil
        onHurry?()
    }

    /// "선택하면 꺼내기"를 끄면, 선택 때문에 펼쳐 둔 패널을 보통 꺼낸 패널처럼 (마우스가 벗어나면 넣기) 돌린다.
    func releaseSelectionHolds() { panes.forEach { $0.bySelection = false } }

    /// 키보드 포커스가 입력칸이나 편집 중인 텍스트에 있는지
    private func isTyping() -> Bool {
        guard let app, let focused = app.element(kAXFocusedUIElementAttribute) else { return false }
        let role = focused.role
        return role == "AXTextField" || role == "AXTextArea" || role == "AXComboBox"
    }

    /// 접힌 동안 캔버스에서 고른 레이어는 패널을 펼쳐도 목록에 안 보인다. Figma는 목록을 패널이 펼쳐질 때 새로 만들고 늘 맨 위에서
    /// 시작하며, 펼쳐진 동안 선택이 바뀔 때만 그 줄까지 내린다. 목록은 보이는 근처의 줄만 그려서 먼 줄에는 손쉬운 사용으로 닿지 않는다.
    /// 그래서 목록이 그려지는 즉시 Tab(다음 형제 선택) → ⇧Tab(이전 형제 선택)을 보내 선택을 한 번 옮겼다 되돌린다.
    /// Tab 은 끝 형제에서 첫 형제로 돌아가므로(형제가 하나뿐이면 둘 다 아무 일도 없다) 늘 처음 선택으로 돌아온다.
    /// 확인하고 나서 다음 키를 고르지 않는다: Figma가 목록을 내리는 데 0.7초쯤 걸려서, 중간에 본 결과로 키를 더 보내면 선택이 어긋날 수 있다.
    /// 선택한 줄이 이미 그려져 있으면 키 없이 그 줄로 스크롤만 한다. 하나만 골랐을 때, Figma가 앞에 있을 때, 입력 중이 아닐 때만.
    private func revealSelection(_ pane: Pane) {
        pane.revealTries -= 1
        guard let list = FigmaReader.panelRows(in: pane.element), list.rows.count > 1 else { return }   // 목록이 아직 안 그려졌다
        pane.revealTries = 0
        guard let sel = FigmaReader.selection(in: pane.element), sel.count == 1 else { return }
        let view = list.panel.insetBy(dx: 0, dy: 24)
        if let row = list.rows.first(where: { $0.selected }) {
            if view.contains(CGPoint(x: row.frame.midX, y: row.frame.midY)) { trace("selected layer already visible: \(row.title)"); return }
            log("reveal \(row.title): scrolled=\(AXUIElementPerformAction(row.element, "AXScrollToVisible" as CFString) == .success)")
            return
        }
        guard figma?.isActive == true, !isTyping(), canToggleUI, let target = FigmaReader.focusTarget(in: pane.element) else {
            log("reveal: skipped (front=\(figma?.isActive == true) typing=\(isTyping()) busy=\(!canToggleUI))"); return
        }
        uiToggleBusyUntil = ProcessInfo.processInfo.systemUptime + 1.0
        AXUIElementSetAttributeValue(target, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        let pid = figmaPid, element = pane.element, tab: CGKeyCode = 48, started = ProcessInfo.processInfo.systemUptime
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            Engine.sendKey(tab, shift: false, to: pid)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { Engine.sendKey(tab, shift: true, to: pid) }
        }
        // 결과만 기록한다 (선택한 줄이 목록에 나타났는지, 언제)
        func check(_ n: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                let row = FigmaReader.panelRows(in: element)?.rows.first { $0.selected }
                if row != nil || n == 0 {
                    log("reveal: tab, shift-tab -> \(row.map { "\($0.title) y=\(Int($0.frame.minY))" } ?? "not shown") after \(Int((ProcessInfo.processInfo.systemUptime - started) * 1000))ms")
                } else { check(n - 1) }
            }
        }
        check(10)
    }
    typealias Selection = FigmaReader.Selection

    /// 키 하나를 Figma에만 보낸다.
    static func sendKey(_ code: CGKeyCode, shift: Bool, to pid: pid_t) {
        let source = CGEventSource(stateID: .hidSystemState)
        var steps: [(CGKeyCode, Bool, CGEventFlags)] = [(code, true, shift ? .maskShift : []), (code, false, shift ? .maskShift : [])]
        if shift { steps.insert((56, true, .maskShift), at: 0); steps.append((56, false, [])) }
        for (c, down, flags) in steps {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: c, keyDown: down) else { continue }
            event.flags = flags
            event.postToPid(pid)
        }
    }

    private func isEditingText(in pane: Pane) -> Bool {
        guard let app, let focused = app.element(kAXFocusedUIElementAttribute) else { return false }
        let role = focused.role
        guard role == "AXTextField" || role == "AXTextArea", let f = focused.frame else { return false }
        return insidePanels(pane, CGPoint(x: f.midX, y: f.midY))
    }

    // MARK: 페이지 바로가기

    private var books: [String: PageBook] = [:]
    private(set) var pageJob: PageJob?
    private var lastWatch: TimeInterval = 0
    private var lastSelectInput: TimeInterval = 0   // 선택을 확인한 마지막 클릭, 키 입력 시각
    var lastClickUp: TimeInterval = -100            // 클릭 감시가 받은 마지막 떼기 시각
    var lastKeyDown: TimeInterval = -100            // 키 감시가 받은 마지막 키 시각
    var openOnSelect = true                         // 캔버스에서 고르면 양쪽 패널을 펼치고, 선택을 풀면 접는다
    var coverPanel = true                       // 이동할 때 패널을 가린다. 설정은 없고, 화면 기록 권한이 이미 있는 Mac에서만 동작한다
    var protectButtonBand = true                // 페이지 버튼이 보일 때 그 높이에서는 화면 끝 반응을 끈다
    var buttonBandAtTop = false                 // 페이지 버튼이 왼쪽 위(파일 이름 아래)에 있으면 그 높이를 지킨다
    static let buttonBand: CGFloat = 76         // 아래 여백 12 + 버튼 48 + 위쪽 여유 16
    private var coverPending = false
    private var lastURLCheck: TimeInterval = 0

    /// 파일 주소의 페이지 번호가 바뀌면 지금 페이지를 바꾼다. 패널을 열지 않아도 이름이 맞게 유지된다.
    /// 번호를 아직 모르는 페이지(가 본 적 없는 페이지, 또는 선택한 오브젝트 번호)는 무시한다.
    private func watchAddresses(_ now: TimeInterval) {
        var changed = false
        for pane in panes where pane.present && pageJob?.pane !== pane {
            guard let id = FigmaReader.pageID(of: pane.element), id != pane.pageID else { continue }
            pane.pageID = id
            let b = book(for: pane)
            if let (title, at) = pane.pendingTitle {
                pane.pendingTitle = nil
                if now - at < 3 {   // Layerhover가 방금 옮긴 페이지
                    b.ids[id] = title
                    savePages(pane)
                    continue
                }
            }
            guard let title = b.ids[id], title != b.current?.title,
                  let entry = b.pages.first(where: { $0.title == title }) else { continue }
            if let cur = b.current { b.back.append(cur); b.forward.removeAll() }
            b.current = entry
            b.noteVisit(entry)
            b.fromDisk = false
            savePages(pane)
            ActivityLog.shared.note(.manualSwitch)
            log("page now \(entry.label) (from address)")
            changed = true
        }
        if changed { onPagesChanged?() }
    }
    var onPagesChanged: (() -> Void)?

    var isFigmaActive: Bool { figma != nil && figmaAlive && figmaFront }
    var visiblePanes: [Pane] { panes.filter { $0.present } }

    func book(for pane: Pane) -> PageBook {
        if let b = books[pane.bookKey] { return b }
        // 예전 버전은 파일 이름으로 저장했다. 고유값으로 저장한 것이 없으면 이름으로 저장된 것을 이어 쓴다.
        let all = UserDefaults.standard.dictionary(forKey: "pageBooks")
        let saved = (all?[pane.bookKey] ?? all?[pane.fileKey]) as? [String: Any]
        let b = saved.flatMap(PageBook.init(saved:)) ?? PageBook()
        books[pane.bookKey] = b
        return b
    }

    /// 파일별 페이지 목록과 마지막 페이지를 저장한다. Layerhover를 다시 켜도 버튼에 페이지 이름이 바로 나온다.
    /// 오래 안 연 파일부터 지워서 40개까지만 둔다.
    private func savePages(_ pane: Pane) {
        guard !pane.bookKey.isEmpty, let b = books[pane.bookKey], !b.pages.isEmpty else { return }
        var all = UserDefaults.standard.dictionary(forKey: "pageBooks") ?? [:]
        var entry = b.saved
        entry["name"] = pane.fileKey
        all[pane.bookKey] = entry
        if pane.fileID != nil { all[pane.fileKey] = nil }   // 이름으로 저장했던 예전 항목은 치운다
        if all.count > 40 {
            let oldest = all.min { (($0.value as? [String: Any])?["at"] as? Double ?? 0) < (($1.value as? [String: Any])?["at"] as? Double ?? 0) }
            if let key = oldest?.key { all[key] = nil }
        }
        UserDefaults.standard.set(all, forKey: "pageBooks")
    }

    /// 단축키를 눌렀을 때 대상이 되는 화면: 마우스가 있는 쪽, 없으면 첫 화면.
    func targetPane() -> Pane? {
        let p = mouse()
        return visiblePanes.first { $0.frame.contains(p) } ?? visiblePanes.first
    }

    /// 화면 상태(접힘/펼침/숨김)를 주기적으로 보고, 펼쳐져 있으면 페이지 목록을 읽어 둔다.
    /// 사용자가 패널에서 직접 페이지를 옮긴 것도 여기서 알아챈다.
    private func watchPages(_ now: TimeInterval) {
        var changed = false
        for pane in panes where pane.present && pageJob?.pane !== pane {
            // 화면 구조 전체 읽기(손쉬운 사용 호출 200번쯤)는 3초마다, 또는 창이 움직였거나 빠른 확인이 실패했을 때만 한다.
            // 그 사이 0.5초마다는 떠 있는 메뉴, 팝업만 빠르게 본다 (페이지 버튼이 메뉴를 가리지 않게 비키는 데 쓴다).
            // 접힘, 펼침이 바뀐 것은 trackFrames 가 붙잡아 둔 버튼으로 0.12초마다 따로 본다.
            if pane.needsLayout || pane.stackParent == nil || now - pane.lastFullLayout > pace.layout {
                if updateLayout(pane) { changed = true }
            } else if let quick = FigmaReader.popupOpen(under: pane.stackParent!, pane: pane.frame) {
                let open = quick || pane.menuElsewhere
                if open != pane.popupOpen { log("popup \(open) x=\(Int(pane.frame.minX)) (quick)"); pane.popupOpen = open; changed = true }
            } else if updateLayout(pane) { changed = true }
            let mode = pane.mode
            // 펼쳐져 있는 동안 페이지 목록 다시 읽기. 페이지가 70개쯤인 파일은 한 번 읽는 데 손쉬운 사용 호출이 2,000번 가까이
            // 들어서, 0.9초마다 읽으면 Layerhover CPU 2%, Figma CPU 4%를 썼다. 주소의 페이지 번호가 바뀌었을 때만 곧바로 읽고
            // 그 밖에는 6초마다 읽는다. 패널에서 직접 페이지를 옮기면 주소가 바뀌므로(0.2초마다 봄) 예전처럼 바로 알아채고,
            // 페이지 이름 바꾸기, 추가만 6초 안에 반영된다. (이동할 때는 go 가 목록을 새로 읽는다)
            let pageMoved = pane.pageID != pane.pageIDAtRowsRead
            if mode == .expanded && now - pane.lastPagesRead > (pageMoved ? 0.9 : pace.rows),
               let rows = FigmaReader.pageRows(in: pane.element) {
                if absorb(rows, pane, now) { changed = true }
                pane.pageIDAtRowsRead = pane.pageID
            }
            // 페이지 목록을 읽으려고 패널을 저절로 펼치지 않는다. 패널은 사용자가 원할 때만 열린다:
            // 버튼, 단축키로 이동할 때(ensurePages, go), 또는 사용자가 직접 펼쳤을 때(위에서 읽음).
        }
        if changed { onPagesChanged?() }
    }

    /// 읽은 목록을 기록에 반영한다. 지금 페이지가 바뀌었으면 true.
    @discardableResult
    /// silent: 패널에 선택된 페이지를 지금 페이지로 바로잡기만 하고 뒤로 가기 기록에는 남기지 않는다.
    /// (이동 직전에 실제 위치를 확인할 때. 저장해 둔 값이 틀렸을 수 있다.)
    private func absorb(_ rows: [PageRow], _ pane: Pane, _ now: TimeInterval, silent: Bool = false) -> Bool {
        pane.lastPagesRead = now
        let b = book(for: pane)
        var entries: [PageEntry] = []
        var active: PageEntry?
        for r in rows where !r.divider && !r.title.trimmingCharacters(in: .whitespaces).isEmpty {
            let e = PageEntry(title: r.title, index: entries.count)
            entries.append(e)
            if r.active { active = e }
        }
        let listChanged = entries != b.pages
        b.pages = entries
        // 패널에 선택된 페이지와 주소의 번호를 짝지어 배운다. 단, 사용자가 패널에서 막 다른 페이지를 눌렀다면
        // 주소가 조금 늦게 바뀌어서 짝이 어긋날 수 있다. 그래서 둘 다 자리 잡은 때에만 배운다:
        //  - silent: Layerhover가 이동하려고 패널을 막 펼친 순간 (아무도 페이지를 바꾸지 않았다)
        //  - 그 밖: 선택된 페이지가 직전과 같고, 주소 번호도 직전 확인(0.2초 전)과 같을 때
        if let active, let id = FigmaReader.pageID(of: pane.element),
           pane.pendingTitle.map({ now - $0.1 > 3 }) ?? true,
           silent || (active.title == b.current?.title && id == pane.pageID) {
            if b.ids[id] != active.title { b.ids[id] = active.title; savePages(pane) }
            pane.pageID = id
        }
        if silent {
            if let active { b.current = active }
            b.fromDisk = false
            return listChanged
        }
        let wasSaved = b.fromDisk
        b.fromDisk = false
        defer { if listChanged || wasSaved { savePages(pane) } }
        // 같은 이름이면 같은 페이지로 본다 (순서 번호는 목록이 덜 그려졌을 때 달라질 수 있다)
        guard let active, active.title != b.current?.title else {
            if let active { b.current = active }
            return listChanged
        }
        // 패널에서 직접 옮긴 경우: 뒤로 가기 기록에 남긴다. (저장해 둔 값을 바로잡는 경우는 이동이 아니다)
        let hadCurrent = b.current != nil
        if let cur = b.current, !wasSaved { b.back.append(cur); b.forward.removeAll(); b.trimHistory() }
        b.current = active
        b.noteVisit(active)
        savePages(pane)
        if !wasSaved && hadCurrent { ActivityLog.shared.note(.manualSwitch) }  // 처음 읽은 것은 이동이 아니다
        log("page now \(active.label)")
        return true
    }

    private func rows(_ pane: Pane) -> [PageRow] { FigmaReader.pageRows(in: pane.element) ?? [] }

    private func press(_ entry: PageEntry, in rows: [PageRow]) -> Bool {
        let pages = rows.filter { !$0.divider && !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
        let same = pages.enumerated().filter { $0.element.title == entry.title }
        guard let hit = same.min(by: { abs($0.offset - entry.index) < abs($1.offset - entry.index) }) else { return false }
        return hit.element.element.press()
    }

    /// 페이지 목록을 아직 모르면 잠깐 펼쳐서 읽어 온다.
    func ensurePages(_ pane: Pane) {
        guard book(for: pane).pages.isEmpty, pageJob == nil else { return }
        startJob(pane, target: nil)
    }

    /// 페이지로 이동한다. 뒤로, 앞으로 기록도 여기서 정리한다. 이동할 수 없으면 이유를 돌려준다.
    @discardableResult
    func go(_ entry: PageEntry, in pane: Pane, _ move: PageMove = .jump) -> String? {
        guard pageJob == nil, !coverPending else { return L("이전 이동이 끝나는 중이에요", "Still finishing the last move") }
        let b = book(for: pane)
        guard let target = b.resolve(entry) else { return L("페이지를 찾지 못했어요", "Page not found") }
        let layout = FigmaReader.layout(of: pane.element)
        // 패널이 펼쳐져 있으면 지금 페이지를 정확히 알 수 있다. 접혀 있으면 기억한 값이 틀렸을 수 있어서 그대로 진행한다.
        if layout.isExpanded, target.title == b.current?.title, move == .jump { return nil }
        if layout.isHidden {
            return L("UI를 숨긴 상태(⌘\\)에서는 페이지를 옮길 수 없어요", "Show the UI (⌘\\) to switch pages")
        }
        log("go \(move) -> \(target.label) (\(layout.isExpanded ? "expanded" : "minimized"))")
        if layout.isExpanded {
            let found = rows(pane)
            absorb(found, pane, ProcessInfo.processInfo.systemUptime, silent: true)
            record(move, target, pane)
            if !press(target, in: found) { log("page row not found") }
            // 누른 직후에는 아직 이전 페이지가 선택돼 보일 수 있어서, 잠시 뒤에 다시 읽는다.
            pane.lastPagesRead = ProcessInfo.processInfo.systemUptime + 0.5
        } else if coverPanel && PanelCover.hasPermission {
            // 펼치기 전 화면을 덮어 두고 옮긴 뒤 걷어 낸다 (패널이 펼쳐졌다 접히는 모습이 안 보이게)
            coverPending = true
            PanelCover.show(over: pane.frame) { [weak self] in
                guard let self else { return }
                self.coverPending = false
                if self.quickSwitch(pane, target, move) { self.hideCoverWhenSettled(pane) }
                else { self.startJob(pane, target: target, move: move) }   // 끝날 때(finish) 걷는다
                self.onPagesChanged?()
            }
        } else if !quickSwitch(pane, target, move) {
            // 빠른 이동이 안 되면 (목록이 늦게 그려지는 큰 파일 등) 확인 주기에 맞춰 천천히 한다 (stepPageJob).
            startJob(pane, target: target, move: move)
        }
        onPagesChanged?()
        return nil
    }

    /// 이동을 뒤로, 앞으로 기록에 반영한다. b.current는 실제 지금 페이지로 바로잡힌 뒤여야 한다.
    private func record(_ move: PageMove, _ target: PageEntry, _ pane: Pane) {
        let b = book(for: pane)
        pane.pendingTitle = (target.title, ProcessInfo.processInfo.systemUptime)
        if target.title != b.current?.title { ActivityLog.shared.note(.edgeSwitch) }
        if let cur = b.current, cur.title != target.title {
            switch move {
            case .jump: b.back.append(cur); b.forward.removeAll()
            case .back: if !b.back.isEmpty { b.back.removeLast() }; b.forward.append(cur)
            case .forward: if !b.forward.isEmpty { b.forward.removeLast() }; b.back.append(cur)
            }
        } else if move == .back, !b.back.isEmpty {
            b.back.removeLast()   // 이미 그 페이지에 있으면 기록만 정리
        } else if move == .forward, !b.forward.isEmpty {
            b.forward.removeLast()
        }
        b.current = target
        b.noteVisit(target)
        b.trimHistory()
        savePages(pane)
    }

    /// 접힌 패널을 펼쳐 페이지를 누르고 다시 접는 일을 한 번에 끝낸다. 0.04초 확인 주기를 기다리지 않고
    /// 몇 ms 간격으로 바로바로 진행해서 패널이 보이는 시간을 줄인다. 목록이 0.6초 안에 안 나오면 false.
    private func quickSwitch(_ pane: Pane, _ target: PageEntry, _ move: PageMove) -> Bool {
        let layout = FigmaReader.layout(of: pane.element)
        guard let expand = layout.expandButton else { return false }
        let t0 = ProcessInfo.processInfo.systemUptime
        func ms() -> Int { Int((ProcessInfo.processInfo.systemUptime - t0) * 1000) }
        expand.press()
        var found: [PageRow] = []
        var lastCount = -1
        while ProcessInfo.processInfo.systemUptime - t0 < 0.6 {
            if let rows = FigmaReader.pageRows(in: pane.element) {
                if rows.count == lastCount { found = rows; break }  // 덜 그려진 목록이 아닌지 한 번 더 확인
                lastCount = rows.count
            }
            usleep(4000)
        }
        let listAt = ms()
        guard !found.isEmpty else {
            // 그대로 두면 패널이 열린 채 남으므로 접고 나서 느린 방식으로 넘긴다
            if let b = FigmaReader.layout(of: pane.element).minimizeButton { b.press() }
            log("quick switch: list not ready after \(listAt)ms")
            return false
        }
        absorb(found, pane, ProcessInfo.processInfo.systemUptime, silent: true)
        record(move, target, pane)
        let pressed = press(target, in: found)
        var minimized = false
        while ProcessInfo.processInfo.systemUptime - t0 < 1.0 {
            if let b = FigmaReader.layout(of: pane.element).minimizeButton { minimized = b.press(); break }
            usleep(3000)
        }
        pane.edgeLatched = true
        pane.autoOpened = false
        log("quick switch: list \(listAt)ms, pressed=\(pressed), minimized=\(minimized) at \(ms())ms")
        return true
    }

    /// 접기를 누른 뒤에도 Figma가 닫힌 화면을 다시 그리기까지 시간이 걸린다. Figma가 접힌 상태라고 알려 주고
    /// 새 페이지 주소로 바뀐 것을 본 뒤, 그려질 틈을 조금 더 주고 덮개를 걷는다. (최대 1.5초)
    private func hideCoverWhenSettled(_ pane: Pane) {
        let t0 = ProcessInfo.processInfo.systemUptime
        let before = pane.pageID
        func check() {
            let layout = FigmaReader.layout(of: pane.element)
            let moved = FigmaReader.pageID(of: pane.element) != before
            let waited = ProcessInfo.processInfo.systemUptime - t0
            if (layout.isMinimized && moved) || waited > 1.5 {
                log("panel cover hide after \(Int(waited * 1000))ms (minimized=\(layout.isMinimized) moved=\(moved))")
                PanelCover.hide(after: 0.15)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { check() }
            }
        }
        check()
    }

    func goBack(_ pane: Pane) -> String? {
        guard let e = book(for: pane).back.last else { return nil }
        return go(e, in: pane, .back)
    }

    func goForward(_ pane: Pane) -> String? {
        guard let e = book(for: pane).forward.last else { return nil }
        return go(e, in: pane, .forward)
    }

    private func startJob(_ pane: Pane, target: PageEntry?, move: PageMove = .jump) {
        let now = ProcessInfo.processInfo.systemUptime
        let layout = FigmaReader.layout(of: pane.element)
        guard let expand = layout.expandButton else { return }
        log("page job: expand pressed=\(expand.press()) target=\(target?.label ?? "(read list)")")
        pageJob = PageJob(pane: pane, target: target, move: move, now: now)
        onHurry?()
    }

    private func stepPageJob(_ job: PageJob, _ now: TimeInterval) {
        let pane = job.pane
        switch job.phase {
        case .waitRows:
            if let found = FigmaReader.pageRows(in: pane.element), found.count == job.lastCount {
                absorb(found, pane, now, silent: job.target != nil)
                if let t = job.target {
                    record(job.move, t, pane)
                    log("page job: pressed=\(press(t, in: found))")
                }
                // 누른 페이지가 반영된 뒤 접도록 다음 단계로
                job.phase = .waitMinimize
                job.started = now
            } else if let found = FigmaReader.pageRows(in: pane.element), now - job.started <= 1.5 {
                job.lastCount = found.count
            } else if now - job.started > 1.5 {
                log("page job: list not found")
                job.phase = .waitMinimize
                job.started = now
            }
        case .waitMinimize:
            let layout = FigmaReader.layout(of: pane.element)
            if let button = layout.minimizeButton {
                log("page job: minimize pressed=\(button.press())")
                finish(job)
            } else if layout.isMinimized || now - job.started > 1.5 {
                finish(job)
            }
        }
    }

    private func finish(_ job: PageJob) {
        busyUntil = max(busyUntil, ProcessInfo.processInfo.systemUptime + 1.5)   // 다시 접히는 것을 바쁜 빠르기로 알아챈다
        pageJob = nil
        PanelCover.hide()
        job.pane.edgeLatched = true
        job.pane.autoOpened = false
        onPagesChanged?()
    }

    // 문제 해결용: 현재 인식한 화면 구조를 출력한다.
    func probe() {
        requireFrontmost = false
        enabled = false      // 읽기만 한다 (예전에는 tick 이 처음 본 화면에 기본 최소화를 눌렀다)
        tick()
        print("trusted=\(AXIsProcessTrusted()) panes=\(panes.count)")
        for pane in panes {
            let t0 = ProcessInfo.processInfo.systemUptime
            let l = FigmaReader.layout(of: pane.element)
            let ms = Int((ProcessInfo.processInfo.systemUptime - t0) * 1000)
            let t1 = ProcessInfo.processInfo.systemUptime
            let rows = FigmaReader.pageRows(in: pane.element)
            let pms = Int((ProcessInfo.processInfo.systemUptime - t1) * 1000)
            print("  file=\(pane.fileKey) pages=\(rows?.filter { !$0.divider }.count ?? -1) active=\(rows?.first { $0.active }?.title ?? "-") [\(pms)ms]")
            print("pane \(pane.frame) loaded=\(l.loaded) minimized=\(l.isMinimized) expanded=\(l.isExpanded) hidden=\(l.isHidden) modal=\(l.modal) minimizeButton=\(l.minimizeButton != nil) floating=\(l.floating) left=\(String(describing: l.leftPanel)) right=\(String(describing: l.rightPanel)) [\(ms)ms]")
        }
    }
}

// MARK: - 페이지 바로가기 화면

/// 손쉬운 사용 좌표(주 화면 왼쪽 위가 원점)를 AppKit 좌표(왼쪽 아래가 원점)로 바꾼다.
func cocoaRect(fromAX r: CGRect) -> NSRect {
    let h = NSScreen.screens.first?.frame.height ?? 0
    return NSRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)
}

/// Figma 화면과 같은 색, 그림자. 값은 Figma 웹 화면의 디자인 토큰(figma_app.css)에서 그대로 옮겼다.
/// Figma 설정(라이트, 다크, 시스템)을 따라간다.
struct FigmaStyle: Equatable {
    var dark: Bool
    // --color-bg / --color-bg-hover : ramp-grey-800 #2C2C2C, grey-700 #383838 (다크) / white, grey-100 #F5F5F5 (라이트)
    var background: Color { dark ? Color(hex: 0x2C2C2C) : .white }
    var hover: Color { dark ? Color(hex: 0x383838) : Color(hex: 0xF5F5F5) }
    // --color-border : #444 / #E6E6E6
    var border: Color { dark ? Color(hex: 0x444444) : Color(hex: 0xE6E6E6) }
    // --color-text, -secondary, -disabled : white 100/70/40% (다크), black 90/50/30% (라이트)
    var text: Color { dark ? .white : Color.black.opacity(0.9) }
    var secondary: Color { dark ? Color.white.opacity(0.7) : Color.black.opacity(0.5) }
    var disabled: Color { dark ? Color.white.opacity(0.4) : Color.black.opacity(0.3) }
    static let accent = Color(hex: 0x0D99FF)   // --color-bg-brand
    static let radius: CGFloat = 13            // --radius-large
    static let buttonRadius: CGFloat = 5       // --radius-medium
    static let shadowMargin: CGFloat = 16      // 그림자를 그릴 창 안쪽 여백
    // --text-body-medium : Inter 11px / 16px, 굵기 450. Inter가 없으면 시스템 글꼴.
    static func font(_ size: CGFloat = 11, strong: Bool = false) -> Font {
        NSFont(name: "Inter", size: size) != nil
            ? .custom("Inter", size: size).weight(strong ? .medium : .regular)
            : .system(size: size, weight: strong ? .medium : .regular)
    }

    /// ~/Library/Application Support/Figma/settings.json 의 themePreference를 읽는다.
    /// Figma 설정 파일(80KB쯤)은 바뀌었을 때만 다시 읽는다. 2초마다 통째로 풀면 페이지 버튼 일의 절반을 차지했다.
    private static var themeCache: (mtime: Date, pref: String)?
    static func current() -> FigmaStyle {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Figma/settings.json")
        var pref = "system"
        if let mtime = fileModified(url.path) {
            if let c = themeCache, c.mtime == mtime {
                pref = c.pref
            } else {
                if let data = try? Data(contentsOf: url),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let p = json["themePreference"] as? String { pref = p }
                themeCache = (mtime, pref)
            }
        }
        switch pref {
        case "dark": return FigmaStyle(dark: true)
        case "light": return FigmaStyle(dark: false)
        default:
            return FigmaStyle(dark: NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255, opacity: 1)
    }
}

/// Figma가 떠 있는 UI에 쓰는 그림자. 테두리 선 없이 그림자와 안쪽 가는 빛으로 경계를 만든다.
///   하단 도구 막대 (--elevation-200-canvas)
///     다크:   0 3 8 rgba(0,0,0,.35), 0 1 3 rgba(0,0,0,.5), inset 0 .5 0 rgba(255,255,255,.08), inset 0 0 .5 rgba(255,255,255,.3)
///     라이트: 0 0 .5 rgba(0,0,0,.18), 0 3 8 rgba(0,0,0,.1), 0 1 3 rgba(0,0,0,.1)
///   메뉴, 창 (--elevation-400-menu-panel)
///     다크:   0 10 16 rgba(0,0,0,.35), 0 2 5 rgba(0,0,0,.35), inset 0 .5 0 rgba(255,255,255,.08), inset 0 0 .5 rgba(255,255,255,.35)
///     라이트: 0 0 .5 rgba(0,0,0,.12), 0 10 16 rgba(0,0,0,.12), 0 2 5 rgba(0,0,0,.15)
/// SwiftUI 그림자는 CSS와 흐림 계산이 달라서, 도구 막대 옆에 놓고 화면에서 잰 값으로 맞췄다 (tools/verify-ui.swift).
///   도구 막대: 큰 그림자 반경 3, 아래 3, 27%, 작은 그림자 반경 1, 아래 1.5, 30% (다크)
struct Elevated: ViewModifier {
    enum Level { case toolbar, menu }
    let style: FigmaStyle
    var level = Level.toolbar

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: FigmaStyle.radius, style: .circular)  // CSS border-radius는 원형 곡선
        let big: (CGFloat, CGFloat, Double) = level == .toolbar ? (3, 3, style.dark ? 0.27 : 0.10)
                                                                : (8, 10, style.dark ? 0.35 : 0.12)
        let small: (CGFloat, CGFloat, Double) = level == .toolbar ? (1, 1.5, style.dark ? 0.30 : 0.10)
                                                                  : (2.5, 2, style.dark ? 0.35 : 0.15)
        let insetRing = level == .toolbar ? 0.24 : 0.28  // CSS .3/.35 를 화면 값에 맞게 보정
        return content
            .clipShape(shape)
            .background {
                // 다크 테마의 안쪽 빛 두 겹(inset 0 0 .5px, inset 0 .5px 0)은 CSS와 같은 방식인 안쪽 그림자로 그린다.
                shape.fill(style.dark
                           ? AnyShapeStyle(style.background
                                .shadow(.inner(color: .white.opacity(insetRing), radius: 0.25))
                                .shadow(.inner(color: .white.opacity(0.07), radius: 0, y: 0.5)))
                           : AnyShapeStyle(style.background))
                    .shadow(color: .black.opacity(small.2), radius: small.0, y: small.1)
                    .shadow(color: .black.opacity(big.2), radius: big.0, y: big.1)
                    .shadow(color: .black.opacity(style.dark ? 0 : (level == .toolbar ? 0.18 : 0.12)), radius: 0.25)
                    // 그림자를 여러 겹으로 넘기면 외장 모니터(배율 화면)에서 창 둘레에 옅은 네모가 비친다.
                    // 미리 한 장의 그림으로 그려서 넘긴다. (화면 캡처에는 안 나오고 모니터에서만 보이던 문제)
                    .drawingGroup()
            }
            .padding(FigmaStyle.shadowMargin)
            // 입력칸 안내 글자, 진행 표시 같은 시스템 요소도 Figma 테마를 따르게 한다.
            .environment(\.colorScheme, style.dark ? .dark : .light)
    }
}

/// 마우스를 올리면 Figma 버튼처럼 배경이 깔리는 버튼 모양.
struct FigmaButtonStyle: ButtonStyle {
    let style: FigmaStyle
    var enabled = true
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: FigmaStyle.buttonRadius)
                .fill(enabled && (hovering || configuration.isPressed) ? style.hover : Color.clear))
            .animation(.easeOut(duration: 0.1), value: hovering)
            .onHover { hovering = $0 }
    }
}

/// 메뉴 막대 아이콘 아래에 뜨는 패널 창. 창 자체는 투명하고, 안의 유리 조각들이 바탕화면 위에 바로 뜬다
/// (시스템 팝오버는 자기 유리 판을 깔아 그 위 조각이 '유리 위의 유리'가 되므로 쓰지 않는다).
final class MenuPanelWindow: NSPanel {
    /// 유리 조각의 그림자가 잘리지 않도록 창을 조각보다 넉넉하게 잡는다.
    /// 위 여백은 메뉴 막대와 첫 칸 사이(12)와 같게 해서, 창 위 끝이 메뉴 막대 아래 끝에 닿는다 (칸 둘레 흐림이 거기까지 번진다).
    static let margin = NSEdgeInsets(top: 12, left: 28, bottom: 36, right: 28)
    /// 메뉴 막대와 첫 유리 칸 사이 (제어 센터와 같다)
    static let gap: CGFloat = 12
    private let model: MenuModel
    private let host: NSHostingView<MenuPanelHost>
    /// 칸 둘레의 뒤 화면을 흐리는 층 (macOS 26 이상, 시스템 유리일 때만)
    private let halo = PanelHalo(radius: 6, saturation: nil, expand: 8, feather: 10, dim: 0.11)
    /// 칸 속만 채도를 올리는 층 (칸 둘레 흐림 위, 유리 아래)
    private let boost = PanelHalo(radius: 6, saturation: 1.8, expand: 0, feather: 0.6)
    private var pendingHalo: [HaloShape]?
    private var lastShapes: [HaloShape]?           // 칸들이 마지막으로 알린 자리 (가림을 곧바로 다시 만들 때 쓴다)
    private var haloCheck: Timer?
    private var openActivity: NSObjectProtocol?
    private var morphWatch: AnyCancellable?
    private var anchor: NSRect = .zero
    private let onClose: () -> Void
    private(set) var isOpen = false
    private(set) var opens = 0                     // 연 횟수 (시험 기록용: 닫히자마자 다시 열리지 않았는지 본다)

    init(model: MenuModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
        var resize: (CGSize) -> Void = { _ in }
        var haloChanged: ([HaloShape]) -> Void = { _ in }
        host = NSHostingView(rootView: MenuPanelHost(model: model, onSize: { resize($0) }, onHalo: { haloChanged($0) }))
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        resize = { [weak self] size in self?.place(size) }
        haloChanged = { [weak self] shapes in self?.haloChanged(shapes) }
        morphWatch = model.$morphing.removeDuplicates().dropFirst().sink { [weak self] m in self?.boostDuringMorph(m) }
        host.sizingOptions = []          // 창 크기는 직접 정한다 (호스트가 창을 제멋대로 키우지 않게)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false                // 그림자는 유리 조각마다 시스템이 그린다
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        let box = NSView(frame: .zero)
        box.autoresizesSubviews = true
        host.autoresizingMask = [.width, .height]
        halo.autoresizingMask = [.width, .height]
        boost.autoresizingMask = [.width, .height]
        // 화면 확인 모드에서만: LAYERHOVER_NO_HALO=1 / LAYERHOVER_NO_BOOST=1 로 뒤 흐림 층을 하나씩 빼고 볼 수 있다 (얼룩 원인 찾기)
        let env = ProcessInfo.processInfo.environment
        if useSystemGlass {
            if !(uiPreview && env["LAYERHOVER_NO_HALO"] == "1") { box.addSubview(halo) }
            if !(uiPreview && env["LAYERHOVER_NO_BOOST"] == "1") { box.addSubview(boost) }
        }
        box.addSubview(host)
        contentView = box
        setAccessibilityLabel("Layerhover")
    }

    /// 칸 자리가 바뀌면 (세부 화면으로 넘어갈 때는 움직이는 동안 자주) 잠깐 모았다가 한 번에 흐림 모양을 다시 만든다
    private func haloChanged(_ shapes: [HaloShape]) {
        lastShapes = shapes
        let scheduled = pendingHalo != nil
        pendingHalo = shapes
        guard !scheduled else { return }
        // 칸이 세부 화면으로 커지는 동안에는 매 화면 바로 따라간다 (늦으면 흐림, 채도가 유리보다 먼저 가서 사각형이 비친다)
        DispatchQueue.main.asyncAfter(deadline: .now() + (model.morphing ? 0 : 0.06)) { [weak self] in
            guard let self, let shapes = self.pendingHalo else { return }
            self.pendingHalo = nil
            let m = MenuPanelWindow.margin
            self.halo.set(shapes: shapes, origin: CGPoint(x: m.left, y: m.top), topFade: m.top)
            self.boost.set(shapes: shapes, origin: CGPoint(x: m.left, y: m.top), topFade: m.top)
        }
    }

    /// 칸이 세부 화면으로 커지거나 줄어드는 동안 칸 속 채도 층을 잠깐 내린다: 이 층은 유리 모양에 딱 맞아야 하는데
    /// 움직이는 카드를 한두 화면 늦게 따라가 둘레에 파란 띠가 비쳤다. 다 움직인 뒤 새 자리에서 다시 올린다.
    private func boostDuringMorph(_ morphing: Bool) {
        guard useSystemGlass, isOpen else { return }
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency || previewReduceTransparency
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = morphing ? 0.08 : 0.2
            boost.animator().alphaValue = !morphing && !reduce && dark && boost.usable ? 1 : 0
        }
    }

    private func fadeHalo(in on: Bool, duration: TimeInterval) {
        guard useSystemGlass else { return }
        halo.strip(); boost.strip()
        // '투명도 줄이기'를 켰으면 뒤 흐림을 쓰지 않는다 (흐림만 남긴 층이 그 설정을 무시하게 되므로)
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency || previewReduceTransparency
        let on = on && !reduce
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            halo.animator().alphaValue = on && halo.usable ? 1 : 0
            // 칸 속 채도는 어두운 테마의 투명 유리에만 (밝은 테마는 서리 유리 그대로)
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            boost.animator().alphaValue = on && boost.usable && dark ? 1 : 0
        }
    }
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onClose() }      // esc

    func open(below rect: NSRect) {
        anchor = rect
        isOpen = true
        opens += 1
        // 열려 있는 동안만 앱이 쉬지 않게 한다 (App Nap 으로 늦춰진 채 첫 화면들을 그려 매끄럽지 않았다). 닫으면 바로 놓는다.
        if openActivity == nil {
            openActivity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Layerhover panel open")
        }
        model.panelOpen = false          // 나타나는 움직임의 출발점
        model.detail = nil               // 늘 첫 화면에서 연다
        place()
        alphaValue = 1
        orderFrontRegardless()
        makeKey()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isOpen else { return }
            if !self.isKeyWindow { self.makeKey() }      // 창이 화면에 다 올라온 뒤 한 번 더: esc, ⌘,, ⌘Q를 받는 창이 되게
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { self.model.panelOpen = true }
            self.showHaloWhenReady()
        }
    }

    /// 뒤 흐림은 지금 칸 모양으로 가리고 색 층이 꺼진 것을 확인한 뒤에만 서서히 보인다.
    /// (오래 쉬었다 열면 시스템이 흐림 층을 새로 꾸며 끈 색 층이 되살아나거나, 지난번 모양의 가림이 남아 있어
    ///  '배경을 가리는 자리'가 한 번 나타났다 사라졌다.) 보이는 동안에도 몇 번 더 살펴 되살아난 색 층을 바로 끈다.
    private func showHaloWhenReady() {
        guard useSystemGlass else { return }
        halo.alphaValue = 0; boost.alphaValue = 0
        let m = MenuPanelWindow.margin
        if let shapes = lastShapes {
            pendingHalo = nil
            halo.set(shapes: shapes, origin: CGPoint(x: m.left, y: m.top), topFade: m.top)
            boost.set(shapes: shapes, origin: CGPoint(x: m.left, y: m.top), topFade: m.top)
        }
        halo.strip(); boost.strip()
        var tries = 0
        haloCheck?.invalidate()
        haloCheck = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            guard let self, self.isOpen else { t.invalidate(); return }
            tries += 1
            // 화면에 한 번 그려진 뒤(그때 시스템이 층을 다시 꾸민다) 색 층이 꺼져 있으면 서서히 보인다
            if !self.halo.stripped || !self.boost.stripped { self.halo.strip(); self.boost.strip() }
            if tries == 2 || (tries > 2 && tries < 12 && self.halo.alphaValue == 0) {
                if self.halo.stripped && self.boost.stripped || tries >= 11 { self.fadeHalo(in: true, duration: 0.22) }
            }
            if tries >= 30 { t.invalidate() }           // 반 초 동안 살핀다
        }
        RunLoop.main.add(haloCheck!, forMode: .common)
    }

    func close(animated: Bool) {
        isOpen = false
        haloCheck?.invalidate()
        if let a = openActivity { ProcessInfo.processInfo.endActivity(a); openActivity = nil }
        withAnimation(.easeIn(duration: 0.14)) { model.panelOpen = false }   // 닫힌 패널 안의 움직임(오늘 작업 링의 점)도 멈춘다
        fadeHalo(in: false, duration: 0.12)
        DispatchQueue.main.asyncAfter(deadline: .now() + (animated ? 0.16 : 0)) { [weak self] in
            guard let self, !self.isOpen else { return }
            self.orderOut(nil)
            // 숨긴 채로 첫 화면으로 돌려 두면 칸 자리와 뒤 흐림 가림이 지금 계산된다 (다음에 열 때는 그대로 쓴다)
            if self.model.detail != nil { self.model.detail = nil }
        }
    }

    /// 아이콘 가운데 아래에 두되, 화면 밖으로 나가지 않게 (유리 조각 기준으로) 맞춘다
    private var lastSize: CGSize = .zero
    /// 내용 크기는 SwiftUI가 잰 값(onSize)을 쓴다. 화면이 바뀌는 중간에 0×0이 오면 무시한다.
    private func place(_ measured: CGSize? = nil) {
        let m = MenuPanelWindow.margin
        var size = measured ?? host.fittingSize
        if size.width < 1 || size.height < 1 { size = lastSize }
        guard size.width >= 1, size.height >= 1 else { return }
        lastSize = size
        let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: anchor.midX, y: anchor.midY)) } ?? NSScreen.main
        let vf = screen?.visibleFrame ?? .zero
        // 왼쪽 끝은 첫 화면(격자) 폭으로 정해 고정한다: 세부 화면이 넓어져도 오른쪽으로만 자란다 (제어 센터와 같다)
        let glassW = size.width - m.left - m.right
        var gx = anchor.midX - MenuPanelView.width / 2
        if vf.width > 0 { gx = min(max(gx, vf.minX + 8), vf.maxX - 8 - max(glassW, MenuPanelView.width)) }
        // 메뉴 막대 아래 끝에서 잰다: 아이콘 단추는 메뉴 막대보다 짧을 수 있다 (노치 있는 화면: 막대 38pt, 단추 아래 끝은 31pt)
        let barBottom = anchor == .zero ? vf.maxY : min(anchor.minY, vf.maxY < (screen?.frame.maxY ?? vf.maxY) ? vf.maxY : anchor.minY)
        let top = barBottom - MenuPanelWindow.gap + m.top
        setFrame(NSRect(x: gx - m.left, y: top - size.height, width: size.width, height: size.height), display: true)
    }
}

/// 패널 창의 내용: 여백(그림자 자리) + 위에서 내려오며 커지는 등장
struct MenuPanelHost: View {
    @ObservedObject var model: MenuModel
    let onSize: (CGSize) -> Void
    var onHalo: ([HaloShape]) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let m = MenuPanelWindow.margin
        MenuPanelView(model: model)
            .onPreferenceChange(HaloShapesKey.self) { onHalo($0) }
            .scaleEffect(model.panelOpen || reduceMotion ? 1 : 0.94, anchor: .top)
            .opacity(model.panelOpen ? 1 : 0)
            .padding(EdgeInsets(top: m.top, leading: m.left, bottom: m.bottom, trailing: m.right))
            .fixedSize()
            .background(GeometryReader { g in Color.clear.onAppear { onSize(g.size) }.onChange(of: g.size) { onSize($0) } })
            // 창 안에서 늘 왼쪽 위에 붙인다: 창 크기가 바뀌는 순간 가운데로 밀려 내용이 튀지 않게
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// 다른 앱(Figma)을 앞에 둔 채로 키 입력을 받는 창.
final class FloatingPanel: NSPanel {
    init(contentRect: NSRect, borderless: Bool) {
        super.init(contentRect: contentRect,
                   styleMask: borderless ? [.borderless, .nonactivatingPanel]
                                         : [.titled, .fullSizeContentView, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = !borderless
        if !borderless {
            titleVisibility = .hidden
            titlebarAppearsTransparent = true
            standardWindowButton(.closeButton)?.isHidden = true
            standardWindowButton(.miniaturizeButton)?.isHidden = true
            standardWindowButton(.zoomButton)?.isHidden = true
        }
    }
    override var canBecomeKey: Bool { true }

    /// 나타나고 사라질 때 툭 튀지 않게 투명도로 넘긴다. 같은 요청이 반복돼도 한 번만 움직인다.
    private(set) var shown = false
    func fadeIn(key: Bool = false) {
        if shown { if key { makeKey() }; return }
        shown = true
        if !isVisible { alphaValue = 0 }
        if key { makeKeyAndOrderFront(nil) } else { orderFront(nil) }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.1
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
        }
    }
    // MARK: 페이지 버튼의 등장, 퇴장
    // 제자리에서 스르르 나타나고 스르르 사라진다 (위치는 움직이지 않는다). 값을 정한 기준:
    //  - 길이는 Figma 화면이 쓰는 값에 맞춘다: --duration-md 0.2초(나타날 때), --duration-sm 0.1초(사라질 때).
    //    사라지는 쪽이 짧은 것은 흔한 원칙이다. 나가는 것은 더 볼 필요가 없으니 빨리 비켜야 하고,
    //    특히 여기서는 패널이 버튼 자리를 덮으므로 오래 남으면 패널 위에 겹쳐 보인다.
    //  - 나타날 때는 감속(ease-out): 초반에 빠르게 또렷해지고 끝에서 천천히 자리 잡는다.
    //    전체 시간의 40%에서 이미 80%쯤 보여서 "바로 떴다"고 느껴지고, 마지막은 튀지 않게 스며든다.
    //  - 사라질 때도 초반에 깊게 빠진다: 패널이 나타난 직후 0.04초 안에 대부분 흐려져서
    //    패널 내용과 겹쳐 보이는 시간이 거의 없고, 남은 시간 동안 잔상처럼 마저 사라진다.
    static let enterDuration = 0.2
    static let exitDuration = 0.1
    static let enterCurve = CAMediaTimingFunction(controlPoints: 0.0, 0.0, 0.2, 1.0)   // 감속
    static let exitCurve = CAMediaTimingFunction(controlPoints: 0.2, 0.0, 0.0, 1.0)    // 초반에 깊게
    private var restFrame = NSRect.zero

    /// 자리 잡을 위치. 보이는 중이면 바로 맞춘다 (분할 경계를 움직일 때는 애니메이션 없이 따라간다).
    func place(_ frame: NSRect) {
        restFrame = frame
        if self.frame != frame { setFrame(frame, display: true) }
    }

    func appear(at frame: NSRect) {
        place(frame)
        guard !shown else { return }
        shown = true
        if !isVisible { alphaValue = 0 }   // 사라지던 중이면 그 투명도에서 이어서 돌아온다
        orderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = FloatingPanel.enterDuration
            ctx.timingFunction = FloatingPanel.enterCurve
            animator().alphaValue = 1
        }
    }

    func disappear() {
        guard shown else { return }
        shown = false
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = FloatingPanel.exitDuration
            ctx.timingFunction = FloatingPanel.exitCurve
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            if self?.shown == false { self?.orderOut(nil) }
        })
    }

    func fadeOut() {
        guard shown else { return }
        shown = false
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.06
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            if self?.shown == false { self?.orderOut(nil) }
        })
    }
}

struct PaletteItem: Identifiable, Equatable {
    let id: String
    let entry: PageEntry
    let section: String?     // 이 줄 위에 붙는 구역 이름
    let isCurrent: Bool
}

final class PaletteModel: ObservableObject {
    @Published var query = "" { didSet { rebuild(); selection = 0 } }
    @Published var selection = 0
    @Published private(set) var items: [PaletteItem] = []
    @Published var fileName = ""
    @Published var note: String?
    @Published var loading = false
    @Published var style = FigmaStyle(dark: true)
    var book = PageBook() { didSet { rebuild() } }

    func rebuild() {
        let words = query.lowercased().split(separator: " ").map(String.init)
        func matches(_ e: PageEntry) -> Bool {
            let t = e.label.lowercased()
            return words.allSatisfy { t.contains($0) }
        }
        var out: [PaletteItem] = []
        if words.isEmpty {
            let recent = book.recent.compactMap { book.resolve($0) }.filter { $0 != book.current }.prefix(5)
            for (i, e) in recent.enumerated() {
                out.append(PaletteItem(id: "r\(e.index)", entry: e, section: i == 0 ? L("최근", "Recent") : nil, isCurrent: false))
            }
        }
        for (i, e) in book.pages.filter(matches).enumerated() {
            let section = words.isEmpty && i == 0 ? L("모든 페이지", "All pages") : nil
            out.append(PaletteItem(id: "p\(e.index)", entry: e, section: section, isCurrent: e == book.current))
        }
        items = out
        if selection >= items.count { selection = max(0, items.count - 1) }
    }
}

struct PaletteView: View {
    @ObservedObject var model: PaletteModel
    let choose: (PageEntry) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        let st = model.style
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(st.secondary)
                TextField(L("페이지로 이동…", "Go to page…"), text: $model.query)
                    .textFieldStyle(.plain)
                    .font(FigmaStyle.font(13))
                    .foregroundStyle(st.text)
                    .focused($focused)
                if model.loading { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 14).frame(height: 44)
            Rectangle().fill(st.border).frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(model.items.enumerated()), id: \.element.id) { i, item in
                            if let s = item.section {
                                Text(s).font(FigmaStyle.font(strong: true)).foregroundStyle(st.secondary)
                                    .padding(.horizontal, 16).padding(.top, i == 0 ? 8 : 12).padding(.bottom, 4)
                            }
                            row(item, selected: i == model.selection, st)
                                .id(item.id)
                                .contentShape(Rectangle())
                                .onTapGesture { choose(item.entry) }
                                .onHover { if $0 { model.selection = i } }
                        }
                        if model.items.isEmpty {
                            Text(model.loading ? L("페이지 목록을 읽는 중…", "Reading pages…")
                                               : L("맞는 페이지가 없어요", "No matching pages"))
                                .font(FigmaStyle.font()).foregroundStyle(st.secondary).padding(16)
                        }
                    }
                    .padding(.bottom, 8)
                }
                .onChange(of: model.selection) { i in
                    if model.items.indices.contains(i) { proxy.scrollTo(model.items[i].id) }
                }
            }
            Rectangle().fill(st.border).frame(height: 1)
            HStack {
                Text(model.note ?? model.fileName).lineLimit(1)
                    .foregroundStyle(model.note == nil ? st.secondary : Color.orange)
                Spacer()
                Text(L("↑↓ 선택  ⏎ 이동  esc 닫기", "↑↓ select  ⏎ go  esc close")).foregroundStyle(st.secondary)
            }
            .font(FigmaStyle.font())
            .padding(.horizontal, 16).frame(height: 32)
        }
        .frame(width: 460, height: 420)
        .modifier(Elevated(style: st, level: .menu))
        .onAppear { DispatchQueue.main.async { focused = true } }
    }

    private func row(_ item: PaletteItem, selected: Bool, _ st: FigmaStyle) -> some View {
        let child = item.entry.label.hasPrefix("ㄴ")
        let name = child ? String(item.entry.label.dropFirst()).trimmingCharacters(in: .whitespaces) : item.entry.label
        return HStack(spacing: 8) {
            Image(systemName: item.isCurrent ? "checkmark" : "doc")
                .font(.system(size: 12, weight: .light))
                .foregroundStyle(item.isCurrent ? st.text : st.secondary)
                .frame(width: 16)
            Text(name).lineLimit(1).font(FigmaStyle.font()).tracking(0.055)
            Spacer()
        }
        .padding(.leading, child ? 26 : 10).padding(.trailing, 10).frame(height: 32)
        .foregroundStyle(st.text)
        .background(selected ? st.hover : Color.clear, in: RoundedRectangle(cornerRadius: FigmaStyle.buttonRadius))
        .padding(.horizontal, 8)
    }
}

struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// 페이지 버튼 자리 (설정 > 페이지 이동 > 위치)
enum PageChipPlace: Int {
    case bottomLeft = 0     // 왼쪽 아래, 도구 막대와 같은 줄 (기본)
    case topLeft = 1        // 왼쪽 위 파일 이름 칸 바로 오른쪽
    case topCenter = 2      // 위쪽 줄 가운데
    static let topLeftY: CGFloat = 8 + 48 + 8   // 위 여백 + 파일 이름 칸 높이 + 간격
}

/// 왼쪽 아래에 떠 있는 버튼: ‹ 지금 페이지 ›
/// Figma 아래쪽 도구 막대와 높이(48), 모양을 맞추고, 폭은 도구 막대까지 남은 공간에 맞춰 줄어든다.
final class ChipModel: ObservableObject {
    @Published var title = L("페이지", "Pages")
    @Published var canBack = false
    @Published var canForward = false
    @Published var busy = false
    @Published var width: CGFloat = ChipModel.maxWidth
    @Published var rowHeight: CGFloat = ChipModel.height   // 위쪽 자리에서는 Figma 파일 이름 칸 높이에 맞춘다
    @Published var style = FigmaStyle(dark: true)
    @Published var windowClip: CGRect?   // 버튼 창 안에서 본 Figma 창 영역
    @Published var hovering = false      // 마우스가 올라가 있는지
    @Published var peekArrows = false    // 단축키로 뒤로, 앞으로를 눌렀는데 갈 곳이 없을 때 ‹ › 를 잠깐 보여 준다
    static let height: CGFloat = 48
    static let windowRadius: CGFloat = 16  // macOS 창 모서리
    static let maxWidth: CGFloat = 280
    static let titleWidth: CGFloat = 96      // 페이지 이름이 몇 글자라도 들어가는 최소 폭 (여백 16 + 아이콘 32 + 글자 약 4자)
    static let arrowsWidth: CGFloat = 130    // ‹ › 를 넣고도 이름이 두세 글자 남는 최소 폭. 이보다 좁으면 이름을 지키고 ‹ › 는 띄우지 않는다
    static let squareWidth: CGFloat = height // 이름이 안 들어가면 아이콘 하나만 있는 정사각형, 그것도 안 되면 숨긴다

    /// 도구 막대까지 남은 공간에 맞는 폭. nil이면 숨긴다.
    static func width(for space: CGFloat) -> CGFloat? {
        if space >= titleWidth { return min(maxWidth, space) }
        if space >= squareWidth { return squareWidth }
        return nil
    }
    var compact: Bool { width < ChipModel.titleWidth }
}

/// 페이지 버튼 왼쪽 아이콘. 평소엔 문서, 페이지를 읽는 동안 모래시계.
struct ChipIcon: View {
    let busy: Bool
    let color: Color

    var body: some View {
        Image(systemName: busy ? "hourglass" : "doc")
            .font(.system(size: 13, weight: .light))
            .foregroundStyle(color)
            .frame(width: 24, height: 24)
    }
}

struct ChipView: View {
    @ObservedObject var model: ChipModel
    let back: () -> Void
    let open: () -> Void
    let forward: () -> Void

    // Figma 도구 막대: 높이 48, 안쪽 여백 8, 버튼 32×32(아이콘 24 + 여백 4), 버튼 사이 1
    var body: some View {
        let st = model.style
        // 좁을 때는 아이콘 하나만 있는 정사각형. 넓을 때는 페이지 이름과 오른쪽 끝의 ‹ › 를 늘 보여 준다
        // (마우스를 올릴 때만 보이게 했더니 있다는 걸 잊어버렸다).
        // 아이콘과 이름은 그 자리에 둔다 (마우스를 올려도 읽던 글자가 움직이지 않게).
        // ⌄ 표시는 두지 않는다: 마우스를 올리면 ‹ › 에 밀려 사라져서, 누르려는 순간에 단서가 없어졌다.
        // 페이지 이름은 항상 보인다. 이름이 들어갈 자리가 모자랄 만큼 좁으면 ‹ › 를 띄우지 않는다.
        let showArrows = model.width >= ChipModel.arrowsWidth
        let showTitle = !model.compact
        HStack(spacing: 1) {
            Button(action: open) {
                HStack(spacing: 4) {
                    ChipIcon(busy: model.busy, color: st.text)
                    if showTitle {
                        // 페이지가 바뀌면 이름이 바로 바뀌지 않고 겹쳐지듯 넘어간다
                        Text(model.title).font(FigmaStyle.font()).tracking(0.055)
                            .lineLimit(1).truncationMode(.tail).foregroundStyle(st.text)
                            .id(model.title)
                            .transition(.opacity)
                        Spacer(minLength: 0)
                    }
                }
                .padding(.leading, 4).padding(.trailing, showTitle ? 2 : 4)
                .frame(maxWidth: showTitle || !showArrows ? .infinity : nil, minHeight: 32, maxHeight: 32,
                       alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(FigmaButtonStyle(style: st))
            .accessibilityLabel(L("페이지로 이동, 지금 \(model.title)", "Go to page, current \(model.title)"))
            if showArrows {
                if !showTitle { Spacer(minLength: 0) }
                Group {
                    arrow("chevron.left", enabled: model.canBack, action: back,
                          help: L("이전 페이지", "Previous page"))
                    arrow("chevron.right", enabled: model.canForward, action: forward,
                          help: L("다음 페이지", "Next page"))
                }
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 6)), removal: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: showArrows)
        .animation(.easeInOut(duration: 0.2), value: model.title)
        .padding(8)
        .frame(width: model.width, height: model.rowHeight)
        .contentShape(Rectangle())
        .onHover { model.hovering = $0 }  // 버튼 전체(여백 포함)에 올라갔을 때
        .modifier(Elevated(style: st))
        .drawingGroup()  // 버튼 전체를 한 장으로 그려서 넘긴다 (모니터에서 확인한 방식)
        // 그림자가 Figma 창 밖(바탕화면)으로 번지면 창의 둥근 모서리가 네모나게 메워져 보인다. 창 모양으로 자른다.
        .mask(alignment: .topLeading) {
            if let c = model.windowClip {
                RoundedRectangle(cornerRadius: ChipModel.windowRadius, style: .continuous)
                    .frame(width: c.width, height: c.height)
                    .offset(x: c.minX, y: c.minY)
            } else {
                Rectangle()
            }
        }
    }

    private func arrow(_ symbol: String, enabled: Bool, action: @escaping () -> Void, help: String) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .regular))
                .frame(width: 24, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(FigmaButtonStyle(style: model.style, enabled: enabled))
        .foregroundStyle(enabled ? model.style.text : model.style.disabled)
        .disabled(!enabled)
        .accessibilityLabel(help)
    }
}

// MARK: - 페이지 바로가기 관리

/// 왼쪽 아래 버튼, 바로가기 창을 엔진의 페이지 기록과 이어 준다.
final class PageNavigator: NSObject, NSWindowDelegate {
    let engine: Engine
    var showChip = true { didSet { applyChipPlace() } }
    var chipPlace: PageChipPlace = .bottomLeft { didSet { applyChipPlace() } }
    /// 버튼이 화면 왼쪽 끝 가까이에 있을 때만, 버튼을 누르러 가다 패널이 펼쳐지지 않게 그 높이의 끝 반응을 끈다.
    private func applyChipPlace() {
        engine.protectButtonBand = showChip && chipPlace == .bottomLeft   // 위쪽 자리는 화면 끝에서 떨어져 있다
        engine.buttonBandAtTop = false
        sync()
    }

    private var palette: FloatingPanel?
    private let paletteModel = PaletteModel()
    private weak var palettePane: Pane?
    private var keyMonitor: Any?
    private var chips: [ObjectIdentifier: (panel: FloatingPanel, model: ChipModel)] = [:]

    init(engine: Engine) {
        self.engine = engine
        super.init()
        engine.onPagesChanged = { [weak self] in self?.sync() }
        // 앱을 오갈 때 다음 확인(0.25초)을 기다리지 않고 바로 버튼을 띄우거나 감춘다.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.tick()
            self?.sync()
        }
    }

    /// 0.04초마다 엔진 다음에 불린다. Figma가 앞에 있는지에 따라 버튼을 켜고 끈다.
    private var lastSync: TimeInterval = 0
    private var lastStyleRead: TimeInterval = -10
    private var lastActivity: TimeInterval = 0
    private var style = FigmaStyle(dark: true)
    func tick() {
        let figmaFront = engine.isFigmaActive && AXTrust.ok
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastSync > 0.25 { sync(); lastSync = now }
        if now - lastActivity >= 1 {
            lastActivity = now
            let pane = engine.targetPane()
            ActivityLog.shared.tick(figmaFront: figmaFront, file: pane?.fileKey,
                                    page: pane.flatMap { engine.book(for: $0).current?.label },
                                    ai: figmaFront || !ActivityLog.shared.enabled ? nil : AIFront.current())
        }
    }

    private func pane(_ id: ObjectIdentifier?) -> Pane? {
        if let id { return engine.visiblePanes.first { ObjectIdentifier($0) == id } }
        return engine.targetPane()
    }

    // MARK: 이동

    /// 갈 곳이 없으면 아무 일도 안 일어난 것처럼 보인다. 흐린 ‹ › 를 잠깐 띄워서 "더 갈 곳이 없다"를 알린다.
    private func flashArrows(_ p: Pane) {
        guard let chip = chips[ObjectIdentifier(p)] else { return }
        chip.model.peekArrows = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { chip.model.peekArrows = false }
    }

    func back(_ id: ObjectIdentifier?) {
        guard let p = pane(id) else { return }
        if engine.book(for: p).back.isEmpty { flashArrows(p); return }
        if let why = engine.goBack(p) { NSSound.beep(); log("back refused: \(why)") }
    }

    func forward(_ id: ObjectIdentifier?) {
        guard let p = pane(id) else { return }
        if engine.book(for: p).forward.isEmpty { flashArrows(p); return }
        if let why = engine.goForward(p) { NSSound.beep(); log("forward refused: \(why)") }
    }

    // MARK: 바로가기 창

    func openPalette(for id: ObjectIdentifier? = nil) {
        guard let p = pane(id) else { NSSound.beep(); return }
        if palette?.shown == true && palettePane === p { closePalette(); return }
        ActivityLog.shared.note(.palette)
        palettePane = p
        engine.ensurePages(p)
        paletteModel.query = ""
        paletteModel.note = p.mode == .hidden
            ? L("UI를 숨긴 상태(⌘\\)에서는 페이지를 옮길 수 없어요", "Show the UI (⌘\\) to switch pages") : nil
        refreshPalette()

        let panel = palette ?? makePalette()
        let area = cocoaRect(fromAX: p.frame)
        // 화면 위에서 140pt 아래. 창이 낮아서 아래로 넘치면 화면 안에 들어오게 올린다.
        let y = max(area.minY + 8, area.maxY - 140 - 420)
        panel.setFrameOrigin(NSPoint(x: area.midX - 230 - FigmaStyle.shadowMargin, y: y - FigmaStyle.shadowMargin))
        panel.fadeIn(key: true)
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                self?.handleKey(e) == true ? nil : e
            }
        }
    }

    private func makePalette() -> FloatingPanel {
        let m = FigmaStyle.shadowMargin
        let panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 460 + m * 2, height: 420 + m * 2), borderless: true)
        panel.contentView = NSHostingView(rootView: PaletteView(model: paletteModel, choose: { [weak self] in self?.choose($0) }))
        panel.delegate = self
        palette = panel
        return panel
    }

    private func refreshPalette() {
        guard let p = palettePane else { return }
        paletteModel.book = engine.book(for: p)
        paletteModel.fileName = p.fileKey
        paletteModel.loading = engine.pageJob?.pane === p && paletteModel.book.pages.isEmpty
    }

    private func handleKey(_ e: NSEvent) -> Bool {
        guard palette?.isKeyWindow == true else { return false }
        switch e.keyCode {
        case 125: paletteModel.selection = min(paletteModel.selection + 1, max(0, paletteModel.items.count - 1)); return true
        case 126: paletteModel.selection = max(paletteModel.selection - 1, 0); return true
        case 36, 76:
            if paletteModel.items.indices.contains(paletteModel.selection) {
                choose(paletteModel.items[paletteModel.selection].entry)
            }
            return true
        case 53: closePalette(); return true
        default: return false
        }
    }

    private func choose(_ entry: PageEntry) {
        guard let p = palettePane else { return }
        if let why = engine.go(entry, in: p) { paletteModel.note = why; NSSound.beep(); return }
        closePalette()
    }

    func closePalette() {
        palette?.fadeOut()
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
    }

    func windowDidResignKey(_ notification: Notification) {
        if (notification.object as? NSWindow) === palette { closePalette() }
    }

    // MARK: 왼쪽 아래 버튼

    func sync() {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastStyleRead > 2 { style = FigmaStyle.current(); lastStyleRead = now }
        if paletteModel.style != style { paletteModel.style = style }
        if palette?.isVisible == true { refreshPalette() }
        let front = engine.isFigmaActive && AXTrust.ok && showChip
        var seen = Set<ObjectIdentifier>()
        // Figma의 메뉴, 팝업은 Figma 창 안에 그려져서, 그 위에 뜬 페이지 버튼이 가릴 수 있다. 열려 있는 동안은 숨긴다.
        for p in engine.visiblePanes where front && p.mode == .minimized && !p.popupOpen {
            let id = ObjectIdentifier(p)
            seen.insert(id)
            let chip = chips[id] ?? makeChip(id)
            let b = engine.book(for: p)
            let busy = engine.pageJob?.pane === p
            let title = b.current?.label.replacingOccurrences(of: "ㄴ ", with: "")
                ?? (busy ? L("페이지 읽는 중…", "Reading pages…") : L("페이지 선택", "Choose page"))
            if chip.model.title != title { chip.model.title = title }
            if chip.model.canBack != !b.back.isEmpty { chip.model.canBack = !b.back.isEmpty }
            if chip.model.canForward != !b.forward.isEmpty { chip.model.canForward = !b.forward.isEmpty }
            if chip.model.busy != busy { chip.model.busy = busy }
            // 자리는 설정(페이지 버튼 위치)에 따른다.
            //  왼쪽 아래: Figma 아래쪽 도구 막대와 같은 줄, 같은 높이. 폭은 도구 막대 왼쪽 끝까지 남은 공간에 맞춰 줄이고, 아주 좁으면 숨긴다.
            //  왼쪽 위: 왼쪽 위 파일 이름 칸 바로 아래.   가운데 위: 위쪽 줄 가운데 (파일 이름 칸과 공유 칸 사이).
            let axFrame: CGRect
            switch chipPlace {
            case .bottomLeft:
                let left = p.frame.minX + 12
                // 도구 막대는 화면 가운데, 아래 12pt에 놓인다. 폭만 가끔 읽은 값을 쓰고 위치는 화면 크기에서 바로 계산해서,
                // 분할 경계를 움직이는 동안에도 늦지 않게 따라간다.
                let barWidth = p.toolbar?.width ?? 586
                let bar = CGRect(x: p.frame.midX - barWidth / 2, y: p.frame.maxY - 12 - ChipModel.height,
                                 width: barWidth, height: ChipModel.height)
                // 공간이 다시 생기면 다음 확인(0.25초)에서 저절로 다시 나타난다.
                guard let width = ChipModel.width(for: bar.minX - 8 - left) else { seen.remove(id); continue }
                if chip.model.width != width { chip.model.width = width }
                if chip.model.rowHeight != ChipModel.height { chip.model.rowHeight = ChipModel.height }
                axFrame = CGRect(x: left, y: bar.midY - ChipModel.height / 2, width: width, height: ChipModel.height)
            case .topLeft:
                // 왼쪽 위 파일 이름 칸 바로 오른쪽, 같은 줄, 같은 높이. 폭은 원래대로(최대 280, 가운데를 넘지 않게).
                let pill = p.filePill
                let x = (pill?.maxX ?? p.frame.minX + 12 + 200) + 8
                guard let width = ChipModel.width(for: min(ChipModel.maxWidth, p.frame.midX - x)) else { seen.remove(id); continue }
                if chip.model.width != width { chip.model.width = width }
                let hgt = pill?.height ?? ChipModel.height
                if chip.model.rowHeight != hgt { chip.model.rowHeight = hgt }
                axFrame = CGRect(x: x, y: pill?.minY ?? p.frame.minY + 8, width: width, height: hgt)
            case .topCenter:
                // 위쪽 줄의 왼쪽 파일 이름 칸, 오른쪽 공유 칸(각 약 260pt)과 겹치지 않는 폭
                guard let width = ChipModel.width(for: min(ChipModel.maxWidth, p.frame.width - 2 * 272)) else { seen.remove(id); continue }
                if chip.model.width != width { chip.model.width = width }
                // 위쪽 줄의 파일 이름 칸과 같은 높이, 같은 줄
                let hgt = p.filePill?.height ?? ChipModel.height
                if chip.model.rowHeight != hgt { chip.model.rowHeight = hgt }
                axFrame = CGRect(x: p.frame.midX - width / 2, y: p.filePill?.minY ?? p.frame.minY + 8, width: width, height: hgt)
            }
            if chip.model.style != style { chip.model.style = style }
            let panelAX = axFrame.insetBy(dx: -FigmaStyle.shadowMargin, dy: -FigmaStyle.shadowMargin)
            let clip = engine.windowFrame.map { $0.offsetBy(dx: -panelAX.minX, dy: -panelAX.minY) }
            if chip.model.windowClip != clip { chip.model.windowClip = clip }
            let frame = cocoaRect(fromAX: panelAX)
            if !chip.panel.shown { log("button show x=\(Int(p.frame.minX)) mode=\(p.mode) popup=\(p.popupOpen)") }
            chip.panel.appear(at: frame)   // 이미 나와 있으면 자리만 맞춘다
        }
        for (id, chip) in chips where !seen.contains(id) {
            if chip.panel.shown { log("button hide (front=\(front))") }
            chip.panel.disappear()
            if chip.model.hovering { chip.model.hovering = false }  // 숨는 동안에는 마우스가 나가는 신호를 못 받으므로 직접 풀어 둔다 (같은 값을 다시 넣으면 버튼을 다시 그린다)
            if !engine.visiblePanes.contains(where: { ObjectIdentifier($0) == id }) { chips[id] = nil }
        }
    }

    private func makeChip(_ id: ObjectIdentifier) -> (panel: FloatingPanel, model: ChipModel) {
        let model = ChipModel()
        let panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 32), borderless: true)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)  // 이동 중 덮개보다 위
        panel.contentView = NSHostingView(rootView: ChipView(
            model: model,
            back: { [weak self] in self?.back(id) },
            open: { [weak self] in self?.openPalette(for: id) },
            forward: { [weak self] in self?.forward(id) }))
        let chip = (panel: panel, model: model)
        chips[id] = chip
        return chip
    }
}

// MARK: - 안내 창

/// 환영 창(WelcomeView, MenuPanel.swift)의 상태. 처음 실행할 때와 패널의 "사용법"에서 연다. 권한 상태를 1초마다 다시 읽는다.
final class GuideModel: ObservableObject {
    @Published var trusted = uiTrusted()
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    private var timer: Timer?

    init() {
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = uiTrusted()
            if now != self.trusted { self.trusted = now }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            log("launch at login failed: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

// MARK: - 메뉴 막대 앱

/// 화면 끝에 닿은 뒤 펼치기까지의 빠르기. (화면 끝에서 기다리는 시간, 분할 화면 경계에서 기다리는 시간)
enum RevealSpeed: CaseIterable {
    case instant, quick, relaxed
    var values: (TimeInterval, TimeInterval) {
        switch self {
        case .instant: return (0, 0.08)
        case .quick: return (0.06, 0.18)
        case .relaxed: return (0.3, 0.45)
        }
    }
    var title: String {
        switch self {
        case .instant: return L("바로", "Instantly")
        case .quick: return L("빠르게 (기본)", "Quickly (default)")
        case .relaxed: return L("천천히", "Slowly")
        }
    }
}

/// 패널을 벗어난 뒤 접히기까지의 빠르기. (기다리는 시간, 패널 밖 여유 폭)
enum CollapseSpeed: CaseIterable {
    case instant, quick, relaxed
    var values: (TimeInterval, CGFloat) {
        switch self {
        case .instant: return (0, 0)
        case .quick: return (0.12, 12)
        case .relaxed: return (0.4, 30)
        }
    }
    var title: String {
        switch self {
        case .instant: return L("바로", "Instantly")
        case .quick: return L("빠르게 (기본)", "Quickly (default)")
        case .relaxed: return L("여유 있게", "Relaxed")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let engine = Engine()
    lazy var pages = PageNavigator(engine: engine)
    /// 북마크바 펼치기 (ChromeBar.swift). Chrome, Aside 처럼 Chrome 바탕 브라우저마다 하나씩, 앞에 온 브라우저 것만 돈다.
    let chromeBars = ChromeBar.browsers.map { ChromeBar(bundleID: $0.id) }
    let summary = SummaryWindow()
    var statusItem: NSStatusItem!
    var timer: Timer?
    var guideWindow: NSWindow?
    var whatsNewWindow: NSWindow?
    var settingsWindow: NSWindow?
    // 메뉴 막대 아이콘(Marks.swift)과, 아이콘을 누르면 뜨는 패널(MenuPanel.swift)
    var player: MarkPlayer!
    private var statusTitleKey = ""
    private var workTick: Timer?
    let menuModel = MenuModel()
    private var panelWindow: MenuPanelWindow?
    /// 패널을 붙이는 보이지 않는 창. 연 순간 메뉴 막대 아이콘 칸 자리에 놓는다.
    /// 아이콘 칸에 직접 붙이면 온도를 켜고 끌 때 칸 폭이 바뀌어 패널이 좌우로 흔들린다.
    private var outsideClick: Any?
    private var selectMonitor: Any?   // Figma에서 클릭을 떼거나 키를 치면 곧바로 선택을 본다 (선택하면 꺼내기)
    private var pressClosed: (time: TimeInterval, point: NSPoint)?      // 바깥 누름으로 닫은 때와 자리
    private var insideClick: Any?
    let defaults = UserDefaults.standard
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 화면 확인 모드에서만: LAYERHOVER_APPEARANCE=light|dark 로 테마를 정해 그린다
        if uiPreview, let a = ProcessInfo.processInfo.environment["LAYERHOVER_APPEARANCE"] {
            NSApp.appearance = NSAppearance(named: a == "light" ? .aqua : .darkAqua)
        }
        log("launch v\(version) pid=\(getpid()) trusted=\(AXIsProcessTrusted()) path=\(Bundle.main.bundlePath)")
        // 측정용: 읽는 빠르기를 고정한다 (--force-pace busy|calm|away). 누르지 않고도 그 상태의 CPU를 재려고 둔다.
        // 마우스 움직임은 실제 값을 그대로 쓴다 (끝 감지는 평소대로 돈다).
        if let i = args.firstIndex(of: "--force-pace"), i + 1 < args.count,
           let fixed = ["busy": 0.5, "calm": 10, "away": 100][args[i + 1]] {
            let real = engine.inputAge, away = args[i + 1] == "away"
            engine.inputAge = { type in
                if type == .mouseMoved { return real(type) }
                if type == Engine.anyInput { return away ? 100 : min(real(type), 10) }
                return fixed
            }
            log("pace forced: \(args[i + 1])")
        }
        migrateFromOldName()   // ActivityLog, 설정을 읽기 전에 해야 한다
        defaults.register(defaults: ["enabled": true, "rightEdge": false, "minimizeByDefault": true, "openOnSelect": true,
                                     "collapseDelay": 0.12, "leaveMargin": 12.0,
                                     "hardDwell": 0.06, "softDwell": 0.18,
                                     "showPageChip": true, "workLog": true, "animateMark": true, "weatherMode": 0,
                                     "showMenuBarIcon": true,
                                     "chromeBar": true, "chromeShowSpeed": 1, "chromeHideSpeed": 1])
        defaults.removeObject(forKey: "animateMark")      // 움직임 끄기 설정은 없앴다: 예전에 꺼 둔 값이 남아 멈춰 있지 않게
        ActivityLog.shared.enabled = defaults.bool(forKey: "workLog")
        engine.enabled = defaults.bool(forKey: "enabled")
        engine.rightEdge = defaults.bool(forKey: "rightEdge")
        engine.minimizeByDefault = defaults.bool(forKey: "minimizeByDefault")
        engine.openOnSelect = defaults.bool(forKey: "openOnSelect")
        engine.collapseDelay = max(0, defaults.double(forKey: "collapseDelay"))
        engine.leaveMargin = CGFloat(max(0, defaults.double(forKey: "leaveMargin")))
        engine.hardDwell = max(0, defaults.double(forKey: "hardDwell"))
        engine.softDwell = max(0, defaults.double(forKey: "softDwell"))
        pages.showChip = defaults.bool(forKey: "showPageChip")
        pages.chipPlace = PageChipPlace(rawValue: defaults.integer(forKey: "pageChipPlace")) ?? .bottomLeft

        // 1.5.0에서 바뀐 아이콘: 골라 둔 사람은 새 아이콘으로 이어 준다
        let renamed = ["lily": "magnolia", "moon": "crane", "dipper": "crane", "cairn": "pagoda"]   // 북두칠성은 학으로 바뀌었다
        if let old = defaults.string(forKey: "menuMark"), let now = renamed[old] { defaults.set(now, forKey: "menuMark") }
        // 1.6.0의 "날씨" 아이콘은 이제 따로 켜는 줄이다: 골라 두었으면 그 설정으로 옮긴다
        if defaults.string(forKey: "menuMark") == MarkLibrary.weatherID {
            defaults.set(defaults.object(forKey: "weatherTemp") as? Bool == false ? 1 : 2, forKey: "weatherMode")
            defaults.set(MarkLibrary.defaultID, forKey: "menuMark")
        }
        // 저장된 아이콘이 목록에 없으면(예: 예전 버전의 값) 기본 아이콘으로 바꿔 저장한다
        if MarkLibrary.shared.isLoaded, !MarkLibrary.shared.contains(defaults.string(forKey: "menuMark") ?? "") {
            defaults.set(MarkLibrary.defaultID, forKey: "menuMark")
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])   // 우클릭(또는 control-클릭)은 메뉴
        statusItem.button?.toolTip = "Layerhover"
        statusItem.button?.setAccessibilityLabel("Layerhover")
        // 메뉴 막대 아이콘을 숨겨 두었어도, 사람이 직접 앱을 열었으면 다시 보인다 (숨긴 뒤 돌아오는 길).
        // 로그인 때 저절로 켜졌거나, 업데이트, 언어 바꾸기로 다시 열렸을 때(--relaunch)만 숨긴 채로 둔다.
        let launchEvent = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = launchEvent?.eventID == AEEventID(kAEOpenApplication)
            && launchEvent?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        if !atLogin && !args.contains("--relaunch") && !uiPreview { defaults.set(true, forKey: "showMenuBarIcon") }
        statusItem.isVisible = uiPreview || defaults.bool(forKey: "showMenuBarIcon")
        player = MarkPlayer(library: .shared, button: statusItem.button)
        player.onSystemChange = { [weak self] in self?.refreshIcon() }
        WeatherService.shared.onChange = { [weak self] in self?.refreshIcon() }
        Updater.shared.onChange = { [weak self] in self?.syncMenuModel() }
        if !uiPreview { Updater.shared.start(); showWhatsNewIfNeeded() }
        refreshIcon()
        if weatherDemo { runWeatherDemo(); return }
        if uiPreview { showWelcomeIfNeeded(); return }
        applyChromeSpeeds()
        chromeBars.forEach { $0.setup(enabled: defaults.bool(forKey: "chromeBar")) }

        // 0.04초마다 확인한다. Figma가 뒤에 있을 때는 할 일이 거의 없으므로 6번에 한 번(약 0.25초)만 돈다.
        // (앱을 오가는 순간은 PageNavigator가 알림을 받아 바로 처리한다)
        // Figma가 앞에 있을 때만 0.04초마다 확인한다. 다른 앱을 쓰는 동안에는 2초에 한 번만 깨어나고
        // (예전엔 0.04초마다 깨어나 건너뛰기만 해도 CPU를 1~2% 썼다), Figma가 앞으로 오면 알림을 받아 바로 빨라진다.
        scheduleTimer()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.scheduleTimer()
        }

        // 권한 없이 켜진 뒤에 권한을 받으면, macOS가 이 프로세스에는 다른 앱 화면을 제대로
        // 보여 주지 않는다 (펼치기, 접기가 동작하지 않음). 권한이 생기면 스스로 다시 켠다.
        if !AXIsProcessTrusted() {
            // 시스템의 권한 요청을 바로 띄운다. 이렇게 물어야 손쉬운 사용 목록에 Layerhover가 올라가서 켤 스위치가 생긴다.
            // (기록을 지운 뒤에는 목록에서 사라지므로, 안내 창의 버튼을 누르지 않으면 켤 곳이 없었다)
            let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(prompt)
            showGuide()
            let watch = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
                guard AXIsProcessTrusted() else { return }
                timer.invalidate()
                log("permission granted while running; relaunching")
                self?.relaunch()
            }
            RunLoop.main.add(watch, forMode: .common)
        } else {
            showWelcomeIfNeeded()
        }
    }

    private var timerInterval: TimeInterval?
    /// 확인 주기를 지금 상태에 맞춘다. 같으면 그대로 둔다.
    ///  - Figma가 뒤에 있으면 2초.
    ///  - 앞에 있으면: 포인터를 가까이서 봐야 할 때(끝 가까이에서 움직임, 패널을 펼쳐 둠, 바뀌는 중, 페이지 이동 중) 0.04초,
    ///    그 밖에는 0.1초, 자리를 비우면 0.5초.
    /// tickNow: 주기가 짧아졌을 때 기다리지 않고 바로 한 번 확인한다 (확인 직후에 부를 때는 끈다).
    func scheduleTimer(tickNow: Bool = true) {
        // 끝 닿음 감시는 Figma가 앞에 있는 동안만 켠다 (다른 앱을 쓸 때는 마우스 이동을 듣지 않는다)
        if engine.edgeWatch.onEdge == nil {
            engine.edgeWatch.onEdge = { [weak self] p in self?.engine.mouseMoved(p) }
            // 주기를 늦춰 둔 동안 마우스가 움직이기 시작하면 바로 0.04초로 되돌린다 (끝으로 달려가는 속도를 처음부터 재야 한다)
            engine.edgeWatch.onWake = { [weak self] in self?.engine.noteMove(); self?.scheduleTimer() }
            // 급한 일이 생겼다 (끝에 닿음, 페이지 이동 시작, 화면이 다시 켜짐): 다음 확인을 기다리지 않고 지금 한 번 확인하고,
            // 그 결과에 맞춰 주기를 다시 정한다. 이미 0.04초로 돌고 있으면 곧 확인하므로 그대로 둔다.
            engine.onHurry = { [weak self] in
                guard let self, self.timerInterval != Engine.quickTick else { return }
                self.engine.tick(); self.pages.tick(); self.scheduleTimer(tickNow: false)
            }
        }
        if selectMonitor == nil {
            // 어떤 키인지, 어디를 눌렀는지는 쓰지 않는다: 입력이 있었다는 신호로만 쓴다.
            // Figma가 클릭에 따라 선택과 화면을 다 바꾼 뒤에 읽도록 0.1초 뒤에 본다 (바로 누르면 Figma가 펼치기를 무시할 때가 많았다).
            selectMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .keyDown]) { [weak self] e in
                if e.type == .leftMouseDown {     // 누르는 순간: 떠 있는 작은 패널보다 먼저 펼치려고 바로 본다
                    if let self, self.engine.isFigmaActive { self.engine.selectionPressed() }
                    return
                }
                let t = ProcessInfo.processInfo.systemUptime
                if e.type == .leftMouseUp {
                    self?.engine.lastClickUp = t
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                        guard let self, self.engine.isFigmaActive else { return }
                        self.engine.selectionReleased()
                    }
                } else { self?.engine.lastKeyDown = t }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    guard let self, self.engine.isFigmaActive else { return }
                    self.engine.selectionInput()
                    self.scheduleTimer()
                }
            }
        }
        engine.edgeWatch.setActive(engine.isFigmaActive && engine.enabled)
        let interval = engine.isFigmaActive || engine.pageJob != nil ? engine.tickInterval : 2.0
        guard interval != timerInterval else { return }
        let sooner = interval < (timerInterval ?? .infinity)
        timerInterval = interval
        timer?.invalidate()
        let quick = interval == Engine.quickTick
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.engine.tick()
            self.pages.tick()
            if !quick { self.engine.edgeWatch.armWake(anywhere: self.engine.pace == .away) }
            self.scheduleTimer(tickNow: false)
        }
        t.tolerance = quick ? 0.01 : interval * 0.25
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if !quick { engine.edgeWatch.armWake(anywhere: engine.pace == .away) }
        // 방금 한 확인으로 필요한 주기가 또 달라졌을 수 있다 (예: 앞으로 막 나와서 바빠짐). 한 번 더 맞춘다.
        if sooner && tickNow { engine.tick(); pages.tick(); scheduleTimer(tickNow: false) }
    }

    /// 권한을 받고 다시 켜진 뒤 한 번, "준비됐어요"와 써 보는 법을 보여 준다.
    /// 새 버전으로 바뀐 뒤 처음 켜지면 그 버전의 새로워진 점을 한 번 띄운다 (WhatsNew.swift).
    /// 처음 설치한 경우에는 적어 두기만 한다 (환영 창이 대신 뜬다). 노트를 못 읽으면 조용히 넘어간다.
    private func showWhatsNewIfNeeded() {
        let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let seen = defaults.string(forKey: WhatsNew.seenKey)
        defaults.set(current, forKey: WhatsNew.seenKey)
        guard let seen, !current.isEmpty, current.compare(seen, options: .numeric) == .orderedDescending else { return }
        WhatsNew.fetchBody(version: current) { [weak self] body in
            guard let self, let body else { return }
            let items = WhatsNew.items(fromBody: body, korean: isKorean)
            guard !items.isEmpty else { return }
            // 켜지자마자 띄우지 않고 잠깐 기다린다 (다시 열린 직후 Figma로 돌아가는 중일 수 있다)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.showWhatsNew(version: current, items: items) }
        }
    }

    func showWhatsNew(version: String, items: [String]) {
        whatsNewWindow?.close()
        let host = NSHostingController(rootView: WhatsNewView(version: version, items: items,
            close: { [weak self] in self?.whatsNewWindow?.close() })
            .background(WindowGlass().ignoresSafeArea()))
        let w = NSWindow(contentViewController: host)
        w.title = L("새로워진 점", "What's New")
        w.styleMask = [.titled, .closable, .fullSizeContentView]
        w.isOpaque = false; w.backgroundColor = .clear
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.standardWindowButton(.miniaturizeButton)?.isHidden = true
        w.standardWindowButton(.zoomButton)?.isHidden = true
        w.delegate = self
        w.center()
        // 앞으로 띄우기만 한다: Figma에서 치던 키가 이 창으로 넘어오지 않게 앱을 앞으로 가져오지 않는다
        w.orderFrontRegardless()
        whatsNewWindow = w
    }

    private func showWelcomeIfNeeded() {
        if uiPreview { runPreviewScript(); return }      // 화면 확인 모드는 설정을 바꾸지 않는다
        guard !defaults.bool(forKey: "welcomed") else { return }
        defaults.set(true, forKey: "welcomed")
        showGuide()
    }

    /// 화면 확인 모드에서 LAYERHOVER_UI_SCRIPT 로 시키는 일 (쉼표로 구분): panel, settings, welcome, summary, switch
    ///  switch 는 13개 아이콘을 차례로 골라 바뀌는 데 걸린 시간을 기록하고 원래 고른 것으로 되돌린다.
    private func runPreviewScript() {
        let steps = (ProcessInfo.processInfo.environment["LAYERHOVER_UI_SCRIPT"] ?? "").split(separator: ",").map(String.init)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [self] in
            if steps.contains("switch") {
                let original = defaults.string(forKey: "menuMark")
                var worst = 0.0
                for m in MarkLibrary.shared.marks {
                    let t0 = ProcessInfo.processInfo.systemUptime
                    selectMark(m.id)
                    let ms = (ProcessInfo.processInfo.systemUptime - t0) * 1000
                    worst = max(worst, ms)
                    let shown: String = { if case .animate(let id)? = player.display { return id }; if case .still(let id, _)? = player.display { return id }; return "?" }()
                    log("preview switch \(m.id) -> shown=\(shown) \(String(format: "%.1f", ms))ms")
                }
                if let original { defaults.set(original, forKey: "menuMark") } else { defaults.removeObject(forKey: "menuMark") }
                refreshIcon()
                log("preview switch worst=\(String(format: "%.1f", worst))ms restored=\(currentMarkID)")
            }
            if steps.contains("panel") { togglePanel() }
            if steps.contains("trace") {
                // 시험용: 패널 상태가 바뀔 때마다 기록한다 (--verbose 면 stderr). 화면을 찍지 않고 누르기를 확인할 때 쓴다
                var last = ""
                Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                    guard let m = self?.menuModel else { return }
                    let s = "open=\(self?.panelWindow?.isOpen == true) opens=\(self?.panelWindow?.opens ?? 0) detail=\(m.detail.map { "\($0)" } ?? "none") enabled=\(m.enabled) workLog=\(m.workLog)"
                    if s != last { last = s; log("trace " + s) }
                }
            }
            if steps.contains("detail") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) { menuModel.detail = .icon }
                }
            }
            if steps.contains("revealdetail") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) { menuModel.detail = .reveal }
                }
            }
            if steps.contains("settings") { showSettings() }
            if steps.contains("welcome") { showGuide() }
            if steps.contains("summary") { showSummary() }
        }
    }

    private func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open -n \"$0\"", Bundle.main.bundlePath]
        try? task.run()
        ChromeBar.keepOnQuit = true
        NSApp.terminate(nil)
    }

    /// 고른 메뉴 막대 아이콘
    var currentMarkID: String {
        let saved = defaults.string(forKey: "menuMark") ?? ""
        return MarkLibrary.shared.contains(saved) ? saved : MarkLibrary.defaultID
    }

    /// 예전 이름(EdgePeek)으로 쓰던 설정, 파일별 페이지 목록, 작업 기록을 한 번만 옮겨 온다.
    /// 예전 것은 지우지 않는다(되돌릴 수 있게). 새 이름 쪽에 이미 값이 있으면 그대로 둔다.
    private func migrateFromOldName() {
        guard !defaults.bool(forKey: "migratedFromEdgePeek") else { return }
        defer { defaults.set(true, forKey: "migratedFromEdgePeek") }
        if let old = defaults.persistentDomain(forName: "app.edgepeek.EdgePeek") {
            var copied = 0
            for (k, v) in old where !k.hasPrefix("NSStatusItem") && !k.hasPrefix("NSWindow") && defaults.object(forKey: k) == nil {
                defaults.set(v, forKey: k); copied += 1
            }
            log("migrated \(copied) settings from EdgePeek")
        }
        let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let oldDir = support.appendingPathComponent("EdgePeek/Activity")
        let newDir = support.appendingPathComponent("Layerhover/Activity")
        if FileManager.default.fileExists(atPath: oldDir.path) && !FileManager.default.fileExists(atPath: newDir.path) {
            try? FileManager.default.createDirectory(at: newDir.deletingLastPathComponent(), withIntermediateDirectories: true)
            do { try FileManager.default.copyItem(at: oldDir, to: newDir); log("copied activity records from EdgePeek") }
            catch { log("activity copy failed: \(error)") }
        }
    }

    /// 메뉴 막대 아이콘을 지금 상태에 맞춘다. 무엇을 보여 줄지는 MarkRules 가 정한다.
    func refreshIcon() {
        let lib = MarkLibrary.shared, chosen = weatherDemo || weatherMode > 0 ? MarkLibrary.weatherID : currentMarkID
        // 날씨: 고른 동안만 위치, 날씨를 받는다 (화면 확인 모드에서는 권한을 묻지 않는다)
        let weather = WeatherService.shared
        if chosen == MarkLibrary.weatherID && !uiPreview { weather.start() } else { weather.stop() }
        lib.weatherMark = weatherDemo ? weatherDemoScene.mark : weather.mark
        let id = lib.resolve(chosen)
        // 온도를 켜면 값이 오기 전에도 자리를 바로 잡고 흐린 "–°" 로 받는 중임을 보여 준다
        if chosen == MarkLibrary.weatherID && (weatherDemo || weatherMode == 2) {
            if weatherDemo { updateStatusTitle("\(weatherDemoScene.temp)°") }
            else if let t = weather.temperature { updateStatusTitle("\(t)°") } else { updateStatusTitle("–°", placeholder: true) }
        } else {
            updateStatusTitle(nil)
        }
        player.update(MarkRules.Inputs(
            selected: id,
            selectedAsset: lib.asset(id).state,
            defaultAsset: id == MarkLibrary.defaultID ? lib.asset(id).state : lib.asset(MarkLibrary.defaultID).state,
            animateSetting: defaults.bool(forKey: "animateMark"),
            trusted: uiTrusted(),
            paused: !engine.enabled,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            screenAwake: player.screenAwake))
        syncMenuModel()
    }

    /// 날씨 장면 시험: 8개 장면을 예시 온도와 함께 6초씩 계속 돌린다.
    private func runWeatherDemo() {
        let scenes: [(String, Int)] = [("wx-clear", 24), ("wx-partly", 18), ("wx-cloudy", 12), ("wx-night", 9),
                                       ("wx-rain", 15), ("wx-snow", -3), ("wx-storm", 21), ("wx-fog", 6)]
        var i = 0
        func show() {
            weatherDemoScene = scenes[i % scenes.count]
            refreshIcon()
            statusItem.button?.toolTip = WeatherService.name(of: weatherDemoScene.mark)
            log("weather demo: \(weatherDemoScene.mark)")
            i += 1
        }
        show()
        Timer.scheduledTimer(withTimeInterval: 6, repeats: true) { _ in show() }
    }

    /// 날씨 아이콘 옆 온도. nil 이면 아이콘만 (정사각형 칸).
    private func updateStatusTitle(_ text: String?, placeholder: Bool = false) {
        guard let button = statusItem.button else { return }
        let want = text.map { " " + $0 } ?? ""
        let key = want + (placeholder ? "~" : "")
        guard statusTitleKey != key else { return }
        statusTitleKey = key
        if let text {
            statusItem.length = NSStatusItem.variableLength
            button.imagePosition = .imageLeft
            var attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)]
            if placeholder { attrs[.foregroundColor] = NSColor.tertiaryLabelColor }   // 값이 있을 땐 메뉴 막대 기본 색을 그대로 쓴다
            button.attributedTitle = NSAttributedString(string: " " + text, attributes: attrs)
        } else {
            button.title = ""
            button.imagePosition = .imageOnly
            statusItem.length = NSStatusItem.squareLength
        }
        button.setAccessibilityLabel(text.map { placeholder ? L("Layerhover, 날씨를 받는 중", "Layerhover, getting the weather") : "Layerhover, \(WeatherService.shared.conditionName) \($0)" } ?? "Layerhover")
        button.toolTip = placeholder ? WeatherService.shared.statusLine : "Layerhover"
        DispatchQueue.main.async { [weak self] in self?.player.relayout() }
    }

    // MARK: 패널

    /// 패널이 보여 주는 값을 지금 상태로 맞춘다
    func syncMenuModel() {
        let m = menuModel
        m.trusted = uiTrusted()
        m.enabled = engine.enabled
        m.figmaRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: figmaBundleID).isEmpty
        m.cheer = Cheer.line(trusted: m.trusted, awake: m.enabled, figmaRunning: m.figmaRunning, logging: ActivityLog.shared.enabled,
                             active: ActivityLog.shared.todayActive, streak: ActivityLog.shared.currentStreak,
                             hour: Calendar.current.component(.hour, from: Date()))
        m.todayActive = ActivityLog.shared.todayActive
        m.streak = ActivityLog.shared.currentStreak
        m.version = version
        m.marks = MarkLibrary.shared.marks
        m.selectedMark = currentMarkID
        m.menuBarIconShown = defaults.bool(forKey: "showMenuBarIcon")
        let w = WeatherService.shared
        m.weatherMode = weatherMode
        m.weatherStatus = w.statusLine
        m.weatherDenied = w.state == .denied
        m.weatherTemp = weatherDemo ? weatherDemoScene.temp : w.temperature
        let up = Updater.shared
        m.autoUpdate = up.autoInstall
        m.updateStatus = up.statusLine
        m.updateVersion = up.availableVersion
        if case .installing = up.state { m.updateBusy = true } else { m.updateBusy = up.state == .checking }
        m.weatherShowTemp = weatherMode > 0 ? weatherMode == 2 : (defaults.object(forKey: "weatherShowTemp") as? Bool ?? true)
        m.animateMark = defaults.bool(forKey: "animateMark")
        m.motionBlocked = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? L("macOS '동작 줄이기'가 켜져 있어 멈춰 있어요", "Paused because Reduce Motion is on")
            : ProcessInfo.processInfo.isLowPowerModeEnabled ? L("저전력 모드라 멈춰 있어요", "Paused in Low Power Mode") : nil
        m.reveal = RevealSpeed.allCases.firstIndex { $0.values == (engine.hardDwell, engine.softDwell) }
        m.collapse = CollapseSpeed.allCases.firstIndex { $0.values.0 == engine.collapseDelay && $0.values.1 == engine.leaveMargin }
        m.rightEdge = engine.rightEdge
        m.minimizeByDefault = engine.minimizeByDefault
        m.openOnSelect = engine.openOnSelect
        m.showChip = pages.showChip
        m.chipPlace = pages.chipPlace.rawValue
        m.workLog = ActivityLog.shared.enabled
        m.chromeBar = defaults.bool(forKey: "chromeBar")
        m.chromeShow = ChromeBar.ShowSpeed(rawValue: defaults.integer(forKey: "chromeShowSpeed"))?.rawValue
        m.chromeHide = ChromeBar.HideSpeed(rawValue: defaults.integer(forKey: "chromeHideSpeed"))?.rawValue
        m.chromeInstalled = ChromeBar.installed
        m.launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func wireMenuActions() {
        // 창을 띄우는 동작은 패널을 먼저 닫는다
        func closing(_ f: @escaping () -> Void) -> () -> Void { { [weak self] in self?.closePanel(); f() } }
        var a = MenuModel.Actions()
        a.toggleEnabled = { [weak self] in self?.toggleEnabled() }
        a.openAccessibility = closing { [weak self] in self?.openAccessibility() }
        a.openPalette = closing { [weak self] in self?.openPagePalette() }
        a.showSummary = closing { [weak self] in self?.showSummary() }
        a.selectMark = { [weak self] id in self?.selectMark(id) }
        a.toggleAnimate = { [weak self] in self?.toggleMarkAnimation() }
        a.toggleMenuBarIcon = { [weak self] in self?.setMenuBarIcon(shown: !(self?.defaults.bool(forKey: "showMenuBarIcon") ?? true)) }
        a.setWeatherMode = { [weak self] mode in
            guard let self else { return }
            self.defaults.set(mode, forKey: "weatherMode")
            if mode > 0 { self.defaults.set(mode == 2, forKey: "weatherShowTemp") }
            self.refreshIcon()
        }
        a.checkUpdate = { Updater.shared.check() }
        a.installUpdate = { Updater.shared.installNow() }
        a.toggleAutoUpdate = { [weak self] in Updater.shared.autoInstall.toggle(); self?.syncMenuModel() }
        a.setWeatherTemp = { [weak self] on in     // 온도 스위치: 기억해 두고, 날씨를 쓰는 중이면 바로 바꾼다
            guard let self else { return }
            self.defaults.set(on, forKey: "weatherShowTemp")
            if self.weatherMode > 0 { self.defaults.set(on ? 2 : 1, forKey: "weatherMode") }
            self.refreshIcon(); self.syncMenuModel()
        }
        a.openLocationSettings = closing {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!)
        }
        a.setReveal = { [weak self] i in self?.setRevealSpeed(RevealSpeed.allCases[i]) }
        a.setCollapse = { [weak self] i in self?.setSpeed(CollapseSpeed.allCases[i]) }
        a.toggleRightEdge = { [weak self] in self?.toggleRightEdge() }
        a.toggleMinimize = { [weak self] in self?.toggleMinimizeByDefault() }
        a.toggleOpenOnSelect = { [weak self] in self?.toggleOpenOnSelect() }
        a.toggleChip = { [weak self] in self?.togglePageChip() }
        a.setChipPlace = { [weak self] i in
            guard let self, let place = PageChipPlace(rawValue: i) else { return }
            self.pages.chipPlace = place
            self.defaults.set(i, forKey: "pageChipPlace")
            self.syncMenuModel()
        }
        a.toggleWorkLog = { [weak self] in self?.toggleWorkLog() }
        a.toggleChromeBar = { [weak self] in self?.toggleChromeBar() }
        a.setChromeShow = { [weak self] i in self?.setChromeSpeed(show: i) }
        a.setChromeHide = { [weak self] i in self?.setChromeSpeed(hide: i) }
        a.toggleLogin = { [weak self] in self?.toggleLogin() }
        a.setLanguage = { lang in
            guard lang != appLanguage else { return }
            UserDefaults.standard.set(lang, forKey: "appLanguage")
            // 언어는 시작할 때 정해지므로, 이 앱이 끝나면 곧바로 다시 연다
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; open \"$2\" --args --relaunch", "sh",
                           String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundleURL.path]
            try? p.run()
            ChromeBar.keepOnQuit = true
            NSApp.terminate(nil)
        }
        a.showGuide = closing { [weak self] in self?.showGuide() }
        a.showLog = closing { [weak self] in self?.showLog() }
        a.showSettings = closing { [weak self] in self?.showSettings() }
        a.quit = { [weak self] in self?.quit() }
        menuModel.actions = a
    }

    @objc func togglePanel() {
        if let e = NSApp.currentEvent, e.type == .rightMouseUp || e.modifierFlags.contains(.control) {
            showStatusMenu(); return
        }
        if panelWindow?.isOpen == true { closePanel(); return }
        // 아이콘을 누르는 순간 바깥 누름으로 잘못 알아 이미 닫았다면, 같은 누름에서 손을 뗀 것으로 다시 열지 않는다
        let pressed = pressClosed; pressClosed = nil
        if let pressed, ProcessInfo.processInfo.systemUptime - pressed.time < 0.8 {
            let m = NSEvent.mouseLocation
            if abs(m.x - pressed.point.x) < 4, abs(m.y - pressed.point.y) < 4 { return }
        }
        guard let button = statusItem.button else { return }
        if panelWindow == nil {
            wireMenuActions()
            panelWindow = MenuPanelWindow(model: menuModel) { [weak self] in self?.closePanel() }
        }
        syncMenuModel()
        ActivityLog.shared.flush()
        // 열려 있는 동안 큰 칸의 '쉬지 않고 n분'과 오늘 작업 시간을 20초마다 새로 읽는다
        workTick?.invalidate()
        let tick = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.menuModel.todayActive = ActivityLog.shared.todayActive
            self.menuModel.streak = ActivityLog.shared.currentStreak
        }
        RunLoop.main.add(tick, forMode: .common)
        workTick = tick
        // 기준은 아이콘만 있을 때의 정사각형 칸: 메뉴 막대 칸은 오른쪽 끝이 고정되고 온도가 붙으면 왼쪽으로 늘어나므로,
        // 오른쪽 끝에서 정사각형 한 칸만큼을 잡는다. 온도를 켜고 열든 끄고 열든 패널은 늘 같은 자리다.
        var rect = button.window.map { $0.convertToScreen(button.convert(button.bounds, to: nil)) } ?? .zero
        let square = NSStatusBar.system.thickness
        if rect.width > square { rect.origin.x = rect.maxX - square; rect.size.width = square }
        // 화면이 여러 개면 메뉴 막대 아이콘도 화면마다 하나씩 있다. 아이콘의 창이 가리키는 화면과
        // 지금 마우스가 있는 화면(사람이 누른 곳)이 다르면, 오른쪽 끝에서 같은 거리만큼 떨어진 그 화면의 아이콘 아래에 연다.
        let mouse = NSEvent.mouseLocation
        if let clicked = NSScreen.screens.first(where: { $0.frame.contains(mouse) }),
           let home = button.window?.screen, clicked != home {
            let fromRight = home.frame.maxX - rect.minX
            rect.origin.x = clicked.frame.maxX - fromRight
            rect.origin.y = clicked.visibleFrame.maxY
            rect.size.height = max(clicked.frame.maxY - clicked.visibleFrame.maxY, 1)
        }
        panelWindow?.open(below: rect)
        button.highlight(true)
        // 다른 앱을 누르면 닫는다 (메뉴 막대 앱은 앞에 나서지 않으므로 직접 지켜본다).
        // 메뉴 막대의 이 아이콘을 누르는 순간도 다른 앱의 누름처럼 여기로 온다 (macOS 27에서 확인). 그때 닫으면
        // 손을 뗄 때 togglePanel 이 닫힌 패널을 다시 열었다: 아이콘 위 누름은 그냥 두고, 손을 뗄 때 togglePanel 이 닫는다.
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self else { return }
            let p = NSEvent.mouseLocation
            if self.isOnStatusItem(p) { return }
            self.pressClosed = (ProcessInfo.processInfo.systemUptime, p)
            self.closePanel()
        }
        // 이 앱의 다른 창(설정 등)을 눌러도 닫는다. 메뉴 막대 아이콘은 togglePanel 이 맡는다.
        // esc 로도 닫는다 (안의 SwiftUI 가 esc 를 먼저 받아 창까지 올라오지 않을 때가 있어 직접 본다)
        insideClick = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] e in
            guard let self else { return e }
            if e.type == .keyDown {
                if e.keyCode == 53 {
                    // 펼친 칸을 보고 있으면 먼저 첫 화면으로 돌아간다 (제어 센터와 같다)
                    if self.menuModel.detail != nil {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { self.menuModel.detail = nil }
                    } else { self.closePanel() }
                    return nil
                }
                return e
            }
            if e.window !== self.panelWindow, e.window !== self.statusItem.button?.window,
               !self.isOnStatusItem(NSEvent.mouseLocation) { self.closePanel() }
            return e
        }
    }

    /// 화면의 한 점이 메뉴 막대에 있는 이 앱 아이콘 위인지. 아이콘 칸의 가로 범위에서 메뉴 막대 높이 안이면 아이콘이다
    /// (맨 위 끝까지 눌러도 아이콘이 눌린다). 화면마다 메뉴 막대가 있으면 아이콘도 화면마다 오른쪽 끝에서 같은 거리에 있다.
    private func isOnStatusItem(_ p: NSPoint) -> Bool {
        guard statusItem.isVisible, let button = statusItem.button, let win = button.window else { return false }
        let item = win.convertToScreen(button.convert(button.bounds, to: nil))
        guard let home = win.screen ?? NSScreen.screens.first(where: { $0.frame.intersects(item) }) else { return false }
        // 맨 위 줄의 점은 y 가 frame.maxY 와 같으므로 위 끝을 넣고 아래 끝을 뺀다
        guard let s = NSScreen.screens.first(where: { p.x >= $0.frame.minX && p.x < $0.frame.maxX && p.y > $0.frame.minY && p.y <= $0.frame.maxY }),
              s == home || NSScreen.screensHaveSeparateSpaces else { return false }
        let fromRight = s.frame.maxX - p.x
        guard fromRight >= home.frame.maxX - item.maxX - 1, fromRight <= home.frame.maxX - item.minX + 1 else { return false }
        let barBottom = s == home ? min(item.minY, s.visibleFrame.maxY)
                                  : s.frame.maxY - max(s.frame.maxY - s.visibleFrame.maxY, NSStatusBar.system.thickness)
        return p.y >= barBottom - 1
    }

    func closePanel() {
        guard panelWindow?.isOpen == true else { return }
        workTick?.invalidate(); workTick = nil
        panelWindow?.close(animated: true)
        statusItem.button?.highlight(false)
        if let m = outsideClick { NSEvent.removeMonitor(m); outsideClick = nil }
        if let m = insideClick { NSEvent.removeMonitor(m); insideClick = nil }
    }

    /// 날씨: 0 끔, 1 아이콘, 2 온도와 함께. 켜면 고른 아이콘 대신 날씨가 보인다.
    var weatherMode: Int { defaults.integer(forKey: "weatherMode") }

    func selectMark(_ id: String) {
        guard MarkLibrary.shared.contains(id) else { return }
        defaults.set(id, forKey: "menuMark")
        if !uiPreview { defaults.set(0, forKey: "weatherMode") }   // 아이콘을 고르면 그 아이콘을 보여 준다 (날씨는 끈다)
        refreshIcon()
    }

    /// 메뉴 막대 아이콘 보이기, 숨기기 (패널 '아이콘' 칸의 동그라미). 숨겨도 패널 꺼내기, 작업 기록은 그대로 돈다.
    /// 숨긴 동안 패널은 열린 채로 두어 바로 되돌릴 수 있게 한다. 닫은 뒤에는 Layerhover를 다시 열면 돌아온다.
    func setMenuBarIcon(shown: Bool) {
        defaults.set(shown, forKey: "showMenuBarIcon")
        if !uiPreview { statusItem.isVisible = shown }
        log("menu bar icon \(shown ? "shown" : "hidden")")
        syncMenuModel()
    }

    /// 앱을 다시 열면(Finder, Spotlight에서 한 번 더 열기): 숨겨 둔 아이콘을 되살리고 패널을 연다
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let wasHidden = !defaults.bool(forKey: "showMenuBarIcon")
        if wasHidden { setMenuBarIcon(shown: true) }
        if panelWindow?.isOpen != true {
            // 되살린 아이콘이 메뉴 막대에 자리를 잡은 뒤 그 아래에 연다
            DispatchQueue.main.asyncAfter(deadline: .now() + (wasHidden ? 0.35 : 0.05)) { [weak self] in self?.togglePanel() }
        }
        return false
    }

    @objc func toggleMarkAnimation() {
        defaults.set(!defaults.bool(forKey: "animateMark"), forKey: "animateMark")
        refreshIcon()
    }

    // MARK: 동작

    @objc func toggleEnabled() {
        engine.enabled.toggle()
        defaults.set(engine.enabled, forKey: "enabled")
        refreshIcon()
    }

    func setSpeed(_ s: CollapseSpeed) {
        (engine.collapseDelay, engine.leaveMargin) = s.values
        defaults.set(engine.collapseDelay, forKey: "collapseDelay")
        defaults.set(Double(engine.leaveMargin), forKey: "leaveMargin")
        syncMenuModel()
    }

    @objc func showSummary() { summary.show() }

    /// Chrome 북마크바 펼치기를 켜고 끈다. 끄면 켜기 전 상태(항상 표시였는지)로 되돌린다.
    func toggleChromeBar() {
        let on = !defaults.bool(forKey: "chromeBar")
        defaults.set(on, forKey: "chromeBar")
        chromeBars.forEach { if on { $0.start() } else { $0.stop() } }
        syncMenuModel()
    }

    func setChromeSpeed(show: Int? = nil, hide: Int? = nil) {
        if let show { defaults.set(show, forKey: "chromeShowSpeed") }
        if let hide { defaults.set(hide, forKey: "chromeHideSpeed") }
        applyChromeSpeeds()
        syncMenuModel()
    }

    /// 펼치기 전, 접기 전 [바로|짧게|길게]를 엔진 값으로
    func applyChromeSpeeds() {
        let show = ChromeBar.ShowSpeed(rawValue: defaults.integer(forKey: "chromeShowSpeed")) ?? .quick
        let hide = (ChromeBar.HideSpeed(rawValue: defaults.integer(forKey: "chromeHideSpeed")) ?? .quick).delay
        for bar in chromeBars {
            (bar.decider.minDwell, bar.decider.maxDwell, bar.decider.hoverSpeed) = show.values
            bar.decider.hideDelay = hide
        }
    }

    @objc func toggleWorkLog() {
        ActivityLog.shared.flush()
        ActivityLog.shared.enabled.toggle()
        defaults.set(ActivityLog.shared.enabled, forKey: "workLog")
        syncMenuModel()
    }

    func applicationWillTerminate(_ notification: Notification) {
        ActivityLog.shared.flush()
        chromeBars.forEach { $0.stop(restore: !ChromeBar.keepOnQuit) }   // 곧 다시 열릴 때(업데이트, 언어)는 북마크바를 그대로 둔다
    }

    @objc func openPagePalette() {
        // 메뉴를 닫은 뒤 Figma 화면 위에 띄운다. 다른 앱이 앞에 있으면 먼저 Figma를 앞으로 가져온다
        // (그러지 않으면 이동 창이 다른 앱 창 뒤에 묻혔다). Figma가 앞으로 온 것을 확인한 뒤에 연다.
        guard let figma = NSRunningApplication.runningApplications(withBundleIdentifier: figmaBundleID).first else { return }
        if figma.isActive {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.pages.openPalette() }
            return
        }
        figma.activate(options: [])
        func openWhenFront(_ tries: Int) {
            if figma.isActive || tries == 0 { scheduleTimer(); pages.openPalette(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { openWhenFront(tries - 1) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { openWhenFront(20) }
    }

    @objc func togglePageChip() {
        pages.showChip.toggle()
        defaults.set(pages.showChip, forKey: "showPageChip")
        syncMenuModel()
    }

    func setRevealSpeed(_ s: RevealSpeed) {
        (engine.hardDwell, engine.softDwell) = s.values
        defaults.set(engine.hardDwell, forKey: "hardDwell")
        defaults.set(engine.softDwell, forKey: "softDwell")
        syncMenuModel()
    }

    @objc func toggleMinimizeByDefault() {
        engine.minimizeByDefault.toggle()
        defaults.set(engine.minimizeByDefault, forKey: "minimizeByDefault")
        syncMenuModel()
    }

    @objc func toggleOpenOnSelect() {
        engine.openOnSelect.toggle()
        if !engine.openOnSelect { engine.releaseSelectionHolds() }
        defaults.set(engine.openOnSelect, forKey: "openOnSelect")
        syncMenuModel()
    }

    @objc func toggleRightEdge() {
        engine.rightEdge.toggle()
        defaults.set(engine.rightEdge, forKey: "rightEdge")
        syncMenuModel()
    }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert()
            a.messageText = L("자동 실행을 바꾸지 못했어요", "Couldn't change launch at login")
            a.informativeText = error.localizedDescription
            a.runModal()
        }
        syncMenuModel()
    }

    @objc func openAccessibility() {
        // 프롬프트 옵션으로 한 번 물어야 손쉬운 사용 목록에 Layerhover가 올라간다.
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(prompt)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc func showLog() {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Layerhover.log")
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc func showGuide() {
        NSApp.activate(ignoringOtherApps: true)
        if let w = guideWindow { w.makeKeyAndOrderFront(nil); return }
        let host = NSHostingController(rootView: WelcomeView(
            model: GuideModel(),
            openSettings: { [weak self] in self?.openAccessibility() },
            close: { [weak self] in self?.guideWindow?.close() }))
        let w = NSWindow(contentViewController: host)
        w.title = "Layerhover"
        w.styleMask = [.titled, .closable, .fullSizeContentView]
        w.isOpaque = false; w.backgroundColor = .clear         // 유리: 창 뒤가 비치게
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.standardWindowButton(.miniaturizeButton)?.isHidden = true
        w.standardWindowButton(.zoomButton)?.isHidden = true
        w.delegate = self
        w.center()
        w.makeKeyAndOrderFront(nil)
        guideWindow = w
    }

    /// 설정 창 (SettingsWindow.swift). 패널의 "설정…"(⌘,)으로 연다. 크기는 고정이다.
    @objc func showSettings() {
        syncMenuModel()
        if settingsWindow == nil { wireMenuActions() }      // 패널을 한 번도 열지 않았을 때도 동작이 이어지도록
        NSApp.activate(ignoringOtherApps: true)
        if let w = settingsWindow {
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
            return
        }
        // Finder와 같은 짜임: AppKit 분할 창의 옆줄 칸 + 내용 칸 (각 칸 안은 SwiftUI)
        let close: () -> Void = { [weak self] in self?.settingsWindow?.close() }
        let side = NSHostingController(rootView: SettingsView(model: menuModel, close: close, part: .sidebar))
        let main = NSHostingController(rootView: SettingsView(model: menuModel, close: close, part: .detail))
        side.sizingOptions = []; main.sizingOptions = []
        let split = NSSplitViewController()
        let sideItem = NSSplitViewItem(sidebarWithViewController: side)
        sideItem.canCollapse = false
        sideItem.minimumThickness = SettingsStyle.sidebarWidth; sideItem.maximumThickness = SettingsStyle.sidebarWidth
        split.addSplitViewItem(sideItem)
        split.addSplitViewItem(NSSplitViewItem(viewController: main))
        let w = NSWindow(contentViewController: split)
        w.title = L("Layerhover 설정", "Layerhover Settings")
        w.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        // 빈 도구 막대를 달아 Finder와 같은 통합 제목 막대(큰 모서리 반경, 옆줄 안 신호등 자리)를 받는다
        w.toolbar = NSToolbar(identifier: "LayerhoverSettings")
        w.toolbarStyle = .unified
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.setContentSize(SettingsStyle.size)
        w.contentMinSize = SettingsStyle.size
        w.contentMaxSize = SettingsStyle.size
        w.standardWindowButton(.zoomButton)?.isEnabled = false
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        w.setFrameAutosaveName("LayerhoverSettings")
        w.makeKeyAndOrderFront(nil)
        settingsWindow = w
    }

    /// 설정 창으로 돌아올 때마다 값을 다시 읽는다 (시스템 설정에서 권한을 켜고 왔거나, 로그인 항목을 밖에서 바꿨을 수 있다)
    func windowDidBecomeKey(_ notification: Notification) {
        if let w = notification.object as? NSWindow, w === settingsWindow { syncMenuModel() }
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === guideWindow { guideWindow = nil }
        if (notification.object as? NSWindow) === whatsNewWindow { whatsNewWindow = nil }
        if (notification.object as? NSWindow) === settingsWindow { settingsWindow = nil }
    }

    @objc func quit() { NSApp.terminate(nil) }

    /// 아이콘 우클릭 메뉴: 패널을 열지 않고 바로 하는 일들과 종료
    private func showStatusMenu() {
        closePanel()
        guard let button = statusItem.button else { return }
        let menu = NSMenu()
        func item(_ title: String, _ action: Selector, _ key: String = "", on: Bool = false, enabled: Bool = true) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.target = self; i.state = on ? .on : .off; i.isEnabled = enabled
            menu.addItem(i)
        }
        menu.autoenablesItems = false
        let trusted = AXIsProcessTrusted()
        item(L("패널 펼치기", "Edge Peek"), #selector(toggleEnabled), on: engine.enabled, enabled: trusted)
        menu.addItem(.separator())
        item(L("Figma 페이지 찾기…", "Find a Figma Page…"), #selector(openPagePalette), enabled: trusted && menuModel.figmaRunning)
        item(L("작업 시간", "Work Time"), #selector(showSummary))
        menu.addItem(.separator())
        item(L("설정…", "Settings…"), #selector(showSettings), ",")
        menu.addItem(.separator())
        item(L("Layerhover 종료", "Quit Layerhover"), #selector(quit), "q")
        // 메뉴 막대 기본 메뉴로 띄운다: 잠깐 상태 항목에 메뉴를 달고 누른 뒤 떼면, 배터리, Wi-Fi 메뉴와 같은 자리, 모양으로 뜬다
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }
}



// MARK: - 시작

/// SwiftUI 화면을 창 없이 2배 해상도 PNG로 저장한다 (화면 확인용)
func renderPNG<V: View>(_ view: V, to path: String, dark: Bool) {
    let v = NSHostingView(rootView: view)
    v.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    v.frame = NSRect(origin: .zero, size: v.fittingSize)
    v.layoutSubtreeIfNeeded()
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width * 2), pixelsHigh: Int(v.bounds.height * 2),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = v.bounds.size
    v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

if let i = args.firstIndex(of: "--render-chip"), args.count > i + 1 {
    // 테스트용: 왼쪽 아래 버튼을 여러 폭으로 그려 PNG로 저장한다.
    _ = NSApplication.shared
    for (n, w) in [ChipModel.maxWidth, ChipModel.maxWidth, 161, ChipModel.squareWidth].enumerated() {
        let m = ChipModel()
        m.hovering = n == 1
        m.title = "Settings / Notifications"
        m.canBack = true
        m.width = w
        m.style = FigmaStyle(dark: !args.contains("--light"))
        let v = NSHostingView(rootView: ChipView(model: m, back: {}, open: {}, forward: {}))
        v.frame = NSRect(x: 0, y: 0, width: w, height: ChipModel.height).insetBy(dx: -FigmaStyle.shadowMargin, dy: -FigmaStyle.shadowMargin)
        v.appearance = NSAppearance(named: args.contains("--light") ? .aqua : .darkAqua)
        v.layoutSubtreeIfNeeded()
        // 화면과 같은 2배 해상도로 그린다.
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width * 2), pixelsHigh: Int(v.bounds.height * 2),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = v.bounds.size
        v.cacheDisplay(in: v.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[i + 1] + "-\(n).png"))
    }
    exit(0)
}
if let i = args.firstIndex(of: "--render-palette"), args.count > i + 1 {
    // 테스트용: 페이지 이동 창을 PNG로 저장한다.
    _ = NSApplication.shared
    let m = PaletteModel()
    m.style = FigmaStyle(dark: !args.contains("--light"))
    let b = PageBook()
    b.pages = ["👋 Welcome", "📱 App", " ㄴ Onboarding / Login", " ㄴ Home / Dashboard",
               " ㄴ Reports", "🧪 Experiments", " ㄴ Settings / Notifications"].enumerated().map { PageEntry(title: $1, index: $0) }
    b.current = b.pages[6]
    b.recent = [b.pages[6], b.pages[3]]
    m.book = b
    m.fileName = "Sample App"
    m.selection = 1
    let v = NSHostingView(rootView: PaletteView(model: m, choose: { _ in }))
    v.frame = NSRect(x: 0, y: 0, width: 460 + FigmaStyle.shadowMargin * 2, height: 420 + FigmaStyle.shadowMargin * 2)
    v.layoutSubtreeIfNeeded()
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width * 2), pixelsHigh: Int(v.bounds.height * 2),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = v.bounds.size
    v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[i + 1]))
    exit(0)
}
if args.contains("--ai-probe") {
    // 시험용: 앞에 있는 앱과, 떠 있는 브라우저마다 AI 사이트로 읽히는지 보여 준다.
    print("trusted", AXIsProcessTrusted(), "front", NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-", "->", AIFront.current() ?? "-")
    for app in NSWorkspace.shared.runningApplications where AIFront.browsers.contains(app.bundleIdentifier ?? "") {
        print(app.bundleIdentifier ?? "", "->", AIFront.browser(pid: app.processIdentifier) ?? "-")
    }
    exit(0)
}

if args.contains("--render-summary"), let i = args.firstIndex(of: "--render-summary"), args.count > i + 1 {
    // 테스트용: 이번 주 요약 창을 PNG로 저장한다.
    _ = NSApplication.shared
    let m = SummaryModel()
    m.reload()
    let v = NSHostingView(rootView: SummaryView(model: m, export: {}, erase: {})
        .background(Color(nsColor: .windowBackgroundColor)))
    v.frame = NSRect(origin: .zero, size: SummaryView.size)
    v.appearance = NSAppearance(named: args.contains("--dark") ? .darkAqua : .aqua)
    v.layoutSubtreeIfNeeded()
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[i + 1]))
    exit(0)
}
if let i = args.firstIndex(of: "--render-menu"), args.count > i + 1 {
    // 화면 확인용: 메뉴 패널을 PNG로 저장한다. --state running|paused|nofigma|untrusted|settings|blocked, --dark, --weather, --mark <id>
    //  --settings [reveal|pages|general|about] 이면 패널 대신 설정 창을 그린다 (state settings 는 깜빡임 가리기의 권한 경고를 보여 준다)
    _ = NSApplication.shared
    let state = args.firstIndex(of: "--state").flatMap { args.count > $0 + 1 ? args[$0 + 1] : nil } ?? "running"
    let m = MenuModel()
    m.version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    m.marks = MarkLibrary.shared.marks
    m.selectedMark = args.firstIndex(of: "--mark").flatMap { args.count > $0 + 1 ? args[$0 + 1] : nil } ?? MarkLibrary.defaultID
    m.enabled = state != "paused"; m.figmaRunning = state != "nofigma"; m.trusted = state != "untrusted"
    if args.contains("--log-off") { m.workLog = false }      // 작업 기록을 끈 모습
    if args.contains("--icon-off") { m.menuBarIconShown = false }   // 메뉴 막대 아이콘을 숨긴 모습
    if args.contains("--chrome-off") { m.chromeBar = false }       // 북마크바 펼치기를 끈 모습
    if let d = args.firstIndex(of: "--detail") {   // 펼친 화면: --detail (아이콘), --detail reveal (패널 펼치기), --detail chrome (북마크바)
        let name = args.count > d + 1 ? args[d + 1] : ""
        m.detail = name == "reveal" ? .reveal : name == "chrome" ? .chrome : .icon
    }
    if state == "blocked" { m.motionBlocked = L("macOS '동작 줄이기'가 켜져 있어 멈춰 있어요", "Paused because Reduce Motion is on") }
    m.cheer = Cheer.line(trusted: m.trusted, awake: m.enabled, figmaRunning: m.figmaRunning, logging: true, active: 2 * 3600 + 40 * 60, streak: 0, hour: 15)
    // 큰 칸: 오늘 --today 분 (기본 2시간 40분), 쉬지 않고 --streak 분 (기본 35)
    m.todayActive = (args.firstIndex(of: "--today").flatMap { args.count > $0 + 1 ? Double(args[$0 + 1]) : nil } ?? 160) * 60
    m.streak = (args.firstIndex(of: "--streak").flatMap { args.count > $0 + 1 ? Double(args[$0 + 1]) : nil } ?? 35) * 60
    if args.contains("--weather") { m.weatherMode = 2; m.weatherStatus = "4° 맑음, 오후 12:57에 받음"; m.weatherTemp = 4; MarkLibrary.shared.weatherMark = "wx-clear" }
    if args.contains("--weather-denied") { m.weatherMode = 1; m.weatherStatus = L("위치 권한이 꺼져 있어요", "Location access is off"); m.weatherDenied = true }
    if let s = args.firstIndex(of: "--settings") {
        let name = args.count > s + 1 ? args[s + 1] : ""
        m.settingsPane = SettingsPane(rawValue: name) ?? .reveal
        // 화면의 창과 같은 폭으로 그린다 (내용에 맞춘 폭으로 그리면 좁아져 단추 글자가 잘려 보였다)
        renderPNG(SettingsView(model: m, rendering: true).frame(width: SettingsStyle.size.width), to: args[i + 1], dark: args.contains("--dark"))
    } else {
        let hover = args.firstIndex(of: "--hover").flatMap { args.count > $0 + 1 ? args[$0 + 1] : nil }
        renderPNG(MenuPanelView(model: m, hover: hover).background(Color(nsColor: .windowBackgroundColor)), to: args[i + 1], dark: args.contains("--dark"))
    }
    exit(0)
}
if let i = args.firstIndex(of: "--render-welcome"), args.count > i + 1 {
    // 화면 확인용: 환영 창을 PNG로 저장한다. --trusted, --phase 0~1, --dark
    _ = NSApplication.shared
    let g = GuideModel()
    g.trusted = args.contains("--trusted")
    let phase = args.firstIndex(of: "--phase").flatMap { args.count > $0 + 1 ? Double(args[$0 + 1]) : nil } ?? 0.5
    renderPNG(WelcomeView(model: g, demoPhase: phase, openSettings: {}, close: {}).background(Color(nsColor: .windowBackgroundColor)),
              to: args[i + 1], dark: args.contains("--dark"))
    exit(0)
}
if let i = args.firstIndex(of: "--render-whatsnew"), args.count > i + 1 {
    // 화면 확인용: 새로워진 점 창을 PNG로 저장한다. --dark
    _ = NSApplication.shared
    let body = """
    - 컴포넌트를 클릭하면 접힌 패널이 바로 열리고, 선택을 풀면 다시 접혀요
    - 패널이 열리면 고른 레이어가 왼쪽 목록에 바로 보여요
    - 새 버전이 나오면 무엇이 바뀌었는지 이렇게 알려 드려요
    - Clicking a component opens the collapsed panels right away, and they close when you deselect
    - The selected layer shows in the layer list as soon as the panel opens
    - After an update, this window tells you what changed
    """
    renderPNG(WhatsNewView(version: "1.9.6", items: WhatsNew.items(fromBody: body, korean: isKorean), close: {})
                .background(Color(nsColor: .windowBackgroundColor)), to: args[i + 1], dark: args.contains("--dark"))
    exit(0)
}
// 업데이트 서명 검사 시험: 이 앱과 같은 인증서로 서명된 앱이면 0으로 끝난다
if let i = args.firstIndex(of: "--verify-update"), args.count > i + 1 {
    let ok = Updater.sameSigner(URL(fileURLWithPath: args[i + 1]))
    print(ok ? "same signer" : "different signer"); exit(ok ? 0 : 1)
}
if args.contains("--self-test") {
    exit(runSelfTests() ? 0 : 1)
}
if args.contains("--chrome-demo") {
    // 확인용: 실제 Chrome 창에서 가짜 마우스 경로로 북마크바를 펼치고 접어 본다. 끝나면 시작 전 상태로 되돌린다 (ChromeBar.runDemo)
    // --chrome-demo aside 처럼 브라우저 이름을 붙이면 그 브라우저로 한다.
    NSApplication.shared.setActivationPolicy(.prohibited)
    let i = args.firstIndex(of: "--chrome-demo")!
    let name = args.count > i + 1 ? args[i + 1].lowercased() : "chrome"
    ChromeBar.runDemo(bundleID: ChromeBar.browsers.first { $0.name.lowercased() == name }?.id ?? ChromeBar.chromeID)
    NSApplication.shared.run()
}
if args.contains("--probe") {
    Engine().probe()
    exit(0)
}
let application = NSApplication.shared
application.setActivationPolicy(.accessory)

if let i = args.firstIndex(of: "--simulate"), args.count > i + 1 {
    // 테스트용: "x,y,ms;x,y,ms" 순서대로 가짜 마우스 위치를 넣어 실제 Figma에 동작시켜 본다.
    // 넷째 값이 1이면 그 자리에서 클릭을 뗀 것으로 친다 (실제로 누르지는 않는다. 선택은 지금 Figma의 선택을 그대로 쓴다).
    let parsed: [(CGPoint, Double, Bool)] = args[i + 1].split(separator: ";").compactMap { part in
        let n = part.split(separator: ",").compactMap { Double($0) }
        return n.count >= 3 ? (CGPoint(x: n[0], y: n[1]), n[2] / 1000, n.count > 3 && n[3] == 1) : nil
    }
    let steps = parsed.map { ($0.0, $0.1) }
    let engine = Engine()
    engine.requireFrontmost = false
    var fakeClickAt = -Double.infinity
    let realAge = engine.inputAge
    engine.inputAge = { type in
        let real = realAge(type)
        return type == .leftMouseUp ? min(real, ProcessInfo.processInfo.systemUptime - fakeClickAt) : real
    }
    engine.rightEdge = !args.contains("--no-right")
    let start = ProcessInfo.processInfo.systemUptime
    var lastIndex = -1
    engine.mouse = {
        var t = ProcessInfo.processInfo.systemUptime - start
        for (index, step) in steps.enumerated() {
            if t < step.1 {
                if index != lastIndex {
                    lastIndex = index; log("mouse -> \(step.0)\(parsed[index].2 ? " click" : "")")
                    if parsed[index].2 { fakeClickAt = ProcessInfo.processInfo.systemUptime }
                }
                return step.0
            }
            t -= step.1
        }
        log("simulation finished")
        exit(0)
    }
    let t = Timer(timeInterval: 0.04, repeats: true) { _ in engine.tick() }
    RunLoop.main.add(t, forMode: .common)
    application.run()
} else {
    let delegate = AppDelegate()
    application.delegate = delegate
    // kill 같은 종료 신호도 보통 종료처럼 끝낸다 (작업 기록을 저장하고, Chrome 북마크바를 켜기 전 상태로 되돌린다)
    signal(SIGTERM, SIG_IGN)
    let terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    terminate.setEventHandler { NSApp.terminate(nil) }
    terminate.resume()
    application.run()
}

