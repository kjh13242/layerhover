// 페이지를 옮길 때 왼쪽 패널이 잠깐 펼쳐졌다 접히는 모습을 가린다.
// 펼치기 직전의 Figma 화면을 찍어 그 위에 덮어 두고, 이동이 끝나면 걷어 낸다.
// macOS 14 이상 + 화면 기록 권한이 있을 때만 동작하고, 없으면 그냥 지금처럼 보인다.

import AppKit
import ScreenCaptureKit

enum PanelCover {
    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }
    static func requestPermission() { _ = CGRequestScreenCaptureAccess() }

    private static var panel: NSPanel?
    private(set) static var generation = 0   // 덮개를 띄울 때마다 올린다. 오래된 "걷기" 예약이 새 덮개를 걷지 않게.
    static let maxLifetime: TimeInterval = 2.5   // 무슨 일이 있어도 이 시간이 지나면 걷는다
    private static var cachedWindow: (id: CGWindowID, at: TimeInterval)?
    private static var limitAt: TimeInterval = 0   // 안전장치가 덮개를 걷는 시각 (extendLifetime 으로 늦출 수 있다)
    private static var request = 0          // 찍기를 부탁할 때마다 올린다. cancel() 하면 찍던 사진은 쓰지 않는다
    private static var capturing = false    // 찍는 중. 돌아오지 않는 찍기가 있으면 다음 이동은 기다리지 않고 덮개 없이 한다
    private static var fading: NSPanel?     // 걷히는(흐려지는) 중인 창

    /// 지금 덮개를 띄울 수 있는가: macOS 14 이상, 화면 기록 권한이 있고, 앞서 부탁한 찍기가 끝났을 때.
    /// 못 띄우면 엔진은 덮개 없이 바로 옮긴다 (옮기지 못하면 그 이유를 페이지 찾기 창에 보여 줄 수 있게).
    static var canCover: Bool {
        guard #available(macOS 14.0, *) else { return false }
        return hasPermission && !capturing
    }

    /// rect(손쉬운 사용 좌표, 위-왼쪽 원점) 부분의 Figma 창을 찍어 덮개를 띄운 뒤 done(덮개 번호)을 부른다.
    /// window: 그 화면이 들어 있는 Figma 창의 자리 (창이 겹쳐 있어도 이 창을 찍는다).
    /// 찍지 못하면 덮개 없이 바로 done(nil). cancel() 한 뒤에는 done을 부르지 않는다.
    static func show(over rect: CGRect, window: CGRect?, then done: @escaping (Int?) -> Void) {
        guard #available(macOS 14.0, *), canCover else { done(nil); return }
        request += 1
        let mine = request
        // 화면 정보(NSScreen)는 주 스레드에서 읽어 넘긴다
        let scale = NSScreen.screens.first { $0.frame.intersects(cocoaRect(fromAX: rect)) }?.backingScaleFactor ?? 2
        capturing = true
        Task {
            let t0 = Date()
            let image = await capture(rect, window: window, scale: scale)
            await MainActor.run {
                capturing = false
                log("panel cover captured=\(image != nil) in \(Int(Date().timeIntervalSince(t0) * 1000))ms")
                guard request == mine else { log("panel cover dropped: move cancelled"); return }
                guard let image else { done(nil); return }
                present(image, rect)
                let gen = generation
                // 이동은 패널을 펼치고 기다리는 동안 메인 스레드를 잡고 있어서, 덮개가 화면에 실제로 올라오기 전에
                // 시작하면 패널이 한 장면 먼저 보인다. 창 서버가 덮개를 화면에 올렸다고 알려 줄 때까지 기다린 뒤
                // 한 장면(1/60초)을 더 두고 시작한다. 최대 0.2초.
                waitUntilOnScreen(started: ProcessInfo.processInfo.systemUptime) {
                    if request == mine { done(gen) } else { hide(after: 0, token: gen) }
                }
            }
        }
    }

    /// 찍는 중인 덮개를 버린다: 사진이 늦게 와도 띄우지 않고 done 도 부르지 않는다.
    static func cancel() { request += 1 }

    /// token 덮개가 아직 떠 있는가 (걷혔거나 새 덮개로 바뀌었으면 false).
    static func isUp(_ token: Int) -> Bool { token == generation && panel != nil }

    /// token 덮개의 안전장치 시간을 지금부터 seconds 뒤로 늦춘다 (느린 방식으로 옮기는 동안 덮어 둔다).
    static func extendLifetime(to seconds: TimeInterval, token: Int) {
        guard isUp(token) else { return }
        limitAt = max(limitAt, ProcessInfo.processInfo.systemUptime + seconds)
    }

    private static func waitUntilOnScreen(started: TimeInterval, then done: @escaping () -> Void) {
        let onScreen: Bool = {
            guard let p = panel,
                  let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(p.windowNumber)) as? [[String: Any]],
                  let w = info.first else { return false }
            return (w[kCGWindowIsOnscreen as String] as? Bool) == true && ((w[kCGWindowAlpha as String] as? Double) ?? 0) > 0.99
        }()
        if onScreen || ProcessInfo.processInfo.systemUptime - started > 0.2 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.017) { done() }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { waitUntilOnScreen(started: started, then: done) }
        }
    }

    /// 덮개를 걷는다. Figma가 접고 새 페이지를 그릴 시간을 조금 준 뒤 서서히 걷는다.
    /// token: 걷을 덮개 번호 (없으면 지금 떠 있는 덮개). 그사이 새 덮개가 올라왔으면 걷지 않는다.
    static func hide(after delay: TimeInterval = 0.12, token: Int? = nil) {
        let mine = token ?? generation
        guard let p = panel, mine == generation else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard panel === p, mine == generation else { return }
            fading = p
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.15
                p.animator().alphaValue = 0
            }, completionHandler: {
                if fading === p { fading = nil }
                guard mine == generation else { return }   // 걷히는 사이 새 덮개가 올라왔다 (present 가 새 창을 만들었다)
                p.orderOut(nil)
                if panel === p { panel = nil }
            })
        }
    }

    /// 찍을 창을 고른다 (자리만으로 판단해서 시험할 수 있다). frames 안의 순서를 돌려준다.
    /// 창이 겹쳐 있으면 rect와 겹치는 가장 큰 창이 뒤에 있는 다른 파일일 수 있어서, 엔진이 읽은 창 자리(window)와
    /// 2pt 안으로 맞는 창을 먼저 찾는다. 없으면 rect를 품은 가장 작은 창, 그래도 없으면 rect와 겹치는 가장 큰 창.
    static func pickWindow(_ frames: [CGRect], rect: CGRect, window: CGRect?) -> Int? {
        let touching = frames.indices.filter { frames[$0].intersects(rect) }
        func area(_ i: Int) -> CGFloat { frames[i].width * frames[i].height }
        if let f = window, let i = touching.first(where: { sameFrame(frames[$0], f) }) { return i }
        if let i = touching.filter({ frames[$0].contains(rect) }).min(by: { area($0) < area($1) }) { return i }
        return touching.max { area($0) < area($1) }
    }

    static func sameFrame(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 2 && abs(a.minY - b.minY) <= 2 && abs(a.width - b.width) <= 2 && abs(a.height - b.height) <= 2
    }

    @available(macOS 14.0, *)
    private static func capture(_ rect: CGRect, window: CGRect?, scale: CGFloat) async -> CGImage? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            let windows = content.windows.filter {
                $0.owningApplication?.bundleIdentifier == figmaBundleID && $0.windowLayer == 0
            }
            guard let i = pickWindow(windows.map(\.frame), rect: rect, window: window) else { return nil }
            let w = windows[i]
            let filter = SCContentFilter(desktopIndependentWindow: w)
            let config = SCStreamConfiguration()
            config.width = Int(w.frame.width * scale)
            config.height = Int(w.frame.height * scale)
            config.showsCursor = false
            config.ignoreShadowsSingleWindow = true
            let full = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            // 창 전체 사진에서 rect 부분만 잘라 낸다
            let local = CGRect(x: (rect.minX - w.frame.minX) * scale, y: (rect.minY - w.frame.minY) * scale,
                               width: rect.width * scale, height: rect.height * scale)
            return full.cropping(to: local)
        } catch {
            log("panel cover capture failed: \(error.localizedDescription)")
            return nil
        }
    }

    private static func present(_ image: CGImage, _ rect: CGRect) {
        // 걷히는 중인 창을 다시 쓰면 그 걷기가 새 사진 위에서 끝날 수 있다. 그때는 치우고 새 창을 만든다.
        if let old = panel, fading === old { old.orderOut(nil); panel = nil }
        let p = panel ?? {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.level = .floating
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
            p.isReleasedWhenClosed = false
            return p
        }()
        panel = p
        // 창 위치, 크기를 먼저 정하고, 사진은 층(layer)에 바로 넣는다. 이미지 뷰를 쓰면 처음 한 장면이
        // 몇 px 어긋나게 그려졌다.
        p.setFrame(cocoaRect(fromAX: rect), display: false)
        let view = NSView(frame: NSRect(origin: .zero, size: rect.size))
        view.wantsLayer = true
        view.layer?.contents = image
        view.layer?.contentsGravity = .resize
        view.layer?.contentsScale = CGFloat(image.width) / max(rect.width, 1)
        view.autoresizingMask = [.width, .height]
        p.contentView = view
        p.alphaValue = 1
        CATransaction.flush()
        p.orderFrontRegardless()
        // 안전장치: 이동이 중간에 끊기더라도 이전 화면 사진이 계속 떠 있지 않게 한다.
        generation += 1
        let mine = generation
        limitAt = ProcessInfo.processInfo.systemUptime + maxLifetime
        DispatchQueue.main.asyncAfter(deadline: .now() + maxLifetime) { checkLimit(mine) }
        log("panel cover shown")
    }

    /// 안전장치 시각이 되면 걷는다. 그사이 늦췄으면(extendLifetime) 그때 다시 본다.
    private static func checkLimit(_ mine: Int) {
        guard isUp(mine) else { return }
        let left = limitAt - ProcessInfo.processInfo.systemUptime
        if left > 0.01 { DispatchQueue.main.asyncAfter(deadline: .now() + left) { checkLimit(mine) }; return }
        log("panel cover removed by time limit")
        hide(after: 0, token: mine)
    }
}
