// 유리 재질 — 앱 전체가 같은 유리를 쓴다.
//
// macOS 26 이상: 시스템 Liquid Glass(SwiftUI glassEffect). 뒤 화면을 실제로 굴절시키고(렌즈), 빛이 맺히고,
//   마우스를 올리거나 누르면 유리가 반응한다(interactive). 조각은 하나씩 따로 그린다:
//   GlassEffectContainer로 묶으면 렌즈(가장자리 굴절)가 사라지고 뿌연 회색 덩어리가 된다 (2026-11-24 화면 실측).
// macOS 13–25: 창 뒤를 흐리게 비추는 재질 위에, 같은 물리 모델로 계산한 '유리 두께의 빛'(GlassLight)을 얹는다.
//
// 규칙 (Apple Liquid Glass 원칙):
//  - 유리 위에 유리를 겹치지 않는다. 유리는 바탕(바탕화면, 다른 앱) 바로 위에 뜬다.
//  - 글자와 기호는 늘 유리 위에만 둔다 (맨 바탕 위에 글자를 두지 않는다).
//  - 색 유리(tint)는 '고른 것' 하나에만 쓴다.

import AppKit
import CoreImage
import SwiftUI

/// 시스템 유리를 쓸 수 있는가. 그림으로 저장할 때(--render-…)는 화면 밖에서 그려 시스템 유리가 안 보이므로 쓰지 않는다.
let useSystemGlass: Bool = {
    if #available(macOS 26.0, *) { return !args.contains { $0.hasPrefix("--render") } }
    return false
}()
/// 화면 확인 모드에서만: LAYERHOVER_REDUCE_TRANSPARENCY=1 이면 '투명도 줄이기'를 켠 것처럼 그린다
let previewReduceTransparency = ProcessInfo.processInfo.environment["LAYERHOVER_UI_PREVIEW"] == "1"
    && ProcessInfo.processInfo.environment["LAYERHOVER_REDUCE_TRANSPARENCY"] == "1"
/// 화면 밖에서 그림으로 저장하는 중 (창 뒤를 비추는 재질도 그려지지 않는다)
let renderingOffscreen = args.contains { $0.hasPrefix("--render") }

// MARK: - 유리 조각

/// 떠 있는 유리 조각 하나. `.liquidGlass(RoundedRectangle(...))`
struct LiquidGlass<S: Shape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    var strength: Double = 0.5   // 색 유리의 진하기: 고른 칸 0.5, 주요 단추(손쉬운 사용 열기 등) 0.9
    var interactive = false
    var hovered = false          // macOS 13–25에서만 쓴다 (시스템 유리는 스스로 반응한다)
    @Environment(\.colorScheme) private var scheme
    @Environment(\.lhPanelGlass) private var panelGlass
    @Environment(\.lhHaloReport) private var haloOn
    @Environment(\.lhGlassLight) private var glassLight
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), useSystemGlass {
            // 메뉴 막대 패널(어두운 테마)은 제어 센터처럼 투명한(clear) 유리에 어두운 막(35%)을 한 겹 입힌다:
            // 가장자리가 밝게 맺히고 굴절하며, 뒤가 흐릿하게 비친다. 서리 낀 regular 유리는 뿌옇게 막혀 보인다.
            // (2026-11-24 화면 기록과 같은 바탕을 깔고 칸마다 잰 값: 밝은 바탕 145, 159, 176 ↔ 146, 163, 167,
            //  파란 바탕 11, 37, 144 ↔ 14, 36, 157)
            content
                .background { if clearPanel { shape.fill(Color.black.opacity(0.35)) } }
                .glassEffect(glass, in: shape)
                .background { if panelGlass && haloOn { haloReport } }
        } else {
            content.background { legacy }
        }
    }

    /// 고른 칸은 색 유리: 이 macOS에서 기본(regular) 유리는 색을 받지 않아(실측), 투명(clear) 유리에 색을 입힌다.
    /// 색이 몸을 채워 주므로 투명 유리여도 글씨가 읽힌다. 진하기는 파랑이 튀지 않을 만큼 (0.5).
    @available(macOS 26.0, *)
    private var glass: Glass {
        if let tint { return Glass.clear.tint(tint.opacity(strength)).interactive(interactive) }
        if clearPanel { return Glass.clear.interactive(interactive) }
        return Glass.regular.interactive(interactive)
    }
    /// 패널 안의 색 없는 유리 (어두운 테마): 투명한 유리 + 어두운 막.
    /// '투명도 줄이기'를 켠 사람에게는 쓰지 않는다: 시스템이 그 설정에 맞춰 그리는 regular 유리를 그대로 둔다 (Apple 지침).
    private var clearPanel: Bool { panelGlass && tint == nil && scheme == .dark && !reduceTransparency && !previewReduceTransparency }

    /// 이 조각의 자리를 패널 뒤 흐림(PanelHalo)에 알린다
    private var haloReport: some View {
        GeometryReader { g in
            Color.clear.preference(key: HaloShapesKey.self,
                                   value: [HaloShape(rect: g.frame(in: .named(PanelHalo.space)), radius: cornerRadius(g.size))])
        }
    }
    private func cornerRadius(_ size: CGSize) -> CGFloat {
        if let r = shape as? RoundedRectangle { return r.cornerSize.width }
        return min(size.width, size.height) / 2      // 알약, 동그라미
    }

    /// macOS 13–25 (그리고 그림 저장): 흐린 재질 + 유리 두께의 빛 + 그림자 (옅은 창 색으로 제어 센터의 서리 낀 밝기에 맞춘다)
    private var legacy: some View {
        let dark = scheme == .dark
        return ZStack {
            // 그림자: 모양 밖에만 (아래로 5pt, 흐림 8). 모양 자리는 도려내 유리 속을 어둡게 하지 않는다.
            // (거의 투명한 모양에 .shadow를 걸면 그림자도 그만큼 투명해져 보이지 않았다.)
            // 시스템 유리를 같은 바탕에서 찍어 잰 바깥 밝기에 맞춘 진하기: 밝은 테마 7%, 어두운 테마 10%
            ZStack {
                shape.fill(Color.black).offset(y: 5).blur(radius: 8)
                shape.fill(Color.black).blendMode(.destinationOut)
            }
            .compositingGroup()
            .opacity(dark ? 0.10 : 0.07)
            .allowsHitTesting(false)
            if renderingOffscreen {
                shape.fill(Color(nsColor: .windowBackgroundColor).opacity(0.92))
            } else {
                VisualEffect(material: .popover).clipShape(shape)
            }
            shape.fill(tint.map { $0.opacity(strength > 0.7 ? 0.9 : dark ? 0.32 : 0.22) }
                       ?? Color(nsColor: .windowBackgroundColor).opacity(hovered ? 0.05 : 0.22))
            if hovered { shape.fill(Color.primary.opacity(0.05)) }
            if glassLight { GlassLightView(shape: shape) }
        }
    }
}

