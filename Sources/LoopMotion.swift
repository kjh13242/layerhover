// 미리 정해진 반복 움직임을 Core Animation 에 맡긴다.
//
// 환영 창의 가장자리 그림과 설정 창의 속도 미리보기는 매 장면을 SwiftUI 로 다시 그렸다(TimelineView).
// 장면마다 앱의 메인 스레드가 일해야 해서, CPU를 아끼려고 초당 20장, 30장으로 낮춰 두었다
// (환영 창이 떠 있는 동안 CPU 3~4%, 2026-11-26 실측). 그래서 120Hz 화면에서는 다른 움직임보다 거칠게 보였다.
// 여기서는 움직이는 조각을 레이어로 한 번 올려 두고, 한 바퀴 동안의 자리, 투명도를 촘촘한 키프레임(초당 240개)으로 넘긴다.
// 그 뒤로는 시스템이 화면 주기대로 움직이고 앱은 할 일이 없다. 늘 그대로인 부분은 지금처럼 SwiftUI 가 그린다.

import AppKit
import SwiftUI

/// 화면 확인 모드에서만: 움직이는 그림을 한 바퀴 안의 정한 시각(초)에 세워 본다.
/// LAYERHOVER_DEMO_STILL=초 → SwiftUI 로 그린 정지 화면, LAYERHOVER_DEMO_FREEZE=초 → Core Animation 을 그 시각에 멈춘 화면.
/// 두 화면을 찍어 비교하면 움직임을 옮기면서 모양이 달라지지 않았는지 볼 수 있다.
enum DemoClock {
    private static func seconds(_ key: String) -> Double? {
        uiPreview ? ProcessInfo.processInfo.environment[key].flatMap(Double.init) : nil
    }
    static let still = seconds("LAYERHOVER_DEMO_STILL")
    static let freeze = seconds("LAYERHOVER_DEMO_FREEZE")
}

/// 반복 움직임을 그리는 레이어 뷰의 바탕. 위-왼쪽이 원점이고(SwiftUI 와 같다), 누르기는 아래로 흘려보낸다.
class LoopLayerView: NSView {
    /// 움직이는 조각을 담는 판. 둥근 모서리 밖은 잘라 낸다.
    let stage = CALayer()
    private var builtFor: (size: CGSize, scale: CGFloat)?

