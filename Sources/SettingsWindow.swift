// 설정 창: 메뉴 막대 패널의 "설정…"(⌘,)으로 연다.
// 시스템 설정처럼 왼쪽에 칸 목록, 오른쪽에 그 칸의 설정 묶음. 모든 줄은 무엇이 달라지는지 한 줄로 알려 준다.
// 값과 동작은 메뉴 패널과 같은 MenuModel 을 쓴다 (main.swift 의 syncMenuModel, wireMenuActions).

import AppKit
import SwiftUI

extension SettingsPane {
    var title: String {
        switch self {
        case .reveal: return L("패널 펼치기", "Edge Peek")
        case .pages: return L("페이지", "Pages")
        case .chrome: return L("북마크바", "Bookmarks Bar")
        case .scroll: return L("부드러운 스크롤", "Smooth Scroll")
        case .awake: return L("잠자기 막기", "Keep Awake")
        case .menuBar: return L("메뉴 막대", "Menu Bar")
        case .general: return L("일반", "General")
        case .about: return L("정보", "About")
        }
    }
    var subtitle: String {
        switch self {
        case .reveal: return L("Figma 화면 끝에 마우스를 대면 접어 둔 패널이 펼쳐져요.", "Push the pointer against Figma's edge to expand collapsed panels.")
        case .pages: return L("패널을 열지 않고도 페이지를 찾고 오가요.", "Find and switch pages without opening the panel.")
        case .chrome: return L("Chrome 기반 브라우저에서 주소창 줄에 마우스를 멈추면 북마크바가 펼쳐져요.", "Rest the pointer on the address bar in Chrome or a Chrome-based browser to show the bookmarks bar.")
        case .scroll: return L("마우스 휠 한 칸이 끊기지 않고 부드럽게 미끄러져요. 트랙패드는 그대로예요.", "Each mouse wheel step glides smoothly. The trackpad is unchanged.")
        case .awake: return L("정한 시간 동안 Mac과 화면이 잠들지 않아요.", "Keeps the Mac and display awake for the time you choose.")
        case .menuBar: return L("메뉴 막대에 보일 아이콘이나 날씨를 정해요.", "The icon or weather shown in the menu bar.")
        case .general: return L("시작, 작업 시간, 언어를 정해요.", "Startup, work time and language.")
        case .about: return L("버전과 업데이트, 권한, 사용법과 진단 파일.", "Version, updates, permissions, help and diagnostics.")
        }
    }
    var symbol: String {
        switch self {
        case .reveal: return "sidebar.left"
        case .pages: return "doc.text.magnifyingglass"
        case .chrome: return "bookmark"
        case .scroll: return "computermouse"
        case .awake: return "cup.and.saucer"
        case .menuBar: return "menubar.rectangle"
        case .general: return "gearshape"
        case .about: return "info.circle"
        }
    }
    var tint: Color {
        switch self {
        case .reveal: return LH.accent
        case .pages: return Color(red: 1.0, green: 0.58, blue: 0.0)
        case .chrome: return Color(red: 0.96, green: 0.26, blue: 0.3)
        case .scroll: return Color(red: 0.2, green: 0.6, blue: 0.95)
        case .awake: return Color(red: 0.98, green: 0.62, blue: 0.2)
        case .menuBar: return Color(red: 0.2, green: 0.72, blue: 0.5)
        case .general: return Color(white: 0.55)
        case .about: return Color(red: 0.45, green: 0.42, blue: 0.95)
        }
    }
}

enum SettingsStyle {
    static let size = CGSize(width: 700, height: 500)
    static let sidebarWidth: CGFloat = 200
    static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { a in a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    }
    /// 설정 묶음의 바탕: 밝은 테마에선 창보다 밝게, 어두운 테마에선 살짝 떠 보이게
    static let card = dynamic(light: NSColor(white: 1, alpha: 0.7), dark: NSColor(white: 1, alpha: 0.05))
    static let cardBorder = dynamic(light: NSColor(white: 0, alpha: 0.07), dark: NSColor(white: 1, alpha: 0.07))
    static let detail = dynamic(light: NSColor(white: 0.955, alpha: 1), dark: NSColor(white: 0.155, alpha: 1))
    static let separator = dynamic(light: NSColor(white: 0, alpha: 0.1), dark: NSColor(white: 0, alpha: 0.6))
    static let sidebar = dynamic(light: NSColor(white: 0.905, alpha: 1), dark: NSColor(white: 0.2, alpha: 1))
}

// MARK: - 부품

/// 칸 아이콘: 패널 안 아이콘과 같은 느낌 — 유리 칸 위의 한 가지 색 선 기호 (색 있는 네모를 쓰지 않는다)
struct PaneIcon: View {
    let pane: SettingsPane
    var size: CGFloat = 20
    var highlighted = false
    var body: some View {
        GlassFill(radius: size * 0.3)
            .frame(width: size, height: size)
            .overlay(LHIcon(symbol: pane.symbol, size: size >= 32 ? LHIcon.s24 : LHIcon.s16, weight: .medium)
                .foregroundStyle(highlighted ? LH.accent : Color.primary))
            .accessibilityHidden(true)
    }
}

/// 설정 묶음: 작은 제목, 둥근 바탕 안의 줄들, (있으면) 아래 설명
struct SettingsCard<Content: View>: View {
    var title: String? = nil
    var footnote: String? = nil
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 16)
                .background(GlassFill(radius: 12))
            if let footnote, footnote.isEmpty {     // 덧붙임 설명은 보이지 않는다 (위 규칙과 같음)
                Text(footnote).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4).padding(.top, 4)
            }
        }
    }
}