extension View {
    func liquidGlass<S: Shape>(_ shape: S, tint: Color? = nil, strength: Double = 0.5, interactive: Bool = false, hovered: Bool = false) -> some View {
        modifier(LiquidGlass(shape: shape, tint: tint, strength: strength, interactive: interactive, hovered: hovered))
    }
}

// MARK: - 유리 두께의 빛 (macOS 13–25)

/// 유리 가장자리의 빛을 한 번 계산해 그림 두 장으로 만든다 (크기, 모서리, 밝기 테마마다 한 번, 캐시).
/// macOS 26 시스템 유리(regular)를 같은 바탕 위에서 찍어 잰 가장자리 단면에 맞춘다 (2026-12 실측, 정적인 그림이라 굴절은 없다):
///  1. 모양: SwiftUI가 자르는 것과 같은 윤곽(연속 모서리)에서 잰 거리와 바깥 법선
///  2. 빛은 위, 아래 가장자리에만: 바깥 1pt에 밝은 띠(밝은 테마는 대비도 살짝 줄인다), 그 안쪽 몇 pt에 걸쳐 옅게 사라진다
///  3. 법선이 가로인 곳(옆, 끝 둥근 부분의 옆)은 빛 없이 테두리 밖 0.5pt에 옅은 회색 실선만 (작은 모양일수록 옅게)
///  4. 무지갯빛(분산), 빛 쪽/그림자 쪽 구분은 없다 (시스템 유리에 보이지 않는다)
enum GlassLight {
    private struct Key: Hashable { let w: Int, h: Int, r: Int, bezel: Int, dark: Bool, continuous: Bool }
    /// shade: 보통 겹치기 (검은 막 — 테두리 밖 어두운 선, 빛 띠의 대비 줄임), light: 더하기(plusLighter)로 얹는 빛
    struct Layers { let shade: CGImage; let light: CGImage }
    private static var cache: [Key: Layers] = [:]
    static let cacheLimit = 64
    /// 지금 캐시에 든 모양 수 (자동 시험용)
    static var cachedCount: Int { cache.count }
    static let scale = 2
    /// 모양 밖으로 그리는 폭 (pt): 테두리 바깥 어두운 선(lineOut)이 여기 들어간다
    static let pad: CGFloat = 1
    /// 가장자리 띠 폭 (실측: 128pt 이상 16pt, 64pt 13–14pt)
    static func bezel(width: CGFloat, height: CGFloat) -> CGFloat { min(16, max(8, 10 + min(width, height) * 0.05)) }

