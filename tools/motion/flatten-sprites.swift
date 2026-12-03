// 소개 페이지 아이콘 띠(docs/assets/marks-svg/*.svg)의 cut 을 경로 빼기로 미리 계산해 둔다.
//
//   swift tools/motion/flatten-sprites.swift docs/assets/marks-svg [출력 폴더]
//   (web-sprites.mjs 가 띠를 쓴 뒤 스스로 부른다. 출력 폴더를 주지 않으면 그 자리에서 바꾼다.)
//
// 왜: web-sprites.mjs 는 cut 을 SVG <mask> 로 적는다. 그런데
//   - 사파리(WebKit)는 그림 안의 <mask> 를 낮은 해상도로 그려서, 크게 띄운 아이콘의 틈(잎맥, 꽃잎 사이)이 흐릿하고 계단지게 보이고,
//   - 장면이 넘어갈 때마다 마스크를 새로 계산해서, 아이콘 판이 화면에 있는 동안 GPU 프로세스가 내내 바쁘다.
//   모양 = (ink 합) − (cut 합) + front, 그 위에 fade 를 미리 계산해 두면 그릴 때 마스크가 필요 없다.
// 덤으로 직선이 이어진 구간은 0.01pt 안에서 점을 줄인다 (18pt 칸에서 0.01pt 는 어느 크기로 키워도 보이지 않는다).
// macOS 14 이상의 CoreGraphics 경로 연산(union, subtracting)을 쓴다.
import Foundation
import CoreGraphics

let EPS: CGFloat = 0.01

final class Node {
    let name: String; var attrs: [String: String]; var kids: [Node] = []
    init(_ n: String, _ a: [String: String]) { name = n; attrs = a }
}
final class Reader: NSObject, XMLParserDelegate {
    var stack: [Node] = [Node("#root", [:])]
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        let n = Node(e, a); stack.last!.kids.append(n); stack.append(n)
    }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) { stack.removeLast() }
}
struct Fail: Error { let why: String }

// ── SVG 도형 → CGPath ─────────────────────────────────────────────────────────────
func num(_ a: [String: String], _ k: String, _ d: CGFloat = 0) -> CGFloat { a[k].flatMap { Double($0) }.map { CGFloat($0) } ?? d }