struct CardDivider: View {
    var body: some View { Rectangle().fill(SettingsStyle.cardBorder).frame(height: 1) }
}

/// 설정 한 줄: 왼쪽에 이름(과 지금 상태), 오른쪽에 조절하는 것
struct SettingRow<Trailing: View>: View {
    let title: String
    var note: String? = nil         // 코드에 남겨 두는 설명. 화면에는 보이지 않는다
    var status: String? = nil       // 지금 상태 한 줄 (설명이 아니라 결과: "최신 버전이에요")
    var warning: String? = nil
    var warningLink: (title: String, action: () -> Void)? = nil   // 경고 바로 옆에서 고치러 가는 곳
    @ViewBuilder let trailing: Trailing
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    // 설명은 쓰지 않는다 — 이름과 조절하는 것, 그리고 상태만 보인다 (마우스를 올려도 설명을 띄우지 않는다)
                    Text(title).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    if let status, !status.isEmpty {
                        Text(status).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
            .frame(minHeight: 32)
            // 경고는 줄 전체 폭으로 아래에 둔다: 오른쪽 조절이 넓은 줄(날씨)에서도 한 줄로 읽히게
            if let warning {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Label(warning, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    if let link = warningLink {
                        Button(link.title, action: link.action).buttonStyle(.plain).foregroundStyle(LH.accent)
                    }
                }
                .font(.system(size: 11))
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
    }
}

/// 켬, 끔 두 칸 — 스위치 대신 속도 고르기와 같은 선택 막대를 쓴다 (한 가지 조작 방식)
struct SettingSwitch: View {
    let isOn: Bool
    let label: String
    let action: () -> Void
    var body: some View {
        LHSegmented(options: [L("켬", "On"), L("끔", "Off")], selection: isOn ? 0 : 1, label: label, height: 24, fontSize: 12) { i in
            if (i == 0) != isOn { action() }
        }
        .frame(width: 96)
    }
}

/// 속도 미리보기: 작은 화면에서 커서가 끝에 닿고 → 고른 만큼 기다렸다 → 패널이 나오고 → 벗어나면 고른 만큼 뒤에 접힌다.
/// 실제 지연(0~0.4초)은 너무 짧아 보이지 않으니 차이가 보이도록 늘려 보여 준다.
/// 움직이는 조각(끝선, 패널, 커서)은 Core Animation 이 화면 주기로 움직인다(SpeedPreviewMotion, LoopMotion.swift).
/// 예전에는 매 장면을 다시 그리느라 초당 30장으로 낮춰 두었다.
struct SpeedPreview: View {
    let reveal: Int?
    let collapse: Int?
    var still = false                        // 그림으로 저장할 때: 패널이 막 다 나온 장면으로 멈춘다
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 한 바퀴의 짜임(초): 다가가기 → 기다림(꺼낼 때) → 나옴 → 머묾 → 벗어남 → 기다림(넣을 때) → 접힘 → 쉼
    struct Timing: Equatable {
        let reveal: Double, collapse: Double
        static let move = 0.5, slide = 0.2, hold = 0.9, back = 0.4, rest = 0.6
        init(reveal: Int?, collapse: Int?) {
            self.reveal = [0, 0.3, 0.9][reveal ?? 1]
            self.collapse = [0, 0.4, 1.1][collapse ?? 1]
        }
        var total: Double { Self.move + reveal + Self.slide + Self.hold + Self.back + collapse + Self.slide + Self.rest }
        /// 패널이 막 다 나온 때 (동작 줄이기, 그림 저장에서 보여 주는 장면)
        var opened: Double { Self.move + reveal + Self.slide }
    }

    /// t초일 때 커서의 가로 자리(폭에 대한 비율)와 패널이 나온 정도(0~1). 정지 화면과 Core Animation 이 같은 값을 쓴다.
    static func pose(_ t: Double, _ m: Timing) -> (px: Double, open: Double) {
        func ease(_ x: Double) -> Double { let c = min(max(x, 0), 1); return c * c * (3 - 2 * c) }
        let move = Timing.move, slide = Timing.slide, hold = Timing.hold, back = Timing.back
        var px = 0.62, open = 0.0
        let t1 = move, t2 = t1 + m.reveal, t3 = t2 + slide, t4 = t3 + hold, t5 = t4 + back, t6 = t5 + m.collapse, t7 = t6 + slide
        if t < t1 { px = 0.62 - 0.62 * ease(t / move) } else if t < t4 { px = 0; if t >= t3 - 0.6 * hold { px = min(0.14, (t - t3) / hold * 0.3) } }
        else if t < t5 { px = 0.14 + 0.48 * ease((t - t4) / back) } else { px = 0.62 }
        if t >= t2 && t < t3 { open = ease((t - t2) / slide) } else if t >= t3 && t < t6 { open = 1 } else if t >= t6 && t < t7 { open = 1 - ease((t - t6) / slide) }
        return (px, open)
    }