    /// 실측 값 (regular 유리, 바탕 = 안쪽 유리 기준): 바깥 1pt 빛 띠 [−1, −0.5], [−0.5, 0] 의 더하는 밝기(0–255)와 검은 막,
    /// 그 안쪽으로 사라지는 옅은 빛, 테두리 밖 [0, lineOut] 의 어두운 선 (옆 = 법선이 가로, 위 = 법선이 세로).
    /// 옆 선은 작은 모양일수록 옅다: 짧은 변 sideSmall pt 이하에서 sideLine.0, sideBig pt 이상에서 sideLine.1
    /// 빛 띠의 세기는 |법선 y|^liftPow (밝은 테마 2: 법선이 수평에서 45° 기울면 0.5, 30°면 0.25 — 끝 둥근 부분을 따라 감싸 돈다.
    /// 어두운 테마 2.5: 대각에서 더 빨리 옅어진다)
    private struct Tone { let lit: (Double, Double), dim: Double, tail: Double, sideLine: (Double, Double), topLine: Double, liftPow: Double }
    private static let lightTone = Tone(lit: (57, 66), dim: 0.18, tail: 12, sideLine: (0.24, 0.28), topLine: 0.08, liftPow: 2)
    private static let darkTone = Tone(lit: (33, 46), dim: 0, tail: 10, sideLine: (0.38, 0.52), topLine: 0, liftPow: 2.5)
    private static let sideSmall = 64.0, sideBig = 128.0, lineOut = 0.5

    /// 빛 띠의 대비 줄임(dim)은 빛 띠와 같은 세기로, 그 안쪽으로 사라지는 옅은 빛(tail)은 위, 아래에만: |법선 y|^4 (대각에는 거의 없다).
    /// 바깥 선은 옆에서 위로 갈수록 1 − |법선 y|^3 만큼 옅어진다
    private static let tailPow = 4.0, linePow = 3.0