    static let noActions: [String: CAAction] = [
        "position": NSNull(), "bounds": NSNull(), "frame": NSNull(), "opacity": NSNull(), "contents": NSNull(),
        "backgroundColor": NSNull(), "path": NSNull(), "fillColor": NSNull(), "strokeColor": NSNull(), "hidden": NSNull(),
    ]
    /// 한 바퀴를 몇 조각으로 나눠 넘길지 (화면 주기 120Hz의 두 배라 그 사이는 시스템이 곧게 이어도 티가 나지 않는다)
    static let samplesPerSecond = 240.0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        stage.masksToBounds = true
        stage.cornerCurve = .continuous
        stage.actions = Self.noActions
        layer?.addSublayer(stage)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); rebuildIfNeeded() }
    override func layout() { super.layout(); rebuildIfNeeded() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); setNeedsRebuild() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); setNeedsRebuild() }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        applyColors()
        CATransaction.commit()
    }

    func setNeedsRebuild() { builtFor = nil; rebuildIfNeeded() }

    private func rebuildIfNeeded() {
        guard let window, bounds.width > 0, bounds.height > 0 else { return }
        let scale = window.backingScaleFactor
        if let b = builtFor, b.size == bounds.size, b.scale == scale { return }
        builtFor = (bounds.size, scale)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.frame = bounds
        build(size: bounds.size, scale: scale)
        applyColors()
        CATransaction.commit()
    }

    /// 조각을 놓고 움직임을 단다 (크기, 배율이 바뀔 때마다 다시)
    func build(size: CGSize, scale: CGFloat) {}
    /// 겉모습(밝은, 어두운)에 맞춰 색을 칠한다
    func applyColors() {}

    /// 지금 겉모습으로 풀어 낸 색
    func resolved(_ color: NSColor) -> CGColor {
        var c = color.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance { c = color.cgColor }
        return c
    }

    /// SwiftUI 로 그린 조각을 이미지로 한 번 뜬다 (정지 화면과 같은 모양을 그대로 쓰려고)
    func snapshot<V: View>(_ view: V, scale: CGFloat) -> (image: CGImage, size: CGSize)? {
        let r = ImageRenderer(content: view)
        r.scale = scale
        r.isOpaque = false
        guard let image = r.cgImage else { return nil }
        return (image, CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale))
    }

    func place(_ layer: CALayer, _ shot: (image: CGImage, size: CGSize), scale: CGFloat) {
        layer.contents = shot.image
        layer.contentsScale = scale
        layer.contentsGravity = .resize
        layer.bounds = CGRect(origin: .zero, size: shot.size)
    }

    /// 한 바퀴(period 초)를 고르게 나눈 시각마다 value(t초)를 뽑는다. 처음(0)과 끝(period)을 모두 넣는다.
    static func samples(period: Double, _ value: (Double) -> Any) -> [Any] {
        let n = max(2, Int((period * samplesPerSecond).rounded()))
        return (0...n).map { value(period * Double($0) / Double(n)) }
    }

    /// layer 의 keyPath 를 한 바퀴(period 초) 동안 value(t초) 대로 되풀이해 움직인다.
    /// 시작 자리는 예전 TimelineView 와 같은 기준(기준 날짜부터 흐른 시간을 한 바퀴로 나눈 나머지)이라, 창을 다시 그려도 이어진다.
    func loop(_ layer: CALayer, _ keyPath: String, period: Double, _ value: (Double) -> Any) {
        let values = Self.samples(period: period, value)
        let n = values.count - 1
        let a = CAKeyframeAnimation(keyPath: keyPath)
        a.values = values
        a.keyTimes = (0...n).map { NSNumber(value: Double($0) / Double(n)) }
        a.calculationMode = .linear
        a.duration = period
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        let start: Double
        if let f = DemoClock.freeze {
            stage.speed = 0                      // 화면 확인: 시간을 세워 그 시각의 모습으로 둔다
            start = f.truncatingRemainder(dividingBy: period)
        } else {
            start = Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period)
        }
        a.timeOffset = start
        layer.setValue(value(start), forKeyPath: keyPath)       // 움직임이 빠졌을 때 보일 자리
        layer.add(a, forKey: keyPath)
    }
}

// MARK: - 환영 창 그림

/// 환영 창 그림(EdgeDemo)의 움직이는 조각: 레이어 패널 → 끝선 → 포인터 순서로 겹친다.
struct EdgeDemoMotion: NSViewRepresentable {
    func makeNSView(context: Context) -> EdgeDemoLayerView { EdgeDemoLayerView() }
    func updateNSView(_ nsView: EdgeDemoLayerView, context: Context) {}
}

final class EdgeDemoLayerView: LoopLayerView {
    private let panel = CALayer(), glow = CALayer(), pointer = CALayer()
    /// 포인터의 테두리, 그림자가 잘리지 않게 그림 둘레에 남기는 폭
    private static let pad: CGFloat = 6