/// M L H V C S Q T Z (절대, 상대). 호(A)는 lib.js 가 쓰지 않는다.
func pathData(_ d: String) throws -> CGMutablePath {
    var toks: [String] = [], cur = ""
    func end() { if !cur.isEmpty { toks.append(cur); cur = "" } }
    for ch in d {
        if ch.isLetter && ch != "e" && ch != "E" { end(); toks.append(String(ch)) }
        else if ch == " " || ch == "," || ch == "\n" || ch == "\t" { end() }
        else if ch == "-" && !cur.isEmpty && cur.last != "e" && cur.last != "E" { end(); cur = "-" }
        else if ch == "." && cur.contains(".") && !cur.contains("e") { end(); cur = "." }
        else { cur.append(ch) }
    }
    end()
    let p = CGMutablePath()
    var i = 0, cmd = "", pt = CGPoint.zero, start = CGPoint.zero, lastCtl: CGPoint? = nil, lastCmd = ""
    func n() throws -> CGFloat { guard i < toks.count, let v = Double(toks[i]) else { throw Fail(why: "경로 숫자를 읽지 못함: \(d.prefix(60))") }; i += 1; return CGFloat(v) }
    func xy(_ rel: Bool) throws -> CGPoint { let x = try n(), y = try n(); return rel ? CGPoint(x: pt.x + x, y: pt.y + y) : CGPoint(x: x, y: y) }
    while i < toks.count {
        if toks[i].first!.isLetter { cmd = toks[i]; i += 1 }
        let rel = cmd == cmd.lowercased(), c = cmd.uppercased()
        switch c {
        case "M":
            pt = try xy(rel); start = pt; p.move(to: pt)
            cmd = rel ? "l" : "L"   // M 뒤에 이어지는 좌표는 L
            lastCtl = nil
        case "L": pt = try xy(rel); p.addLine(to: pt); lastCtl = nil
        case "H": let x = try n(); pt = CGPoint(x: rel ? pt.x + x : x, y: pt.y); p.addLine(to: pt); lastCtl = nil
        case "V": let y = try n(); pt = CGPoint(x: pt.x, y: rel ? pt.y + y : y); p.addLine(to: pt); lastCtl = nil
        case "C":
            let c1 = try xy(rel), c2 = try xy(rel), e = try xy(rel)
            p.addCurve(to: e, control1: c1, control2: c2); pt = e; lastCtl = c2
        case "S":
            let c1 = (lastCmd == "C" || lastCmd == "S") ? CGPoint(x: 2 * pt.x - (lastCtl?.x ?? pt.x), y: 2 * pt.y - (lastCtl?.y ?? pt.y)) : pt
            let c2 = try xy(rel), e = try xy(rel)
            p.addCurve(to: e, control1: c1, control2: c2); pt = e; lastCtl = c2
        case "Q":
            let q = try xy(rel), e = try xy(rel)
            p.addQuadCurve(to: e, control: q); pt = e; lastCtl = q
        case "T":
            let q = (lastCmd == "Q" || lastCmd == "T") ? CGPoint(x: 2 * pt.x - (lastCtl?.x ?? pt.x), y: 2 * pt.y - (lastCtl?.y ?? pt.y)) : pt
            let e = try xy(rel)
            p.addQuadCurve(to: e, control: q); pt = e; lastCtl = q
        case "Z": p.closeSubpath(); pt = start; lastCtl = nil
        default: throw Fail(why: "지원하지 않는 경로 명령 \(cmd)")
        }
        lastCmd = c
    }
    return p
}
func points(_ s: String) -> [CGPoint] {
    let v = s.split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Double($0) }.map { CGFloat($0) }
    return stride(from: 0, to: v.count - 1, by: 2).map { CGPoint(x: v[$0], y: v[$0 + 1]) }
}
func outline(_ n: Node) throws -> CGPath {
    let a = n.attrs, p = CGMutablePath()
    switch n.name {
    case "path": return try pathData(a["d"] ?? "")
    case "circle": let r = num(a, "r"); p.addEllipse(in: CGRect(x: num(a, "cx") - r, y: num(a, "cy") - r, width: 2 * r, height: 2 * r))
    case "ellipse": let rx = num(a, "rx"), ry = num(a, "ry"); p.addEllipse(in: CGRect(x: num(a, "cx") - rx, y: num(a, "cy") - ry, width: 2 * rx, height: 2 * ry))
    case "rect":
        let r = CGRect(x: num(a, "x"), y: num(a, "y"), width: num(a, "width"), height: num(a, "height"))
        var rx = a["rx"] != nil ? num(a, "rx") : num(a, "ry"), ry = a["ry"] != nil ? num(a, "ry") : rx
        rx = min(rx, r.width / 2); ry = min(ry, r.height / 2)
        if rx > 0 && ry > 0 { p.addRoundedRect(in: r, cornerWidth: rx, cornerHeight: ry) } else { p.addRect(r) }
    case "polygon", "polyline":
        let ps = points(a["points"] ?? ""); if let f = ps.first { p.move(to: f); ps.dropFirst().forEach { p.addLine(to: $0) }; if n.name == "polygon" { p.closeSubpath() } }
    case "line": p.move(to: CGPoint(x: num(a, "x1"), y: num(a, "y1"))); p.addLine(to: CGPoint(x: num(a, "x2"), y: num(a, "y2")))
    default: throw Fail(why: "지원하지 않는 도형 <\(n.name)>")
    }
    return p
}
/// 이 도형이 칠하는 영역 = 채움 ∪ 선의 외곽
let KNOWN: Set<String> = ["d", "fill", "stroke", "stroke-width", "stroke-linecap", "stroke-linejoin", "stroke-miterlimit",
                          "cx", "cy", "r", "rx", "ry", "x", "y", "width", "height", "points", "x1", "y1", "x2", "y2"]