    static func images(width: CGFloat, height: CGFloat, radius: CGFloat, bezel: CGFloat, dark: Bool, continuous: Bool) -> Layers? {
        let key = Key(w: Int(width.rounded()), h: Int(height.rounded()), r: Int(radius.rounded()), bezel: Int(bezel.rounded()),
                      dark: dark, continuous: continuous)
        if let c = cache[key] { return c }
        let s = Double(scale), pd = Double(pad)
        let W = (key.w + 2 * Int(pad)) * scale, H = (key.h + 2 * Int(pad)) * scale
        guard key.w > 0, key.h > 0, W * H < 4_000_000 else { return nil }
        let tone = dark ? darkTone : lightTone
        let sizeT = min(max((Double(min(key.w, key.h)) - sideSmall) / (sideBig - sideSmall), 0), 1)
        let sideLine = tone.sideLine.0 + (tone.sideLine.1 - tone.sideLine.0) * sizeT
        let fall = max(Double(key.bezel), 1) / 11              // 안쪽 옅은 빛이 사라지는 길이 (16pt 띠 → 1.45pt)
        let reach = 1 + fall * 3.6                              // 이보다 안쪽은 0
        // 모양의 실제 윤곽 (SwiftUI가 자르는 것과 같은 곡선)을 꺾은선으로
        let bw = Double(key.w), bh = Double(key.h)
        let path = RoundedRectangle(cornerRadius: CGFloat(min(Double(key.r), min(bw, bh) / 2)), style: continuous ? .continuous : .circular)
            .path(in: CGRect(x: 0, y: 0, width: bw, height: bh))
        var pts: [(Double, Double)] = []
        var cur = (0.0, 0.0)
        func add(_ p: (Double, Double)) {
            if let l = pts.last, abs(l.0 - p.0) + abs(l.1 - p.1) < 1e-6 { return }
            pts.append(p)
        }
        path.forEach { e in
            switch e {
            case .move(let a): cur = (a.x, a.y); add(cur)
            case .line(let a): cur = (a.x, a.y); add(cur)
            case .quadCurve(let a, let c):
                for i in 1...16 { let t = Double(i) / 16, u = 1 - t
                    add((u * u * cur.0 + 2 * u * t * c.x + t * t * a.x, u * u * cur.1 + 2 * u * t * c.y + t * t * a.y)) }
                cur = (a.x, a.y)
            case .curve(let a, let c1, let c2):
                for i in 1...16 { let t = Double(i) / 16, u = 1 - t
                    add((u * u * u * cur.0 + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * a.x,
                         u * u * u * cur.1 + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * a.y)) }
                cur = (a.x, a.y)
            case .closeSubpath: break
            }
        }
        if let f = pts.first, let l = pts.last, abs(f.0 - l.0) + abs(f.1 - l.1) < 1e-6 { pts.removeLast() }
        let n = pts.count
        guard n >= 3 else { return nil }
        // 모서리 곡선이 상자 변에서 떨어져 있는 범위 (각 변을 따라 잰 길이, 연속 모서리는 반지름의 약 1.53배).
        // 이 범위 밖에서는 윤곽이 상자의 곧은 변이라, 상자 변까지 거리가 곧 윤곽까지 거리다.
        var cornerReach = 0.0
        for p in pts {
            let ex = min(p.0, bw - p.0), ey = min(p.1, bh - p.1)
            if min(ex, ey) > 0.01 { cornerReach = max(cornerReach, max(ex, ey)) }
        }
        let cornerZone = cornerReach + reach + 0.5
        // 선분마다 바깥 법선, 꼭짓점마다 이웃 선분 법선의 평균 (법선이 선분 사이에서 매끄럽게 이어지도록)
        let cx = bw / 2, cy = bh / 2
        var segN = [(Double, Double)](repeating: (0, 0), count: n)
        for i in 0..<n {
            let a = pts[i], b = pts[(i + 1) % n]
            let dx = b.0 - a.0, dy = b.1 - a.1, l = max((dx * dx + dy * dy).squareRoot(), 1e-9)
            var nx = dy / l, ny = -dx / l
            if nx * ((a.0 + b.0) / 2 - cx) + ny * ((a.1 + b.1) / 2 - cy) < 0 { nx = -nx; ny = -ny }
            segN[i] = (nx, ny)
        }
        var vtxN = [(Double, Double)](repeating: (0, 0), count: n)
        for i in 0..<n {
            let p = segN[(i + n - 1) % n], q = segN[i]
            let x = p.0 + q.0, y = p.1 + q.1, l = max((x * x + y * y).squareRoot(), 1e-9)
            vtxN[i] = (x / l, y / l)
        }
        // 픽셀 하나가 띠 [lo, hi] 를 덮는 몫 (픽셀 폭 = 1/scale pt, 법선 방향 상자 필터)
        let hp = 0.5 / s
        func cov(_ d: Double, _ lo: Double, _ hi: Double) -> Double { min(max((min(hi, d + hp) - max(lo, d - hp)) / (2 * hp), 0), 1) }
        // 선분을 칸(한 변 = 띠 깊이보다 넓게)에 나눠 담아, 픽셀마다 주변 3×3 칸의 선분만 본다
        let cell = reach + 1.5
        let gw = Int((bw + 2 * pd) / cell) + 1, gh = Int((bh + 2 * pd) / cell) + 1
        var grid = [[Int]](repeating: [], count: gw * gh)
        for i in 0..<n {
            let a = pts[i], b = pts[(i + 1) % n]
            let x0 = Int((min(a.0, b.0) + pd) / cell), x1 = Int((max(a.0, b.0) + pd) / cell)
            let y0 = Int((min(a.1, b.1) + pd) / cell), y1 = Int((max(a.1, b.1) + pd) / cell)
            for gy in max(y0, 0)...min(y1, gh - 1) { for gx in max(x0, 0)...min(x1, gw - 1) { grid[gy * gw + gx].append(i) } }
        }
        var shade = [UInt8](repeating: 0, count: W * H * 4), light = [UInt8](repeating: 0, count: W * H * 4)
        for y in 0..<H {
            let py = (Double(y) + 0.5) / s - pd
            let ey = min(py, bh - py)                           // 위, 아래 상자 변까지 거리
            for x in 0..<W {
                let px = (Double(x) + 0.5) / s - pd
                let ex = min(px, bw - px)
                // 띠보다 안쪽이면 건너뛴다. 모서리 곡선 근처(두 방향 모두 곡선 범위 안)는 상자 변까지 거리가
                // 윤곽까지 거리보다 멀 수 있어 건너뛰지 않는다 (그러면 모서리 대각선에서 빛과 선이 끊긴다).
                if min(ey, ex) > reach + 0.5 && !(ex < cornerZone && ey < cornerZone) { continue }
                // 가장 가까운 선분
                var best = Double.infinity, bi = 0, bt = 0.0
                let cx0 = Int((px + pd) / cell), cy0 = Int((py + pd) / cell)
                for gy in max(cy0 - 1, 0)...min(cy0 + 1, gh - 1) { for gx in max(cx0 - 1, 0)...min(cx0 + 1, gw - 1) {
                    for i in grid[gy * gw + gx] {
                        let a = pts[i], b = pts[(i + 1) % n]
                        let dx = b.0 - a.0, dy = b.1 - a.1
                        let t = min(max(((px - a.0) * dx + (py - a.1) * dy) / max(dx * dx + dy * dy, 1e-12), 0), 1)
                        let qx = a.0 + dx * t - px, qy = a.1 + dy * t - py
                        let dd = qx * qx + qy * qy
                        if dd < best { best = dd; bi = i; bt = t }
                    }
                } }
                if !best.isFinite { continue }
                let n0 = vtxN[bi], n1 = vtxN[(bi + 1) % n]
                var nx = n0.0 + (n1.0 - n0.0) * bt, ny = n0.1 + (n1.1 - n0.1) * bt
                let nl = max((nx * nx + ny * ny).squareRoot(), 1e-9); nx /= nl; ny /= nl
                let a = pts[bi], b = pts[(bi + 1) % n]
                let qx = a.0 + (b.0 - a.0) * bt, qy = a.1 + (b.1 - a.1) * bt
                let side = (px - qx) * segN[bi].0 + (py - qy) * segN[bi].1
                let d = side >= 0 ? best.squareRoot() : -best.squareRoot()
                if d > lineOut + hp || d < -reach { continue }
                // 빛은 위, 아래 가장자리에만 (법선이 세로일수록), 옆(법선이 가로)에는 바깥 어두운 선만
                let v = abs(ny), vp = pow(v, tone.liftPow), vt = pow(v, tailPow)
                let line = tone.topLine + (sideLine - tone.topLine) * (1 - pow(v, linePow))
                let alpha = vp * tone.dim * cov(d, -1, 0) + line * cov(d, 0, lineOut)
                let add = vp * (tone.lit.0 * cov(d, -1, -0.5) + tone.lit.1 * cov(d, -0.5, 0))
                          + vt * tone.tail * exp((min(d, -1) + 1) / fall) * cov(d, -.infinity, -1)
                let i = (y * W + x) * 4
                shade[i + 3] = UInt8(min(max(alpha, 0), 1) * 255 + 0.5)
                let l = UInt8(min(max(add, 0), 255) + 0.5)
                light[i] = l; light[i + 1] = l; light[i + 2] = l; light[i + 3] = l
            }
        }
        func make(_ buf: inout [UInt8]) -> CGImage? {
            guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(data: &buf, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            return ctx.makeImage()
        }
        guard let si = make(&shade), let li = make(&light) else { return nil }
        let layers = Layers(shade: si, light: li)
        // 캐시는 한도까지만 (쓰는 모양은 보통 열 몇 가지라, 넘치면 다 비우고 다시 채운다)
        if cache.count >= cacheLimit { cache.removeAll(keepingCapacity: true) }
        cache[key] = layers
        return layers
    }
}

/// 유리 조각 위에 얹는 빛 두 겹. 모양에서 모서리 반지름, 곡선 종류를 읽어 같은 윤곽으로 그리고,
/// 테두리 밖 어두운 선이 들어가도록 모양보다 사방 GlassLight.pad 만큼 크게 그린다.
struct GlassLightView<S: Shape>: View {
    let shape: S
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        GeometryReader { g in
            let r = GlassLightView.radius(of: shape, in: g.size)
            if let l = GlassLight.images(width: g.size.width, height: g.size.height, radius: r,
                                         bezel: GlassLight.bezel(width: g.size.width, height: g.size.height),
                                         dark: scheme == .dark, continuous: GlassLightView.continuous(shape)) {
                let p = GlassLight.pad
                ZStack {
                    Image(decorative: l.shade, scale: CGFloat(GlassLight.scale)).resizable()
                    Image(decorative: l.light, scale: CGFloat(GlassLight.scale)).resizable().blendMode(.plusLighter)
                }
                .frame(width: g.size.width + 2 * p, height: g.size.height + 2 * p)
                .position(x: g.size.width / 2, y: g.size.height / 2)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    static func radius(of shape: S, in size: CGSize) -> CGFloat {
        if let rr = shape as? RoundedRectangle { return rr.cornerSize.width }
        if shape is Capsule { return min(size.width, size.height) / 2 }
        if shape is Circle { return min(size.width, size.height) / 2 }
        return 0
    }
    /// 연속 모서리(.continuous)인가: SwiftUI 기본 Capsule()과 .continuous 둥근 사각형은 원호가 아니다
    static func continuous(_ shape: S) -> Bool {
        if let rr = shape as? RoundedRectangle { return rr.style == .continuous }
        if let c = shape as? Capsule { return c.style == .continuous }
        return false
    }
}

// MARK: - 유리 단추

/// 누를 수 있는 유리 조각. macOS 26 이상은 시스템 유리가 마우스, 누름에 스스로 반응하고,
/// 그 아래 버전은 마우스를 올리면 밝아지고 누르면 살짝 작아진다.
struct GlassKeyStyle<S: Shape>: ButtonStyle {
    let shape: S
    var tint: Color? = nil
    var strength: Double = 0.5     // 색 유리의 진하기 (주요 단추 0.9)
    func makeBody(configuration: Configuration) -> some View {
        GlassKeyBody(configuration: configuration, shape: shape, tint: tint, strength: strength)
    }
}

private struct GlassKeyBody<S: Shape>: View {
    let configuration: ButtonStyle.Configuration
    let shape: S
    let tint: Color?
    let strength: Double
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.lhPanelOpen) private var panelOpen
    @Environment(\.lhTileLook) private var look
    var body: some View {
        configuration.label
            .opacity(look == .lifted ? 0.5 : 1)
            // 마우스를 올리면 유리 안쪽이 살짝 밝아진다 (유리 위에 덧대지 않고 유리 속 내용으로 그린다)
            .background { if useSystemGlass && enabled && look == .normal && (hovering || configuration.isPressed) {
                shape.fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0.07)) } }
            // 칸을 옮길 때 누른 칸은 흰색 29%만큼 밝아진다 (TileArrange.swift, 같은 바탕에서 잰 제어 센터 값).
            // 집은 칸은 평소 칸과 같은 유리에 기호와 글자만 50% (어두워 보이는 것은 밑의 구멍 때문이다)
            .background { if look == .pressed { shape.fill(Color.white.opacity(0.29)) } }
            .contentShape(shape)
            .liquidGlass(shape, tint: tint, strength: strength, interactive: enabled && look == .normal, hovered: hovering && enabled && look == .normal)
            .scaleEffect(!useSystemGlass && configuration.isPressed ? 0.97 : 1)
            .onHover { hovering = $0 }
            // 패널은 숨기기만 해서 닫힐 때 마우스가 떠난 것이 전해지지 않는다
            .onChange(of: panelOpen) { if !$0 { hovering = false } }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// 칸 속 동그라미 단추 (켜고 끄기): 누르면 살짝 작아지고 어두워지며, 마우스를 올리면 살짝 밝아진다.
/// 칸 전체(유리)는 그 아래의 '자세히' 단추가 맡고, 동그라미만 이 단추다 (제어 센터와 같다).
struct DiscKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { DiscKeyBody(configuration: configuration) }
}

private struct DiscKeyBody: View {
    let configuration: ButtonStyle.Configuration
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.lhPanelOpen) private var panelOpen
    @Environment(\.lhTileLook) private var look
    var body: some View {
        configuration.label
            .opacity(look == .lifted ? 0.5 : 1)
            .brightness(!enabled ? 0 : configuration.isPressed ? -0.1 : hovering ? 0.05 : 0)
            .scaleEffect(enabled && configuration.isPressed ? 0.92 : 1)
            .onHover { hovering = $0 }
            .onChange(of: panelOpen) { if !$0 { hovering = false } }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// 유리 알약 하나 안에 든 여러 단추 중 하나 (예: ‹ 이번 주 ›). 알약 전체가 유리 한 조각이고, 단추는 그 속 내용이다.
struct GlassSegmentStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { GlassSegmentBody(configuration: configuration) }
}

private struct GlassSegmentBody: View {
    let configuration: ButtonStyle.Configuration
    @State private var hovering = false
    var body: some View {
        configuration.label
            .background { if hovering || configuration.isPressed {
                Capsule().fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0.07)) } }
            .contentShape(Capsule())
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

// MARK: - 메뉴 막대 패널 뒤 흐림

/// 메뉴 막대 패널 안의 유리인가 (패널에서만: 어두운 테마의 옅은 막, 뒤 흐림 자리 알리기)
private struct PanelGlassKey: EnvironmentKey { static let defaultValue = false }
/// 이 유리 조각의 자리를 패널 뒤 흐림에 알릴지 (세부 화면이 다 펼쳐져 가려진 칸들은 알리지 않는다)
private struct HaloReportKey: EnvironmentKey { static let defaultValue = true }
/// 메뉴 막대 패널이 떠 있는지 (패널 밖 창에서는 늘 true). 닫힐 때 단추의 마우스 올림 모습을 지운다
private struct PanelOpenKey: EnvironmentKey { static let defaultValue = true }
/// 칸을 옮길 때의 모습 (TileArrange.swift)
enum TileLook { case normal, pressed, lifted }
private struct TileLookKey: EnvironmentKey { static let defaultValue = TileLook.normal }
/// 유리 두께의 빛(GlassLight)을 그릴지 (macOS 13–25). 크기가 매 화면 바뀌는 동안(칸 → 세부 화면)은 끈다:
/// 화면마다 새 크기의 그림을 계산하느라 움직임이 끊기고 캐시가 불어났다
private struct GlassLightKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var lhPanelGlass: Bool {
        get { self[PanelGlassKey.self] }
        set { self[PanelGlassKey.self] = newValue }
    }
    var lhHaloReport: Bool {
        get { self[HaloReportKey.self] }
        set { self[HaloReportKey.self] = newValue }
    }
    var lhPanelOpen: Bool {
        get { self[PanelOpenKey.self] }
        set { self[PanelOpenKey.self] = newValue }
    }
    var lhGlassLight: Bool {
        get { self[GlassLightKey.self] }
        set { self[GlassLightKey.self] = newValue }
    }
    var lhTileLook: TileLook {
        get { self[TileLookKey.self] }
        set { self[TileLookKey.self] = newValue }
    }
}