    // 조각들의 자리 (위-왼쪽 원점)
    static func glowRect(_ s: CGSize) -> CGRect { CGRect(x: 0, y: 6, width: 2, height: s.height - 12) }
    static func panelRect(_ s: CGSize, open: Double) -> CGRect {
        let w = s.width * 0.28
        return CGRect(x: -w + w * open + 4, y: 4, width: w, height: s.height - 8)
    }
    static func rowRect(_ i: Int, in panel: CGRect) -> CGRect {
        CGRect(x: panel.minX + 6, y: panel.minY + 8 + CGFloat(i) * 9, width: panel.width * (i == 1 ? 0.5 : 0.7), height: 3)
    }
    static func cursorOrigin(_ s: CGSize, px: Double) -> CGPoint { CGPoint(x: max(3, px * s.width + 3), y: s.height * 0.5) }
    static func arrow(at o: CGPoint) -> Path {
        var p = Path()
        p.move(to: o); p.addLine(to: CGPoint(x: o.x, y: o.y + 11)); p.addLine(to: CGPoint(x: o.x + 3, y: o.y + 8))
        p.addLine(to: CGPoint(x: o.x + 8, y: o.y + 8)); p.closeSubpath()
        return p
    }

    var body: some View {
        let m = Timing(reveal: reveal, collapse: collapse)
        let stillAt = DemoClock.still ?? (still || reduceMotion ? m.opened : nil)
        Canvas { g, size in
            // 캔버스의 프레임
            g.fill(Path(roundedRect: CGRect(x: size.width * 0.36, y: size.height * 0.24, width: size.width * 0.34, height: size.height * 0.52), cornerRadius: 3),
                   with: .color(.primary.opacity(0.1)))
            guard let t = stillAt else { return }          // 움직일 때는 위에 얹은 SpeedPreviewMotion 이 그린다
            let (px, open) = Self.pose(t, m)
            // 끝에 닿은 순간 왼쪽 끝이 빛난다
            if px < 0.01 && open < 1 { g.fill(Path(Self.glowRect(size)), with: .color(LH.accent.opacity(0.7))) }
            // 레이어 패널
            let panel = Self.panelRect(size, open: open)
            if open > 0 {
                g.fill(Path(roundedRect: panel, cornerRadius: 5), with: .color(.primary.opacity(0.16)))
                for i in 0..<4 {
                    g.fill(Path(roundedRect: Self.rowRect(i, in: panel), cornerRadius: 1.5), with: .color(.primary.opacity(0.28)))
                }
            }
            // 커서
            let arrow = Self.arrow(at: Self.cursorOrigin(size, px: px))
            g.fill(arrow, with: .color(.primary))
            g.stroke(arrow, with: .color(Color(nsColor: .windowBackgroundColor)), lineWidth: 0.8)
        }
        .overlay { if stillAt == nil { SpeedPreviewMotion(timing: m) } }
        .frame(height: 72)
        .background(GlassFill(radius: 8, lift: 0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityLabel(L("펼치기 전과 접기 전 기다리는 시간 미리보기", "Preview of the expand and collapse delay"))
    }
}

/// 페이지 버튼 위치: 작은 Figma 화면 위의 세 자리 중 하나를 직접 누른다.
/// 고른 자리에는 페이지 버튼이 놓이고, 나머지는 점선 빈자리로 보인다. (Figma의 위쪽 파일 이름, 공유 칸, 아래 도구 막대는 회색으로)
struct ChipPlacePicker: View {
    let selection: Int
    let enabled: Bool
    let action: (Int) -> Void
    @State private var hover: Int?
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack(alignment: .topLeading) {
                // Figma가 원래 띄우는 것: 왼쪽 위 파일 이름, 오른쪽 위 공유, 아래 가운데 도구 막대
                RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.1)).frame(width: 56, height: 20).offset(x: 8, y: 8)
                RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.1)).frame(width: 56, height: 20).offset(x: w - 64, y: 8)
                RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.1)).frame(width: 104, height: 20).offset(x: w / 2 - 52, y: h - 28)
                slot(0, x: 8, y: h - 28)
                // 왼쪽 위는 파일 이름 바로 오른쪽, 가운데 위는 창 가운데 — 칸 폭 76이라 둘이 겹치지 않는다 (가운데가 왼쪽 위 끝보다 오른쪽)
                slot(1, x: 8 + 56 + 8, y: 8)
                slot(2, x: max(w / 2 - 38, 8 + 56 + 8 + 76 + 8), y: 8)
            }
        }
        .frame(height: 112)
        .background(GlassFill(radius: 8, lift: 0.6))
        .padding(.vertical, 12)
        .opacity(enabled ? 1 : 0.45)
        .allowsHitTesting(enabled)
    }
    private func slot(_ i: Int, x: CGFloat, y: CGFloat) -> some View {
        let on = selection == i
        return Button { action(i) } label: {
            HStack(spacing: 4) {
                LHIcon(symbol: "doc", size: 12)
                Text(L("페이지", "Page")).font(.system(size: 10, weight: .medium))
                Spacer(minLength: 0)
                Text("‹ ›").font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(on ? Color.primary : Color.secondary.opacity(hover == i ? 0.9 : 0.5))
            .padding(.horizontal, 6)
            .frame(width: 76, height: 20)
            .background { if on { GlassFill(radius: 5, tint: LH.accent) } else if hover == i { GlassFill(radius: 5) } }
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(on ? LH.accent.opacity(0.6) : Color.primary.opacity(0.25),
                                                                    style: StrokeStyle(lineWidth: 1, dash: on ? [] : [3, 2])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 ? i : (hover == i ? nil : hover) }
        .offset(x: x, y: y)
        .accessibilityLabel([L("왼쪽 아래", "Bottom left"), L("왼쪽 위", "Top left"), L("가운데 위", "Top center")][i])
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// 펼치는 곳: 작은 화면의 끝을 직접 눌러 고른다. 켜진 끝은 빛나고, 그 끝에서 나오는 패널이 옅게 보인다.
struct EdgePicker: View {
    let right: Bool
    let toggleRight: () -> Void
    @State private var hoverRight = false
    var body: some View {
        HStack(spacing: 0) {
            edge(on: true, side: .leading, title: L("왼쪽 끝", "Left edge"), enabled: false)
            Spacer(minLength: 0)
            RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.1)).frame(width: 64, height: 40)
            Spacer(minLength: 0)
            Button(action: toggleRight) { edge(on: right, side: .trailing, title: L("오른쪽 끝", "Right edge"), enabled: true) }
                .buttonStyle(.plain)
                .onHover { hoverRight = $0 }
                .accessibilityLabel(L("오른쪽 끝에서도 펼치기", "Right edge too"))
                .accessibilityAddTraits(right ? [.isButton, .isSelected] : .isButton)
        }
        .padding(4)
        .frame(height: 96)
        .background(GlassFill(radius: 8, lift: 0.6))
        .padding(.vertical, 12)
    }
    private func edge(on: Bool, side: HorizontalEdge, title: String, enabled: Bool) -> some View {
        let lit = on || (enabled && hoverRight)
        return HStack(spacing: 0) {
            if side == .trailing { Spacer(minLength: 0) }
            if side == .leading { bar(lit: lit, on: on) }
            VStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1.5).fill(Color.primary.opacity(on ? 0.3 : 0.12)).frame(width: i == 1 ? 24 : 36, height: 3)
                }
                Text(title).font(.system(size: 10.5, weight: .medium)).foregroundStyle(on ? .primary : .tertiary).padding(.top, 4)
            }
            .frame(width: 64, height: 88)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(on ? 0.12 : 0.03)))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(on ? 0 : 0.15), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
            if side == .trailing { bar(lit: lit, on: on) }
        }
        .frame(width: 72)
        .contentShape(Rectangle())
    }
    private func bar(lit: Bool, on: Bool) -> some View {
        RoundedRectangle(cornerRadius: 1).fill(lit ? LH.accent.opacity(on ? 0.7 : 0.35) : Color.primary.opacity(0.12)).frame(width: 2, height: 72)
    }
}