func region(_ n: Node) throws -> CGPath {
    if let odd = n.attrs.keys.first(where: { !KNOWN.contains($0) }) { throw Fail(why: "cut 계산에 쓸 수 없는 속성 \(odd) (<\(n.name)>)") }
    let base = try outline(n), a = n.attrs
    var r: CGPath? = (a["fill"] ?? "#000") != "none" ? base : nil
    if let s = a["stroke"], s != "none" {
        let cap: CGLineCap = a["stroke-linecap"] == "round" ? .round : a["stroke-linecap"] == "square" ? .square : .butt
        let join: CGLineJoin = a["stroke-linejoin"] == "round" ? .round : a["stroke-linejoin"] == "bevel" ? .bevel : .miter
        let o = base.copy(strokingWithWidth: num(a, "stroke-width", 1), lineCap: cap, lineJoin: join, miterLimit: num(a, "stroke-miterlimit", 4))
        r = r.map { $0.union(o, using: .winding) } ?? o
    }
    return r ?? CGMutablePath()
}

// ── CGPath → 경로 문자열 (직선 구간은 점을 줄인다) ────────────────────────────────
func rdp(_ pts: [CGPoint]) -> [CGPoint] {
    guard pts.count > 2 else { return pts }
    var keep = [Bool](repeating: false, count: pts.count); keep[0] = true; keep[pts.count - 1] = true
    var stack = [(0, pts.count - 1)]
    while let (i, j) = stack.popLast() {
        let a = pts[i], b = pts[j], dx = b.x - a.x, dy = b.y - a.y, len = (dx * dx + dy * dy).squareRoot()
        var best: CGFloat = -1, at = -1
        for k in (i + 1)..<j {
            let p = pts[k]
            let dist = len < 1e-9 ? ((p.x - a.x) * (p.x - a.x) + (p.y - a.y) * (p.y - a.y)).squareRoot() : abs(dy * p.x - dx * p.y + b.x * a.y - b.y * a.x) / len
            if dist > best { best = dist; at = k }
        }
        if best > EPS { keep[at] = true; if at - i > 1 { stack.append((i, at)) }; if j - at > 1 { stack.append((at, j)) } }
    }
    return zip(pts, keep).filter { $0.1 }.map { $0.0 }
}
func fmt(_ v: CGFloat) -> String {
    var s = String(format: "%.2f", Double(v))
    while s.hasSuffix("0") { s.removeLast() }
    if s.hasSuffix(".") { s.removeLast() }
    return s == "-0" ? "0" : s
}
func pathString(_ p: CGPath) -> String {
    var out = "", run: [CGPoint] = [], cur = CGPoint.zero
    func flush() { if run.count > 1 { for q in rdp(run).dropFirst() { out += "L\(fmt(q.x)) \(fmt(q.y))" } }; run.removeAll() }
    p.applyWithBlock { e in
        let pt = e.pointee.points
        switch e.pointee.type {
        case .moveToPoint: flush(); out += "M\(fmt(pt[0].x)) \(fmt(pt[0].y))"; cur = pt[0]
        case .addLineToPoint: if run.isEmpty { run = [cur] }; run.append(pt[0]); cur = pt[0]
        case .addQuadCurveToPoint: flush(); out += "Q\(fmt(pt[0].x)) \(fmt(pt[0].y)) \(fmt(pt[1].x)) \(fmt(pt[1].y))"; cur = pt[1]
        case .addCurveToPoint: flush(); out += "C\(fmt(pt[0].x)) \(fmt(pt[0].y)) \(fmt(pt[1].x)) \(fmt(pt[1].y)) \(fmt(pt[2].x)) \(fmt(pt[2].y))"; cur = pt[2]
        case .closeSubpath: flush(); out += "Z"
        @unknown default: break
        }
    }
    flush()
    return out
}