    override init(frame: NSRect) {
        super.init(frame: frame)
        stage.cornerRadius = 12
        for l in [panel, glow, pointer] { l.actions = Self.noActions; stage.addSublayer(l) }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func build(size: CGSize, scale: CGFloat) {
        let period = EdgeDemo.period
        if let shot = snapshot(EdgeDemo.layersPanel, scale: scale) {
            place(panel, shot, scale: scale)
            let s = shot.size
            loop(panel, "position", period: period) { t in
                NSValue(point: CGPoint(x: EdgeDemo.pose(t / period).panelX + s.width / 2, y: 12 + s.height / 2))
            }
        }
        glow.frame = CGRect(x: 0, y: 0, width: 2, height: 156)
        loop(glow, "opacity", period: period) { t in NSNumber(value: EdgeDemo.pose(t / period).glow) }
        let pad = Self.pad
        if let shot = snapshot(EdgeDemo.pointer.padding(pad), scale: scale) {
            place(pointer, shot, scale: scale)
            let s = shot.size
            loop(pointer, "position", period: period) { t in
                let p = EdgeDemo.pose(t / period).pointer
                return NSValue(point: CGPoint(x: p.x - pad + s.width / 2, y: p.y - pad + s.height / 2))
            }
        }
    }

    override func applyColors() { glow.backgroundColor = resolved(NSColor(LH.accent)) }
}

// MARK: - 설정 창 속도 미리보기

/// 속도 미리보기(SpeedPreview)의 움직이는 조각: 끝선 → 레이어 패널 → 커서 순서로 겹친다.
struct SpeedPreviewMotion: NSViewRepresentable {
    let timing: SpeedPreview.Timing
    func makeNSView(context: Context) -> SpeedPreviewLayerView {
        let v = SpeedPreviewLayerView()
        v.timing = timing
        return v
    }
    func updateNSView(_ nsView: SpeedPreviewLayerView, context: Context) { nsView.timing = timing }
}

final class SpeedPreviewLayerView: LoopLayerView {
    /// 고른 속도가 바뀌면 한 바퀴의 짜임이 달라지므로 움직임을 다시 단다
    var timing = SpeedPreview.Timing(reveal: nil, collapse: nil) { didSet { if timing != oldValue { setNeedsRebuild() } } }
    private let glow = CALayer(), panel = CALayer(), panelFill = CALayer(), cursor = CAShapeLayer()
    private let rows = (0..<4).map { _ in CALayer() }

    override init(frame: NSRect) {
        super.init(frame: frame)
        stage.cornerRadius = 8
        panel.addSublayer(panelFill)
        rows.forEach { panel.addSublayer($0) }
        for l in [glow, panel, panelFill, cursor] + rows { l.actions = Self.noActions }
        for l in [glow, panel, cursor] { stage.addSublayer(l) }
        cursor.lineWidth = 0.8
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func build(size: CGSize, scale: CGFloat) {
        let m = timing, period = m.total
        glow.frame = SpeedPreview.glowRect(size)
        loop(glow, "opacity", period: period) { t in
            let p = SpeedPreview.pose(t, m)
            return NSNumber(value: p.px < 0.01 && p.open < 1 ? 1 : 0)
        }
        // 패널은 다 나온 모양으로 한 번 짜 두고 통째로 옮긴다. 아직 하나도 안 나왔을 때는 숨긴다.
        let full = CGRect(origin: .zero, size: SpeedPreview.panelRect(size, open: 1).size)
        panel.bounds = full
        panelFill.frame = full
        panelFill.cornerRadius = 5
        panelFill.cornerCurve = .continuous
        for (i, r) in rows.enumerated() {
            r.frame = SpeedPreview.rowRect(i, in: full)
            r.cornerRadius = 1.5
            r.cornerCurve = .continuous
        }
        loop(panel, "position", period: period) { t in
            let r = SpeedPreview.panelRect(size, open: SpeedPreview.pose(t, m).open)
            return NSValue(point: CGPoint(x: r.midX, y: r.midY))
        }
        loop(panel, "opacity", period: period) { t in NSNumber(value: SpeedPreview.pose(t, m).open > 0 ? 1 : 0) }
        // 커서
        cursor.path = SpeedPreview.arrow(at: .zero).cgPath
        cursor.bounds = CGRect(x: 0, y: 0, width: 8, height: 11)
        cursor.contentsScale = scale
        loop(cursor, "position", period: period) { t in
            let o = SpeedPreview.cursorOrigin(size, px: SpeedPreview.pose(t, m).px)
            return NSValue(point: CGPoint(x: o.x + 4, y: o.y + 5.5))
        }
    }

    override func applyColors() {
        glow.backgroundColor = resolved(NSColor(LH.accent.opacity(0.7)))
        panelFill.backgroundColor = resolved(NSColor(Color.primary.opacity(0.16)))
        rows.forEach { $0.backgroundColor = resolved(NSColor(Color.primary.opacity(0.28))) }
        cursor.fillColor = resolved(NSColor(Color.primary))
        cursor.strokeColor = resolved(.windowBackgroundColor)
    }
}