struct SettingSegments: View {
    let options: [String]
    let selection: Int?
    let label: String
    let action: (Int) -> Void
    var body: some View {
        LHSegmented(options: options, selection: selection, label: label, height: 24, fontSize: 12, action: action)
        .frame(width: 216)
    }
}

/// 메뉴 막대 아이콘 고르기: 메뉴 패널의 아이콘 세부 화면과 같은 동그라미 단추. 고른 것만 채운 동그라미,
/// 마우스를 올리면 옅은 동그라미. 날씨를 켜 두면 메뉴 막대에는 날씨가 보이므로 흐리게 두고, 고르면 날씨를 끈다 (selectMark).
/// 움직임은 마우스를 올린 것만 돌린다 (창을 열어 둔 동안 48개가 함께 돌지 않게).
struct MarkPicker: View {
    let marks: [MarkInfo]
    let selected: String?           // 날씨를 켜 두었으면 nil
    let select: (String) -> Void
    @State private var hovered: String?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 34, maximum: 34), spacing: 0)], alignment: .leading, spacing: 4) {
            ForEach(marks) { disc($0) }
        }
        .padding(.vertical, 12)
    }

    private func disc(_ m: MarkInfo) -> some View {
        let on = m.id == selected, hover = hovered == m.id
        return Button { select(m.id) } label: {
            ZStack {
                if on { Circle().fill(scheme == .dark ? Color.white : LH.accent) }
                else if hover { Circle().fill(LH.fill(scheme == .dark ? 0.14 : 0.08)) }
                MarkImage(id: m.id, playing: hover, size: 20,
                          color: on ? (scheme == .dark ? NSColor(red: 0.05, green: 0.6, blue: 1.0, alpha: 1) : .white) : .labelColor)
                    .opacity(selected == nil && !hover ? 0.55 : 1)
            }
            .frame(width: 34, height: 34)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { inside in if inside { hovered = m.id } else if hovered == m.id { hovered = nil } }
        .accessibilityLabel(m.name)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - 창 내용

struct SettingsView: View {
    @ObservedObject var model: MenuModel
    var close: () -> Void = {}
    /// PNG로 그릴 때(--render-menu --settings): 창 테두리 대신 신호등 단추와 단색 옆줄을 직접 그린다
    var rendering = false
    /// 화면의 창은 옆줄과 오른쪽을 따로 그린다 (AppKit 분할 창의 두 칸)
    enum Part { case sidebar, detail }
    var part: Part = .detail
    /// 창이 뒤로 가면 시스템 설정처럼 고른 칸이 회색으로 바뀐다
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        Group {
            if rendering {
                HStack(spacing: 0) {
                    sidebar
                    Rectangle().fill(SettingsStyle.separator).frame(width: 1)
                    detail
                }
                .ignoresSafeArea()
            } else if part == .sidebar {
                // 화면에서는 Finder와 같은 AppKit 옆줄(NSSplitViewItem sidebar) 안에 둔다: 옆줄 바탕과 신호등 단추는 macOS가 그린다.
                // 칸은 Finder 옆줄과 같은 치수로 직접 그린다: 신호등 바로 아래(51pt)에서 시작, 높이 32, 고른 칸은 회색 알약, 기호는 강조색.
                VStack(spacing: 0) {
                    ForEach(SettingsPane.allCases) { pane in finderRow(pane) }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10).padding(.top, 51)
                .ignoresSafeArea()
            } else {
                detail
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(hiddenShortcuts)
    }

    /// 메뉴가 없는 메뉴 막대 앱이라 ⌘W 를 직접 받는다
    private var hiddenShortcuts: some View {
        Button("", action: close).keyboardShortcut("w").opacity(0).allowsHitTesting(false).accessibilityHidden(true)
    }

    // MARK: 옆줄

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            if rendering {
                HStack(spacing: 8) {
                    ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.79, blue: 0.25)], id: \.self) {
                        Circle().fill($0).frame(width: 12, height: 12)
                    }
                }
                .padding(.leading, 8).frame(height: 52)
            } else {
                Color.clear.frame(height: 44)        // 창의 신호등 단추 자리
            }
            ForEach(SettingsPane.allCases) { pane in sidebarRow(pane) }
            Spacer()
        }
        .padding(.horizontal, rendering ? 12 : 8)
        .frame(maxHeight: .infinity)
        // 옆줄은 창 안에 떠 있는 유리 판 (macOS 26의 옆줄처럼): 창 가장자리에서 8pt 띄우고, 신호등 단추도 그 안에 든다.
        // 유리는 이 판 하나뿐이고, 오른쪽 내용과 그 안의 묶음은 유리가 아니다.
        .modifier(FloatingSidebar(rendering: rendering))
        .frame(width: SettingsStyle.sidebarWidth)
    }

    private func sidebarRow(_ pane: SettingsPane) -> some View {
        let selected = model.settingsPane == pane
        let active = rendering || activeState == .key || activeState == .active
        return Button { model.settingsPane = pane } label: {
            HStack(spacing: 8) {
                PaneIcon(pane: pane, highlighted: selected && active)
                Text(pane.title).font(.system(size: 13, weight: selected ? .semibold : .regular)).lineLimit(1)
                    .foregroundStyle(Color.primary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: 32)
            .background { if selected { GlassFill(radius: 8, tint: active ? LH.accent : nil) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(pane.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    /// Finder 옆줄의 한 칸
    private func finderRow(_ pane: SettingsPane) -> some View {
        let selected = model.settingsPane == pane
        return Button { model.settingsPane = pane } label: {
            HStack(spacing: 7) {
                Image(systemName: pane.symbol).font(.system(size: 15, weight: .regular))
                    .foregroundStyle(Color.accentColor).frame(width: 24)
                Text(pane.title).font(.system(size: 13, weight: selected ? .semibold : .regular)).lineLimit(1)
                    .foregroundStyle(Color.primary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7).frame(height: 32)
            .background { if selected { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.1)) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(pane.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: 오른쪽

    private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            if rendering {
                HStack(spacing: 12) {
                    PaneIcon(pane: model.settingsPane, size: 36)
                    // 제목만 둔다 — 무엇을 정하는 곳인지는 아래 묶음 이름과 그림이 보여 준다
                    Text(model.settingsPane.title).font(.system(size: 17, weight: .bold))
                }
                .padding(.horizontal, 28).padding(.top, 32).padding(.bottom, 20)
            } else {
                // 화면의 창: 제목은 Finder의 도구 막대 제목처럼 신호등 단추와 같은 줄(높이 52)에 둔다
                Text(model.settingsPane.title).font(.system(size: 15, weight: .bold))
                    .padding(.horizontal, 28).frame(height: 52)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) { pane }
                    .padding(.horizontal, 28).padding(.top, rendering ? 0 : 8).padding(.bottom, 28)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea(.container, edges: rendering ? [] : .top)
        .background { if rendering { SettingsStyle.detail } }
    }

    @ViewBuilder private var pane: some View {
        switch model.settingsPane {
        case .reveal: revealPane
        case .pages: pagesPane
        case .chrome: chromePane
        case .scroll: scrollPane
        case .awake: awakePane
        case .menuBar: menuBarPane
        case .general: generalPane
        case .about: aboutPane
        }
    }

    private var speeds: [String] { [L("바로", "Instant"), L("짧게", "Short"), L("길게", "Long")] }

    private var revealPane: some View {
        Group {
            // 맨 위는 켜고 끄기와 기본 상태 (시스템 설정의 Wi‑Fi, Bluetooth 처럼 칸 이름과 같은 스위치가 먼저 온다).
            // 꺼 두면 아래 설정은 아무 일도 하지 않으니 흐리게 둔다 (페이지 버튼을 끄면 위치 그림이 흐려지는 것과 같다).
            SettingsCard {
                SettingRow(title: L("패널 펼치기", "Edge Peek"),
                           warning: model.trusted ? nil : L("손쉬운 사용 권한이 필요해요", "Needs Accessibility permission"),
                           warningLink: (L("시스템 설정 열기…", "Open System Settings…"), model.actions.openAccessibility)) {
                    SettingSwitch(isOn: model.enabled, label: L("패널 펼치기", "Edge Peek"), action: model.actions.toggleEnabled)
                        .disabled(!model.trusted)
                }
                CardDivider()
                SettingRow(title: L("파일 열거나 쉬면 접기", "Collapse on open or break"),
                           note: L("새 파일을 열 때, 5분 넘게 비웠다 돌아올 때 패널을 접어요", "Minimizes panels when you open a file or come back after 5 minutes away")) {
                    SettingSwitch(isOn: model.minimizeByDefault, label: L("파일 열거나 쉬면 접기", "Collapse on open or break"), action: model.actions.toggleMinimize)
                }
                .dependsOn(model.enabled)
            }
            revealDetails.dependsOn(model.enabled)
        }
    }

    private var revealDetails: some View {
        Group {
            SettingsCard(title: L("기다리는 시간", "Delay"),
                         footnote: L("길게 두면 마우스가 화면 끝을 스치기만 할 때는 패널이 펼쳐지지 않아요.",
                                     "Long keeps panels collapsed when the pointer only brushes past the edge.")) {
                SpeedPreview(reveal: model.reveal, collapse: model.collapse, still: rendering).padding(.vertical, 12)
                CardDivider()
                SettingRow(title: L("펼치기 전", "Expand"),
                           note: [L("화면 끝에 닿자마자 펼쳐요", "Expands the moment the pointer touches the edge"),
                                  L("끝에 0.06초 머물면 펼쳐요", "Expands after 0.06 s at the edge"),
                                  L("끝에 0.3초 머물면 펼쳐요", "Expands after 0.3 s at the edge")][model.reveal ?? 1]) {
                    SettingSegments(options: speeds, selection: model.reveal, label: L("펼치기 전", "Expand"), action: model.actions.setReveal)
                }
                CardDivider()
                SettingRow(title: L("접기 전", "Collapse"),
                           note: [L("패널을 벗어나는 즉시 접어요", "Collapses as soon as the pointer leaves"),
                                  L("벗어나고 0.12초 뒤 접어요", "Collapses 0.12 s after the pointer leaves"),
                                  L("벗어나고 0.4초 뒤 접어요", "Collapses 0.4 s after the pointer leaves")][model.collapse ?? 1]) {
                    SettingSegments(options: speeds, selection: model.collapse, label: L("접기 전", "Collapse"), action: model.actions.setCollapse)
                }
            }
            SettingsCard(title: L("펼치는 방법", "Ways to expand")) {
                EdgePicker(right: model.rightEdge, toggleRight: model.actions.toggleRightEdge)
                CardDivider()
                SettingRow(title: L("레이어 선택하면 펼치기", "Expand on layer selection"),
                           note: L("캔버스에서 고르면 양쪽 패널이 펼쳐지고, 선택을 풀면 접혀요", "Selecting on the canvas expands both panels; deselecting collapses them")) {
                    SettingSwitch(isOn: model.openOnSelect, label: L("레이어 선택하면 펼치기", "Expand on layer selection"), action: model.actions.toggleOpenOnSelect)
                }
            }
        }
    }

    /// 북마크바: 메뉴 패널의 '북마크바' 칸과 같은 것을 정한다. 꺼 두면 기다리는 시간은 아무 일도 하지 않으니 흐리게 둔다.
    private var chromePane: some View {
        Group {
            SettingsCard {
                SettingRow(title: L("마우스를 올리면 펼치기", "Show on hover"),
                           note: L("평소엔 숨겨 두고, 주소창 줄에 올리면 펼치고, 페이지로 내려가면 다시 접어요. 켤 때 항상 표시였으면 끌 때 되돌려요",
                                   "Hidden until you hover over the address bar; hides again on the page. A pinned bar comes back when you turn this off"),
                           warning: model.trusted ? nil : L("손쉬운 사용 권한이 필요해요", "Needs Accessibility permission"),
                           warningLink: (L("시스템 설정 열기…", "Open System Settings…"), model.actions.openAccessibility)) {
                    SettingSwitch(isOn: model.chromeBar, label: L("마우스를 올리면 펼치기", "Show on hover"), action: model.actions.toggleChromeBar)
                        .disabled(!model.trusted)
                }
            }
            SettingsCard(title: L("기다리는 시간", "Delay")) {
                SettingRow(title: L("펼치기 전", "Show"),
                           note: [L("주소창 줄에 닿자마자 펼쳐요", "Shows the moment the pointer reaches the address bar"),
                                  L("주소창 줄에 0.3초 멈추면 펼쳐요", "Shows after the pointer rests on the address bar for 0.3 s"),
                                  L("0.6초 멈추면 펼쳐요", "Shows after the pointer rests for 0.6 s")][model.chromeShow ?? 1]) {
                    SettingSegments(options: speeds, selection: model.chromeShow, label: L("펼치기 전", "Show"), action: model.actions.setChromeShow)
                }
                CardDivider()
                SettingRow(title: L("접기 전", "Hide"),
                           note: [L("페이지로 내려가자마자 접어요", "Hides as soon as the pointer moves down to the page"),
                                  L("페이지로 내려가고 0.3초 뒤 접어요", "Hides 0.3 s after the pointer moves down to the page"),
                                  L("페이지로 내려가고 0.8초 뒤 접어요", "Hides 0.8 s after the pointer moves down to the page")][model.chromeHide ?? 1]) {
                    SettingSegments(options: speeds, selection: model.chromeHide, label: L("접기 전", "Hide"), action: model.actions.setChromeHide)
                }
            }
            .dependsOn(model.chromeBar)
        }
    }

    /// 부드러운 스크롤: 메뉴 패널의 '부드러운 스크롤' 칸과 같은 것을 정한다
    private var scrollPane: some View {
        Group {
            SettingsCard(footnote: L("⌃를 누른 채 굴리면 확대처럼 한 칸씩 그대로 가요. ⇧를 누르면 가로로 가요.",
                                     "Hold Control to scroll in plain steps, for zooming. Hold Shift to scroll sideways.")) {
                SettingRow(title: L("부드러운 스크롤", "Smooth Scroll"),
                           note: L("마우스 휠만 바뀌어요. 한 칸에 가는 거리는 그대로예요", "Only the mouse wheel changes. Each step goes the same distance as before"),
                           warning: model.trusted ? nil : L("손쉬운 사용 권한이 필요해요", "Needs Accessibility permission"),
                           warningLink: (L("시스템 설정 열기…", "Open System Settings…"), model.actions.openAccessibility)) {
                    SettingSwitch(isOn: model.smoothScroll, label: L("부드러운 스크롤", "Smooth Scroll"), action: model.actions.toggleSmoothScroll)
                        .disabled(!model.trusted)
                }
            }
            SettingsCard {
                SettingRow(title: L("부드러운 정도", "Glide"),
                           note: [L("짧게 미끄러져요", "Short glide"),
                                  L("한 칸이 0.3초쯤 미끄러져요", "Each step glides for about 0.3 s"),
                                  L("길게 미끄러져요", "Long glide")][model.scrollFeel ?? 1]) {
                    SettingSegments(options: [L("약하게", "Light"), L("보통", "Normal"), L("강하게", "Strong")],
                                    selection: model.scrollFeel, label: L("부드러운 정도", "Glide"), action: model.actions.setScrollFeel)
                }
            }
            .dependsOn(model.smoothScroll)
        }
    }

    /// 잠자기 막기: 메뉴 패널의 '잠자기 막기' 칸과 같은 것을 정한다
    private var awakePane: some View {
        Group {
            SettingsCard(footnote: L("배터리로 쓰다 10% 이하로 떨어지면 스스로 꺼져요. 뚜껑을 닫으면 평소처럼 잠들어요.",
                                     "Turns itself off on battery at 10% or below. Closing the lid still puts the Mac to sleep.")) {
                SettingRow(title: L("잠자기 막기", "Keep Awake"),
                           note: model.keepAwake ? model.awakeNote : L("켜면 정한 시간 동안 Mac과 화면이 잠들지 않아요", "While on, the Mac and display stay awake")) {
                    SettingSwitch(isOn: model.keepAwake, label: L("잠자기 막기", "Keep Awake"), action: model.actions.toggleKeepAwake)
                }
                CardDivider()
                SettingRow(title: L("시간", "Duration"),
                           note: L("켜 있는 동안 바꾸면 지금부터 다시 세요", "Changing it while on starts over from now")) {
                    SettingSegments(options: KeepAwakeRules.choices.map(KeepAwakeRules.label),
                                    selection: model.awakeMinutes, label: L("시간", "Duration"), action: model.actions.setAwakeMinutes)
                }
            }
        }
    }

    private var pagesPane: some View {
        Group {
            SettingsCard(title: L("Figma 창", "Figma window")) {
                SettingRow(title: L("페이지 버튼", "Page button"),
                           note: L("Figma 왼쪽 아래에 지금 페이지 이름과 ‹ › 버튼을 띄워요", "Shows the current page and ‹ › at Figma's bottom left")) {
                    SettingSwitch(isOn: model.showChip, label: L("페이지 버튼", "Page button"), action: model.actions.toggleChip)
                }
                ChipPlacePicker(selection: model.chipPlace, enabled: model.showChip, action: model.actions.setChipPlace)
            }
        }
    }

    /// 메뉴 막대: 메뉴 패널의 '아이콘' 칸과 같은 것을 정한다 (보이기, 그림 고르기, 그림 대신 날씨).
    /// 아이콘을 숨기면 아래 것은 메뉴 막대에 보이지 않으니 흐리게 둔다.
    private var menuBarPane: some View {
        let denied = model.weatherMode > 0 && model.weatherDenied
        return Group {
            SettingsCard {
                SettingRow(title: L("아이콘 보이기", "Show icon"),
                           note: L("숨겨도 Layerhover는 그대로 돌아요. 앱을 다시 열면 돌아와요", "Layerhover keeps running while hidden; open the app again to bring it back")) {
                    SettingSwitch(isOn: model.menuBarIconShown, label: L("아이콘 보이기", "Show icon"), action: model.actions.toggleMenuBarIcon)
                }
            }
            SettingsCard(title: L("그림", "Picture")) {
                MarkPicker(marks: model.marks, selected: model.weatherMode == 0 ? model.selectedMark : nil, select: model.actions.selectMark)
                CardDivider()
                SettingRow(title: L("그림 대신 날씨", "Weather instead"),
                           note: L("켜면 그림 대신 지금 날씨를 보여요", "Shows the current weather instead of the picture"),
                           warning: denied ? model.weatherStatus : nil,
                           warningLink: (L("시스템 설정 열기…", "Open System Settings…"), model.actions.openLocationSettings)) {
                    LHSegmented(options: [L("끔", "Off"), L("날씨만", "Weather"), L("날씨와 온도", "Weather + °")],
                                selection: model.weatherMode, label: L("그림 대신 날씨", "Weather instead"), height: 24, fontSize: 12) { i in
                        if i != model.weatherMode { model.actions.setWeatherMode(i) }
                    }
                    .frame(width: 252)
                }
            }
            .dependsOn(model.menuBarIconShown)
        }
    }

    private var generalPane: some View {
        Group {
            SettingsCard(title: L("시작", "Startup")) {
                SettingRow(title: L("로그인할 때 열기", "Open at login"),
                           note: L("Mac에 로그인하면 메뉴 막대에 자동으로 떠요", "Starts in the menu bar when you log in")) {
                    SettingSwitch(isOn: model.launchAtLogin, label: L("로그인할 때 열기", "Open at login"), action: model.actions.toggleLogin)
                }
            }
            SettingsCard(title: L("작업 시간", "Work time")) {
                SettingRow(title: L("작업 시간 기록", "Record work time"),
                           note: L("Figma와 AI 앱을 쓴 시간을 이 Mac에만 저장해요", "Time in Figma and AI apps, kept on this Mac only")) {
                    SettingSwitch(isOn: model.workLog, label: L("작업 시간 기록", "Record work time"), action: model.actions.toggleWorkLog)
                }
                CardDivider()
                SettingRow(title: L("이번 주 기록", "This week"),
                           note: L("요일별, 파일별로 모아 보고 내보낼 수 있어요", "By day and by file, with export")) {
                    Button(L("열기…", "Open…"), action: model.actions.showSummary).controlSize(.regular)
                }
            }
            SettingsCard(title: L("언어", "Language")) {
                SettingRow(title: L("화면 언어", "Interface language"),
                           note: L("바꾸면 Layerhover가 다시 시작해요", "Layerhover restarts to apply it")) {
                    SettingSegments(options: [L("자동", "Auto"), "한국어", "English"],
                                    selection: ["auto", "ko", "en"].firstIndex(of: appLanguage),
                                    label: L("화면 언어", "Interface language")) { i in model.actions.setLanguage(["auto", "ko", "en"][i]) }
                }
            }
        }
    }

    private var aboutPane: some View {
        Group {
            HStack(spacing: 16) {
                GlassFill(radius: 12).frame(width: 52, height: 52)
                    .overlay(MarkImage(id: model.weatherMode > 0 ? MarkLibrary.weatherID : model.selectedMark, playing: false, size: 30))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Layerhover").font(.system(size: 15, weight: .semibold))
                    Text(L("버전 \(model.version)", "Version \(model.version)")).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            SettingsCard(title: L("업데이트", "Updates")) {
                SettingRow(title: L("자동으로 업데이트", "Update automatically"),
                           note: L("새 버전이 나오면 받아서 다시 시작해요. Figma를 쓰는 중이면 기다려요", "Installs new versions and restarts. Waits while you're in Figma")) {
                    SettingSwitch(isOn: model.autoUpdate, label: L("자동으로 업데이트", "Update automatically"), action: model.actions.toggleAutoUpdate)
                }
                CardDivider()
                SettingRow(title: L("새 버전 확인", "Check for updates"), status: model.updateStatus) {
                    if model.updateVersion != nil && !model.updateBusy {
                        Button(L("설치", "Install"), action: model.actions.installUpdate).controlSize(.regular)
                    } else {
                        Button(L("지금 확인", "Check Now"), action: model.actions.checkUpdate).controlSize(.regular).disabled(model.updateBusy)
                    }
                }
            }
            SettingsCard(title: L("권한", "Permissions")) {
                SettingRow(title: L("손쉬운 사용", "Accessibility"),
                           note: L("Figma의 접기와 펼치기 버튼, 브라우저의 북마크바 메뉴를 대신 누르고, 마우스 휠을 부드럽게 하는 데만 써요",
                                   "Used only to press Figma's minimize and expand buttons and the browser's bookmarks bar menu, and to smooth the mouse wheel")) {
                    if model.trusted {
                        Label(L("켜져 있음", "On"), systemImage: "checkmark.circle.fill")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                            .labelStyle(TintedIconLabel(tint: .green))
                    } else {
                        Button(L("시스템 설정 열기…", "Open System Settings…"), action: model.actions.openAccessibility).controlSize(.regular)
                    }
                }
            }
            SettingsCard(title: L("도움말", "Help")) {
                SettingRow(title: L("사용법", "How it works"),
                           note: L("처음 켰을 때 본 안내를 다시 봐요", "Shows the welcome guide again")) {
                    Button(L("보기…", "Show…"), action: model.actions.showGuide).controlSize(.regular)
                }
                CardDivider()
                SettingRow(title: L("진단 파일", "Diagnostics"),
                           note: L("문제를 알릴 때 첨부할 기록 파일을 Finder에서 보여 줘요", "Reveals the log file in Finder to attach to a bug report")) {
                    Button(L("Finder에서 보기", "Show in Finder"), action: model.actions.showLog).controlSize(.regular)
                }
            }
        }
    }
}

extension View {
    /// 위의 스위치가 꺼져 있으면 아무 일도 하지 않는 설정: 흐리게 두고 누를 수 없게 한다
    func dependsOn(_ on: Bool) -> some View { opacity(on ? 1 : 0.45).disabled(!on) }
}

private struct TintedIconLabel: LabelStyle {
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon.foregroundStyle(tint); configuration.title }
    }
}

/// 설정 창의 옆줄 판: 그림으로 저장할 때는 단색 옆줄, 화면에서는 창 안에 떠 있는 유리 판
private struct FloatingSidebar: ViewModifier {
    let rendering: Bool
    func body(content: Content) -> some View {
        if rendering {
            content.background(SettingsStyle.sidebar)
        } else {
            content
                .liquidGlass(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(8)
        }
    }
}
