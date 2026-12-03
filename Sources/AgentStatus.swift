// Claude가 Figma 파일을 고치고 있는지 알아낸다. 두 군데를 본다.
//  1. Figma 화면의 "Agents, N agent" 표시 (AI 에이전트가 파일에 연결돼 있을 때 Figma가 띄운다)
//  2. Claude Code 훅이 남기는 상태 파일 (어떤 도구를 쓰는 중인지까지 알 수 있다)
//     ~/Library/Application Support/Layerhover/claude-status.json  {"state":"working","tool":"…","at":초}
//     훅 스크립트는 앱 안의 Contents/Resources/claude-hook.sh

import AppKit
import ApplicationServices

struct AgentState: Equatable {
    var figmaAgents = 0          // Figma가 보여 주는 연결된 에이전트 수
    var hookWorking = false      // Claude Code가 Figma 도구를 쓰는 중
    var tool: String?            // 마지막으로 쓴 도구 이름
    var active: Bool { figmaAgents > 0 || hookWorking }

    var detail: String {
        if hookWorking, let tool { return L("Claude가 작업 중: \(AgentState.friendly(tool))", "Claude is working: \(AgentState.friendly(tool))") }
        if hookWorking { return L("Claude가 작업 중", "Claude is working") }
        return L("이 파일에 AI 에이전트 \(figmaAgents)개 연결됨", "\(figmaAgents) AI agent(s) connected to this file")
    }

    /// mcp__서버__use_figma → use_figma
    static func friendly(_ tool: String) -> String {
        tool.components(separatedBy: "__").last ?? tool
    }
}

enum AgentStatus {
    static let statusFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Layerhover/claude-status.json")
    static let stale: TimeInterval = 90   // 이보다 오래 소식이 없으면 끝난 것으로 본다 (훅이 Stop을 못 남긴 경우)

    private static var cache: (mtime: Date, working: Bool, tool: String?, at: Double)?
    private static let statusPath = statusFile.path

    /// 훅 상태 파일을 읽는다. 바뀌지 않았으면 다시 파싱하지 않는다.
    static func hook() -> (working: Bool, tool: String?) {
        guard let mtime = fileModified(statusPath) else { return (false, nil) }
        if cache?.mtime != mtime {
            guard let data = try? Data(contentsOf: statusFile),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return (false, nil) }
            cache = (mtime, (json["state"] as? String) == "working", json["tool"] as? String,
                     (json["at"] as? Double) ?? mtime.timeIntervalSince1970)
        }
        guard let c = cache else { return (false, nil) }
        let fresh = Date().timeIntervalSince1970 - c.at < stale
        return (c.working && fresh, c.tool)
    }

    /// 에이전트 단추의 이름("Agents, 1 agent", "에이전트 2개" 같은)에서 숫자를 읽는다. 에이전트 단추가 아니면 nil.
    static func agentCount(_ d: String) -> Int? {
        guard d.lowercased().hasPrefix("agents") || d.hasPrefix("에이전트") else { return nil }
        return d.split(whereSeparator: { !$0.isNumber }).first.flatMap { Int($0) } ?? 1
    }

    /// 편집 화면에서 "Agents, 1 agent" 같은 버튼을 찾아 숫자와 단추를 돌려준다. 없으면 0, nil.
    /// 캔버스, 레이어처럼 큰 부분은 건너뛴다.
    static func findAgents(in webArea: AXUIElement) -> (count: Int, button: AXUIElement?) {
        var budget = 900
        func walk(_ e: AXUIElement, _ depth: Int) -> (Int, AXUIElement)? {
            guard depth <= 24, budget > 0 else { return nil }
            budget -= 1
            let s = e.snap   // 역할, 클래스, id, 자식을 요청 하나로
            if s.id == "fullscreen-root" || s.id == "hidden-input-activedescendant" || s.id == "left-panel-container" { return nil }
            if s.role == "AXPopUpButton" {
                guard let n = agentCount(e.desc) else { return nil }
                return (n, e)
            }
            if hasClass(s.classes, "web_stacking--layer") || hasClass(s.classes, "positioned_design_toolbelt") { return nil }
            for c in s.children { if let hit = walk(c, depth + 1) { return hit } }
            return nil
        }
        guard let (n, b) = walk(webArea, 0) else { return (0, nil) }
        return (n, b)
    }
    static func figmaAgents(in webArea: AXUIElement) -> Int { findAgents(in: webArea).count }

    /// 찾아 둔 에이전트 단추에서 숫자만 다시 읽는다. 단추가 사라졌거나 이름이 바뀌었으면 nil (다시 찾는다).
    static func agents(from button: AXUIElement) -> Int? { agentCount(button.desc) }
}
