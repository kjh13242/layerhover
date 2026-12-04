// 지금 앞에 있는 것이 AI와 대화하는 앱인지 알아낸다. 작업 기록이 Figma 시간과 나란히 AI 시간을 센다.
// 재는 것은 시간뿐이다 (Figma와 같은 규칙: 앞에 있고 손을 대고 있던 시간). 대화 내용은 읽지 않는다.
//  1. AI 앱: 번들 ID로 안다 (Claude, ChatGPT, Cursor 등).
//  2. 브라우저: 앞 창의 제목이나 웹 페이지 주소로 안다 (claude.ai, chatgpt.com 등). 손쉬운 사용 권한으로 읽는다.

import AppKit
import ApplicationServices

enum AIFront {
    static let apps: [String: String] = [
        "com.anthropic.claudefordesktop": "Claude",
        "com.openai.chat": "ChatGPT",
        "com.openai.codex": "Codex",
        "com.todesktop.230313mzl4w4u92": "Cursor",
        "ai.perplexity.mac": "Perplexity",
        "com.exafunction.windsurf": "Windsurf",
    ]
    static let browsers: Set<String> = [
        "com.apple.Safari", "com.google.Chrome", "com.google.Chrome.canary", "company.thebrowser.Browser",
        "company.thebrowser.dia", "com.microsoft.edgemac", "com.brave.Browser", "org.mozilla.firefox",
        "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
    ]
    static let sites: [(host: String, name: String)] = [
        ("claude.ai", "Claude"), ("chatgpt.com", "ChatGPT"), ("chat.openai.com", "ChatGPT"),
        ("gemini.google.com", "Gemini"), ("aistudio.google.com", "Gemini"), ("perplexity.ai", "Perplexity"),
        ("copilot.microsoft.com", "Copilot"), ("grok.com", "Grok"), ("chat.deepseek.com", "DeepSeek"),
    ]

    /// 주소의 호스트가 AI 대화 사이트면 그 이름
    static func site(host: String?) -> String? {
        guard let h = host?.lowercased() else { return nil }
        return sites.first { h == $0.host || h.hasSuffix("." + $0.host) }?.name
    }

    /// 창 제목만으로 알 수 있는 경우 ("대화 이름 - Claude", "Gemini" 처럼 사이트 이름이 붙는 것)
    static func name(forTitle title: String) -> String? {
        let t = title.trimmingCharacters(in: .whitespaces)
        for n in ["Claude", "Gemini", "Perplexity", "ChatGPT"] where t == n || t.hasSuffix(" - " + n) || t.hasSuffix(" | " + n) {
            return n
        }
        return nil
    }

    private static var cache: (pid: pid_t, title: String, at: TimeInterval, name: String?)?

    /// 지금 앞에 있는 AI 앱이나 사이트의 이름. 아니면 nil. 1초에 한 번쯤 불린다.
    static func current() -> String? {
        guard let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier else { return nil }
        if let n = apps[id] { return n }
        guard browsers.contains(id), AXIsProcessTrusted() else { return nil }
        return browser(pid: app.processIdentifier)
    }

    /// 브라우저 앞 창이 AI 사이트인지. 창 제목이 그대로면 5초 동안 다시 찾지 않는다.
    static func browser(pid: pid_t) -> String? {
        let axApp = AXUIElementCreateApplication(pid)
        guard let win: AXUIElement = attr(axApp, kAXFocusedWindowAttribute) else { return nil }
        let title: String = attr(win, kAXTitleAttribute) ?? ""
        let now = ProcessInfo.processInfo.systemUptime
        if let c = cache, c.pid == pid, c.title == title, now - c.at < 5 { return c.name }
        let name = AIFront.name(forTitle: title) ?? site(host: webURL(in: win)?.host)
        cache = (pid, title, now, name)
        return name
    }

    /// 창 안의 웹 영역(AXWebArea)이 가진 주소. 화면 구조를 조금만(400개까지) 훑는다.
    static func webURL(in window: AXUIElement) -> URL? {
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var budget = 400
        while !queue.isEmpty && budget > 0 {
            let (e, depth) = queue.removeFirst()
            budget -= 1
            if (attr(e, kAXRoleAttribute) as String?) == "AXWebArea" {
                if let u: URL = attr(e, "AXURL") { return u }
                continue
            }
            guard depth < 14, let kids: [AXUIElement] = attr(e, kAXChildrenAttribute) else { continue }
            queue += kids.map { ($0, depth + 1) }
        }
        return nil
    }

    private static func attr<T>(_ e: AXUIElement, _ name: String) -> T? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success, let v else { return nil }
        if T.self == URL.self, CFGetTypeID(v) == CFURLGetTypeID() { return (v as! CFURL) as URL as? T }
        if T.self == AXUIElement.self, CFGetTypeID(v) == AXUIElementGetTypeID() { return (v as! AXUIElement) as? T }
        return v as? T
    }
}
