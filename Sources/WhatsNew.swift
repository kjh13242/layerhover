// 새로워진 점: 새 버전으로 바뀐 뒤 처음 켜질 때 그 버전의 릴리스 노트를 한 번 띄운다.
// 저절로 업데이트했든, Homebrew나 zip으로 바꿨든 같다 (마지막으로 본 버전을 적어 두고 비교한다).
// 처음 설치한 경우에는 환영 창이 대신 뜨므로 띄우지 않는다.
// 노트는 GitHub 릴리스 본문에서 읽는다: "- " 로 시작하는 줄이 한 항목이고, 한글이 있는 줄은 한국어, 없는 줄은 영어다.
// Figma를 쓰는 중에 앞을 빼앗지 않게, 창은 앞으로 띄우기만 하고 키보드 포커스는 가져오지 않는다.

import SwiftUI

enum WhatsNew {
    static let seenKey = "lastSeenVersion"

    /// 릴리스 본문에서 지금 언어의 항목들. 그 언어 줄이 없으면 있는 줄을 모두 쓴다.
    static func items(fromBody body: String, korean: Bool) -> [String] {
        let all = body.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("- ") }
            .map { String($0.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let hangul: (String) -> Bool = { $0.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) } }
        let mine = all.filter { hangul($0) == korean }
        return mine.isEmpty ? all : mine
    }

    /// 이 버전의 릴리스 본문을 GitHub에서 읽는다 (보내는 것은 릴리스를 묻는 요청뿐이다).
    /// 못 읽으면 nil (오프라인, 요청 한도 403 등: 다음에 다시 묻는다). 이 버전의 릴리스가 없거나(404) 본문이 비었으면 빈 문자열.
    static func fetchBody(version: String, _ done: @escaping (String?) -> Void) {
        guard let url = URL(string: "https://api.github.com/repos/kjh13242/layerhover/releases/tags/v\(version)") else { done(nil); return }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Layerhover", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, _ in
            let body = bodyFromResponse(status: (response as? HTTPURLResponse)?.statusCode, data: data)
            DispatchQueue.main.async { done(body) }
        }.resume()
    }

    /// 릴리스 응답에서 본문. 받은 답이 확실할 때(200의 릴리스, 404)만 문자열이고, 그 밖에는 nil
    static func bodyFromResponse(status: Int?, data: Data?) -> String? {
        // 404: 직접 빌드한 버전처럼 릴리스가 없다. 다시 물어도 소용없으니 끝낸다
        if status == 404 { return "" }
        guard status == 200, let json = data.flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) else { return nil }
        return json["body"] as? String ?? ""
    }
}

struct WhatsNewView: View {
    let version: String
    let items: [String]
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                LHIcon(symbol: "sparkles", size: LHIcon.s20, weight: .medium).foregroundStyle(.primary)
                    .frame(width: 32, height: 32)
                    .background(GlassFill(radius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("새로워진 점", "What's New")).font(.system(size: 17, weight: .bold))
                    Text("Layerhover \(version)").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Circle().fill(Color.primary.opacity(0.5)).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
                        Text(item).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 20)

            HStack {
                Spacer()
                Button(action: close) {
                    Text(L("확인", "OK"))
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 20).frame(height: 32)
                }
                .buttonStyle(QuietButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 24)
        }
        .padding(24)
        .frame(width: 420, alignment: .leading)
    }
}