/// 패널의 유리 조각 하나가 차지하는 자리 (PanelHalo 좌표: 패널 내용의 왼쪽 위가 0)
struct HaloShape: Equatable {
    var rect: CGRect
    var radius: CGFloat
}
struct HaloShapesKey: PreferenceKey {
    static let defaultValue: [HaloShape] = []
    static func reduce(value: inout [HaloShape], nextValue: () -> [HaloShape]) { value.append(contentsOf: nextValue()) }
}

/// 패널 뒤 흐림: 제어 센터처럼 유리 칸들의 둘레와 사이로 보이는 뒤 화면을 살짝 흐린다. 색은 입히지 않는다.
/// (화면 기록 실측: 제어 센터는 칸 둘레 약 10pt 안쪽의 뒤 화면을 흐리고, 밝기는 거의 그대로 둔다. 칸 속 유리는 그 흐린 화면을 비춘다.)
/// NSVisualEffectView에서 흐림 층(backdrop)만 남기고 색 층(fill, tone, 바탕화면 색)과 채도 올림을 끈다.
/// 시스템 구조가 달라 색 층을 끄지 못하면 어두운 얼룩이 되므로, 그때는 아예 보이지 않게 한다.
final class PanelHalo: NSVisualEffectView {
    static let space = "lhPanelHalo"
    let radius: Double                   // 흐림 반경
    let saturation: Double?              // 채도 (nil 이면 그대로)
    let expand: CGFloat                  // 칸 둘레로 넓히는 폭
    let feather: CGFloat                 // 가장자리가 사라지는 폭
    let dim: CGFloat                     // 어두운 테마에서 흐린 자리를 덮는 검은 막 (0 이면 없음)
    private(set) var usable = false
    private var shapes: [HaloShape] = []
    private var origin: CGPoint = .zero  // 패널 내용의 왼쪽 위 (창 안, 위에서부터)
    private var topFade: CGFloat = 8     // 창 위 끝 여백: 흐림이 창 끝에서 잘려 보이지 않게 이 폭 안에서 사라진다
    private var maskedFor: (CGSize, [HaloShape], CGPoint)?
    private static let ci = CIContext()