// ── 다시 쓰기 ────────────────────────────────────────────────────────────────────
func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;") }
let ORDER = ["xmlns", "x", "y", "width", "height", "viewBox", "d", "fill", "fill-opacity", "stroke", "stroke-opacity", "stroke-width", "stroke-linecap", "stroke-linejoin"]
func tag(_ n: Node) -> String {
    let keys = n.attrs.keys.sorted { (ORDER.firstIndex(of: $0) ?? 99, $0) < (ORDER.firstIndex(of: $1) ?? 99, $1) }
    return "<\(n.name)" + keys.map { " \($0)=\"\(esc(n.attrs[$0]!))\"" }.joined()
}
func copy(_ n: Node) throws -> String {
    if n.name == "path", let d = n.attrs["d"] { n.attrs["d"] = pathString(try pathData(d)) }
    return n.kids.isEmpty ? tag(n) + "/>" : tag(n) + ">" + (try n.kids.map(copy).joined()) + "</\(n.name)>"
}

func flatten(_ src: URL, _ dst: URL) throws -> (Int, Int, Int) {
    let data = try Data(contentsOf: src), xp = XMLParser(data: data), rd = Reader(); xp.delegate = rd
    guard xp.parse(), let root = rd.stack.first?.kids.first, root.name == "svg" else { throw Fail(why: "SVG 를 읽지 못함") }
    var cuts: [String: CGPath] = [:]
    for defs in root.kids where defs.name == "defs" {
        for m in defs.kids {
            guard m.name == "mask", let id = m.attrs["id"], let first = m.kids.first, first.name == "rect", first.attrs["fill"] == "#fff" else { throw Fail(why: "web-sprites.mjs 가 쓰는 cut 마스크 모양이 아님") }
            var u: CGPath = CGMutablePath()
            for c in m.kids.dropFirst() {
                guard (c.attrs["fill"] ?? "#000") == "#000" || c.attrs["fill"] == "none" else { throw Fail(why: "cut 은 검정이어야 함") }
                u = u.union(try region(c), using: .winding)
            }
            cuts[id] = u
        }
    }
    var out = tag(root) + ">"
    for f in root.kids where f.name != "defs" {
        guard f.name == "svg" else { throw Fail(why: "장면은 <svg> 여야 함: <\(f.name)>") }
        out += tag(f) + ">"
        for k in f.kids {
            if k.name == "g", let m = k.attrs["mask"] {
                let id = String(m.dropFirst(5).dropLast(1))
                guard let cut = cuts[id], m.hasPrefix("url(#") else { throw Fail(why: "마스크 \(m) 없음") }
                var ink: CGPath = CGMutablePath()
                for c in k.kids { ink = ink.union(try region(c), using: .winding) }
                let shape = ink.subtracting(cut, using: .winding)
                if !shape.isEmpty { out += "<path d=\"\(pathString(shape))\" fill=\"#000\"/>" }
            } else if k.name == "g" {
                if k.attrs.isEmpty { out += try k.kids.map(copy).joined() } else { out += try copy(k) }
            } else { out += try copy(k) }
        }
        out += "</svg>"
    }
    out += "</svg>"
    try out.write(to: dst, atomically: true, encoding: .utf8)
    return (data.count, out.utf8.count, cuts.count)
}

let args = CommandLine.arguments
guard args.count >= 2 else { print("쓰는 법: swift tools/motion/flatten-sprites.swift <띠 폴더> [출력 폴더]"); exit(2) }
let inDir = URL(fileURLWithPath: args[1]), outDir = URL(fileURLWithPath: args.count > 2 ? args[2] : args[1])
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
let files = (try FileManager.default.contentsOfDirectory(atPath: inDir.path)).filter { $0.hasSuffix(".svg") }.sorted()
var before = 0, after = 0, failed = false
for f in files {
    do {
        let (a, b, n) = try flatten(inDir.appendingPathComponent(f), outDir.appendingPathComponent(f))
        before += a; after += b
        print(String(format: "%@  cut %3d장면  %5.0fKB → %4.0fKB", f.padding(toLength: 14, withPad: " ", startingAt: 0), n, Double(a) / 1024, Double(b) / 1024))
    } catch let e as Fail { print("\(f): \(e.why)"); failed = true }
}
print(String(format: "합계 %.0fKB → %.0fKB", Double(before) / 1024, Double(after) / 1024))
exit(failed ? 1 : 0)