    /// 칸 둘레의 흐림: 반경 6, 채도 그대로, 칸 밖 8pt까지 흐리고 10pt에 걸쳐 사라진다.
    /// 칸 속 채도: 칸 모양 그대로, 같은 반경으로 흐리고 채도를 1.8배 (제어 센터는 파란 바탕 위 칸만 더 선명하고 칸 사이는 그대로다).
    init(radius: Double, saturation: Double?, expand: CGFloat, feather: CGFloat, dim: CGFloat = 0) {
        self.radius = radius; self.saturation = saturation; self.expand = expand; self.feather = feather; self.dim = dim
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        alphaValue = 0
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() { super.layout(); strip(); updateMask() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); strip() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); strip() }
    // 오래 쉬었다가 창이 다시 보이면 시스템이 이 재질의 층을 새로 꾸민다: 그때 끈 색 층이 되살아나 칸 둘레가
    // 불투명한 재질 색으로 한 번 비쳤다. 층을 새로 꾸밀 때마다 바로 다시 끈다.
    override func updateLayer() { super.updateLayer(); strip() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); strip() }

    /// 색 층이 지금 다 꺼져 있는지 (시스템이 층을 새로 만들어 되살아난 색 층이 있으면 false)
    var stripped: Bool {
        guard let root = layer else { return false }
        var clean = true
        func walk(_ l: CALayer) {
            switch l.name ?? "" {
            case "tone", "desktop tint", "Chameleon": if !l.isHidden { clean = false }
            case "fill":
                // 어두운 테마의 칸 둘레는 일부러 옅은 검은 막(dim)으로 남긴다: 그 색 그대로일 때만 깨끗하다
                if !l.isHidden {
                    let ours = dim > 0 && l.compositingFilter == nil && l.backgroundColor == NSColor.black.withAlphaComponent(dim).cgColor
                    if !ours { clean = false }
                }
            default: break
            }
            if String(describing: type(of: l)) == "CAChameleonLayer" && !l.isHidden { clean = false }
            l.sublayers?.forEach(walk)
        }
        walk(root)
        return clean
    }

    func set(shapes: [HaloShape], origin: CGPoint, topFade: CGFloat) {
        self.shapes = shapes; self.origin = origin; self.topFade = topFade
        updateMask()
    }

    /// 색 층을 끄고 흐림만 남긴다
    func strip() {
        guard let root = layer else { usable = false; return }
        var hidFill = false, blurred = false
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let dimColor = NSColor.black.withAlphaComponent(dim).cgColor
        // 이미 원하는 상태면 아무것도 건드리지 않는다: 필터를 바꿔 끼우면 시스템이 흐림을 조각조각 새로 그리는 동안
        // 몇 화면 동안 일부 조각이 걸러지지 않은 채 비쳐, 칸 위에 모서리가 각진 얼룩이 나타났다 사라졌다 (60fps 녹화로 확인).
        // 바꿀 때도 암묵 애니메이션 없이 한 번에.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        func walk(_ l: CALayer) {
            switch l.name ?? "" {
            case "fill", "tone", "desktop tint", "Chameleon":
                // 재질의 색 대신 옅은 검은 막만 (제어 센터는 칸 둘레를 약 10% 어둡게 한다: 밝은 바탕 218 → 194)
                if l.name == "fill" && dim > 0 && dark {
                    if l.isHidden { l.isHidden = false }
                    if l.backgroundColor != dimColor { l.backgroundColor = dimColor }
                    if l.compositingFilter != nil { l.compositingFilter = nil }
                } else if !l.isHidden {
                    l.isHidden = true
                }
                if l.name == "fill" { hidFill = true }
            case "backdrop":
                // 필터는 복사본을 고쳐 바꿔 끼운다 (원래 필터를 그 자리에서 고치면 화면에 반영되지 않는다: 실측).
                // 값이 이미 같으면 바꿔 끼우지 않는다.
                if let current = l.filters {
                    var f = current, changed = false
                    if saturation == nil && f.contains(where: { "\($0)" == "colorSaturate" }) {
                        f.removeAll { "\($0)" == "colorSaturate" }; changed = true
                    }
                    for (i, x) in f.enumerated() {
                        switch "\(x)" {
                        case "gaussianBlur":
                            blurred = true
                            if ((x as AnyObject).value(forKey: "inputRadius") as? NSNumber)?.doubleValue != radius {
                                let c = (x as AnyObject).copy() as AnyObject
                                c.setValue(radius, forKey: "inputRadius")
                                f[i] = c; changed = true
                            }
                        case "colorSaturate":
                            if let sat = saturation, ((x as AnyObject).value(forKey: "inputAmount") as? NSNumber)?.doubleValue != sat {
                                let c = (x as AnyObject).copy() as AnyObject
                                c.setValue(sat, forKey: "inputAmount")
                                f[i] = c; changed = true
                            }
                        default: break
                        }
                    }
                    if changed { l.filters = f }
                }
            default: break
            }
            if String(describing: type(of: l)) == "CAChameleonLayer" && !l.isHidden { l.isHidden = true }
            l.sublayers?.forEach(walk)
        }
        walk(root)
        CATransaction.commit()
        usable = hidFill && blurred
        if !usable { alphaValue = 0 }
    }

    /// 칸들을 넓히고 가장자리를 흐린 모양으로 가린다 (창 위 끝으로는 사라지게)
    private func updateMask() {
        let size = bounds.size
        guard size.width > 1, size.height > 1, !shapes.isEmpty else { return }
        if let m = maskedFor, m.0 == size, m.1 == shapes, m.2 == origin { return }
        maskedFor = (size, shapes, origin)
        let scale = window?.backingScaleFactor ?? 2
        let W = Int(size.width * scale), H = Int(size.height * scale)
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        ctx.setFillColor(gray: 1, alpha: 1)
        let e = expand
        for s in shapes where s.rect.width > 1 && s.rect.height > 1 {
            let r = s.rect.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: -e, dy: -e)
            let cg = CGRect(x: r.minX * scale, y: (size.height - r.maxY) * scale, width: r.width * scale, height: r.height * scale)
            let rad = min((s.radius + e) * scale, min(cg.width, cg.height) / 2)
            ctx.addPath(CGPath(roundedRect: cg, cornerWidth: rad, cornerHeight: rad, transform: nil))
        }
        ctx.fillPath()
        guard let base = ctx.makeImage() else { return }
        let extent = CGRect(x: 0, y: 0, width: W, height: H)
        var img = CIImage(cgImage: base).clampedToExtent()
            .applyingGaussianBlur(sigma: Double(feather * scale / 2)).cropped(to: extent)
        if let ramp = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: CGFloat(H)), "inputColor0": CIColor.black,
            "inputPoint1": CIVector(x: 0, y: CGFloat(H) - max(1, topFade * scale)), "inputColor1": CIColor.white,
        ])?.outputImage?.cropped(to: extent) {
            img = img.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: ramp])
        }
        img = img.applyingFilter("CIMaskToAlpha")
        guard let out = PanelHalo.ci.createCGImage(img, from: extent) else { return }
        maskImage = NSImage(cgImage: out, size: size)
    }
}
