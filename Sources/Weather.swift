// 메뉴 막대 "날씨" 아이콘: 지금 위치의 날씨를 받아 맞는 장면(wx-*)과 온도를 알려 준다.
//
// 위치 권한은 "날씨" 아이콘을 고를 때만 묻는다. 다른 아이콘으로 바꾸면 위치를 더 묻지 않고,
// 받아 둔 위치와 날씨도 지운다 (macOS 권한 자체는 앱이 끌 수 없어서, 시스템 설정에서 끌 수 있다고 안내한다).
// 날씨는 Open-Meteo(열쇠 없이 쓰는 공개 날씨 API)에서 30분마다 받는다. 회사망 등에서 Open-Meteo가 막혀 있으면
// wttr.in 에서 받는다 (마지막으로 된 쪽을 먼저 쓴다). 보내는 것은 소수 둘째 자리(약 1km)로
// 줄인 위도, 경도뿐이다. 위치와 날씨는 메모리에만 두고 파일로 남기지 않는다.
// 받지 못하면 30초, 1분, 2분, 그 뒤로는 5분마다 다시 받고, 받은 지 2시간이 넘은 값은 지운다 (메뉴 막대는 흐린 "–°").

import AppKit
import CoreLocation
import Network

final class WeatherService: NSObject, CLLocationManagerDelegate {
    static let shared = WeatherService()

    enum State: Equatable {
        case off            // 날씨 아이콘을 쓰지 않음
        case asking         // 위치 권한을 묻는 중
        case denied         // 위치 권한이 꺼져 있음
        case loading        // 위치, 날씨를 받는 중 (아직 값 없음)
        case ready          // 값이 있음
        case failed         // 받지 못함 (값 없음)
    }

    private(set) var state: State = .off
    private(set) var mark = "wx-partly"
    private(set) var temperature: Int?
    private(set) var conditionName = ""
    private(set) var updatedAt: Date?
    var onChange: (() -> Void)?

    private var manager: CLLocationManager?
    private var timer: Timer?
    private var coordinate: CLLocationCoordinate2D?
    private var task: URLSessionDataTask?
    private var wakeObserver: NSObjectProtocol?
    private let interval: TimeInterval = 30 * 60
    private var preferWttr = false        // Open-Meteo가 안 되던 곳이면 wttr.in 부터

    var running: Bool { manager != nil }

    /// 날씨 아이콘을 골랐을 때. 처음이면 위치 권한을 묻는다.
    func start() {
        guard manager == nil else { return }
        let m = CLLocationManager()
        m.delegate = self
        m.desiredAccuracy = kCLLocationAccuracyKilometer   // 동네 수준이면 충분하다
        manager = m
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.refresh() }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.didWake()
        }
        // 시스템 설정에서 온도 단위(섭씨, 화씨)를 바꿨을 수 있다
        localeObserver = NotificationCenter.default.addObserver(forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
        watchNetwork()
        checkAuthorization()
    }

    private var localeObserver: NSObjectProtocol?

    /// 다른 아이콘으로 바꿨을 때. 위치를 더 묻지 않고, 받아 둔 값을 지운다.
    func stop() {
        guard manager != nil else { return }
        timer?.invalidate(); timer = nil
        cancelRetry()
        pathMonitor?.cancel(); pathMonitor = nil
        manager?.delegate = nil; manager = nil
        if let o = wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(o); wakeObserver = nil }
        if let o = localeObserver { NotificationCenter.default.removeObserver(o); localeObserver = nil }
        clearReading()
        set(.off)
    }

    /// 받아 둔 위치와 날씨를 지운다 (받는 중인 것도 멈춘다)
    private func clearReading() {
        task?.cancel(); task = nil
        coordinate = nil; temperature = nil; updatedAt = nil; fetchedAt = nil; conditionName = ""
        mark = "wx-partly"
    }

    func refresh(ifOlderThan age: TimeInterval = 0) {
        dropIfStale(.loading)
        guard let manager, state != .denied, state != .asking else { return }
        if let t = fetchedAt, continuousUptime() - t < age { return }
        if temperature == nil { set(.loading) }
        attemptedAt = continuousUptime()
        manager.requestLocation()
    }

    // 받은 지 이보다 오래된 값은 보여 주지 않는다 (새벽 기온이 낮까지 남지 않게)
    static let maxAge: TimeInterval = 2 * 3600
    private var fetchedAt: TimeInterval?      // 값을 받은 때 (continuousUptime: 잠든 동안에도 흐르고, 시계를 바꿔도 그대로다)

    static func isStale(fetchedAt: TimeInterval?, now: TimeInterval) -> Bool {
        guard let fetchedAt else { return false }
        return now - fetchedAt >= maxAge
    }

    /// 값이 너무 오래됐으면 지운다 (위치는 둔다). 메뉴 막대는 흐린 "–°" 로 돌아간다.
    /// 값이 있던 상태(.ready)는 next 로 바꾸고, 그 밖의 상태는 그대로 두되 아이콘은 다시 그리게 한다.
    private func dropIfStale(_ next: State) {
        guard WeatherService.isStale(fetchedAt: fetchedAt, now: continuousUptime()) else { return }
        log("weather: reading too old, cleared")
        temperature = nil; updatedAt = nil; fetchedAt = nil; conditionName = ""
        mark = "wx-partly"
        set(state == .ready ? next : state, force: true)
    }

    // 받지 못하면 조금 뒤 다시 받는다. 기다리는 것은 늘 하나뿐이다 (깨어난 뒤 받기도 같은 자리를 쓴다).
    private var retry: DispatchWorkItem?
    private var failures = 0                  // 연달아 받지 못한 횟수

    /// 연달아 받지 못한 횟수 → 다시 받기까지 기다릴 시간: 30초, 1분, 2분, 그 뒤로는 5분 (30분 주기보다 짧게)
    static func retryDelay(after failures: Int) -> TimeInterval {
        let steps: [TimeInterval] = [30, 60, 120, 300]
        return steps[min(max(failures, 1), steps.count) - 1]
    }

    private func scheduleRefresh(after delay: TimeInterval, ifOlderThan age: TimeInterval = 0) {
        retry?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.retry = nil
            self?.refresh(ifOlderThan: age)
        }
        retry = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func cancelRetry() {
        retry?.cancel(); retry = nil
        failures = 0
    }

    /// 이번에 받지 못했을 때: 너무 오래된 값은 지우고, 조금 뒤 다시 받는다
    private func fetchFailed() {
        dropIfStale(.failed)
        if temperature == nil { set(.failed) }
        failures += 1
        let delay = WeatherService.retryDelay(after: failures)
        log("weather: retry in \(Int(delay))s")
        scheduleRefresh(after: delay)
    }

    /// 잠자기에서 깨어났을 때: 너무 오래된 값은 바로 지우고, 네트워크가 돌아올 때쯤(20초 뒤) 다시 받는다
    private func didWake() {
        dropIfStale(.loading)
        failures = 0
        scheduleRefresh(after: 20, ifOlderThan: 10 * 60)
    }

    // 네트워크가 끊겼다가 돌아오면 (깨어나 와이파이가 다시 붙을 때 등) 바로 받는다
    private var pathMonitor: NWPathMonitor?
    private var online = true
    private var attemptedAt: TimeInterval?    // 마지막으로 받기 시작한 때 (continuousUptime, refresh 가 적는다)

    /// 네트워크가 돌아왔을 때 받기까지 기다릴 시간 (0이면 바로). 마지막으로 받기 시작한 지 30초가 안 됐으면 30초가 찰 때까지
    /// 기다린다: 끊겼다 붙었다를 되풀이하는 네트워크에서 다시 받기 간격을 건너뛰고 요청이 몰리지 않게.
    static func reconnectDelay(lastAttempt: TimeInterval?, now: TimeInterval) -> TimeInterval {
        guard let lastAttempt else { return 0 }
        return max(0, 30 - (now - lastAttempt))
    }

    private func watchNetwork() {
        online = true
        let m = NWPathMonitor()
        m.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let cameBack = path.status == .satisfied && !self.online
            self.online = path.status == .satisfied
            guard cameBack else { return }
            // 받지 못하고 기다리던 중이면 기다리던 다시 받기를 지금으로 당기고 (기다리는 자리는 하나라 겹쳐 받지 않는다),
            // 아니면 받은 지 10분이 넘었을 때만 받는다. 다만 받기 시작한 지 30초가 안 됐으면 바로 받지 않는다 (기다리던 중이면 30초가 찰 때 받는다).
            let wait = WeatherService.reconnectDelay(lastAttempt: self.attemptedAt, now: continuousUptime())
            if self.failures > 0 { self.scheduleRefresh(after: wait) }
            else if wait == 0 { self.refresh(ifOlderThan: 10 * 60) }
        }
        m.start(queue: .main)
        pathMonitor = m
    }

    private func checkAuthorization() {
        guard let manager else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            set(.asking)
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            deny()
        default:
            if state == .asking || state == .denied || state == .off { set(.loading) }
            refresh()
        }
    }

    /// 위치 권한이 꺼졌을 때: 받아 둔 위치와 날씨를 지우고 더 받지 않는다.
    /// 위치 관리자와 타이머는 두어서, 다시 허락하면 checkAuthorization 이 이어 받는다.
    private func deny() {
        cancelRetry()
        clearReading()
        set(.denied, force: true)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { checkAuthorization() }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // 권한이 꺼진 뒤 늦게 온 위치는 버린다
        guard state != .denied, state != .asking, let c = locations.last?.coordinate else { return }
        coordinate = c
        fetch(c)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 권한이 꺼졌으면 예전 위치로도 받지 않는다
        let status = manager.authorizationStatus
        if (error as? CLError)?.code == .denied, status == .denied || status == .restricted { deny(); return }
        guard state != .denied, state != .asking else { return }
        // 위치를 못 받아도 예전 위치가 있으면 그 자리의 날씨를 다시 받는다
        if let c = coordinate { fetch(c); return }
        log("weather: location failed \((error as NSError).code)")
        fetchFailed()
    }

    private struct Reading { let temp: Double; let mark: String }
    private enum Source { case openMeteo, wttr }

    private func fetch(_ c: CLLocationCoordinate2D) {
        task?.cancel()
        let order: [Source] = preferWttr ? [.wttr, .openMeteo] : [.openMeteo, .wttr]
        attempt(order, c)
    }

    private func attempt(_ sources: [Source], _ c: CLLocationCoordinate2D) {
        guard let source = sources.first else {
            log("weather: fetch failed")
            fetchFailed()
            return
        }
        let lat = String(format: "%.2f", c.latitude), lon = String(format: "%.2f", c.longitude)
        let fahrenheit = WeatherService.usesFahrenheit()
        let urlString: String
        switch source {
        case .openMeteo:
            urlString = "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code,is_day&temperature_unit=\(fahrenheit ? "fahrenheit" : "celsius")&timezone=auto"
        case .wttr:
            urlString = "https://wttr.in/\(lat),\(lon)?format=j1"
        }
        guard let url = URL(string: urlString) else { return }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        req.setValue("Layerhover", forHTTPHeaderField: "User-Agent")
        task = URLSession.shared.dataTask(with: req) { [weak self] data, _, error in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let reading = json.flatMap { source == .openMeteo ? WeatherService.parseOpenMeteo($0) : WeatherService.parseWttr($0, fahrenheit: fahrenheit) }
            DispatchQueue.main.async {
                // 그사이 껐거나 위치 권한이 꺼졌으면 버린다
                guard let self, self.manager != nil, self.state != .denied, self.state != .asking else { return }
                if (error as NSError?)?.code == NSURLErrorCancelled { return }
                guard let reading else {
                    log("weather: \(source) failed")
                    self.attempt(Array(sources.dropFirst()), c)
                    return
                }
                self.preferWttr = source == .wttr
                self.temperature = Int(reading.temp.rounded())
                self.mark = reading.mark
                self.conditionName = WeatherService.name(of: reading.mark)
                self.updatedAt = Date()
                self.fetchedAt = continuousUptime()
                self.cancelRetry()
                self.set(.ready, force: true)
            }
        }
        task?.resume()
    }

    /// 온도 단위: 시스템 설정의 '온도'를 따른다 (측정 단위와 다를 수 있다)
    static func usesFahrenheit(_ locale: Locale = .current) -> Bool {
        UnitTemperature(forLocale: locale, usage: .weather) == .fahrenheit
    }

    private static func parseOpenMeteo(_ j: [String: Any]) -> Reading? {
        guard let cur = j["current"] as? [String: Any], let temp = (cur["temperature_2m"] as? NSNumber)?.doubleValue,
              let code = (cur["weather_code"] as? NSNumber)?.intValue else { return nil }
        let day = ((cur["is_day"] as? NSNumber)?.intValue ?? 1) == 1
        return Reading(temp: temp, mark: markID(code: code, isDay: day))
    }

    private static func parseWttr(_ j: [String: Any], fahrenheit: Bool) -> Reading? {
        guard let cur = (j["current_condition"] as? [[String: Any]])?.first,
              let temp = Double((cur[fahrenheit ? "temp_F" : "temp_C"] as? String) ?? ""),
              let code = Int((cur["weatherCode"] as? String) ?? "") else { return nil }
        // 해가 떠 있는지: 오늘의 해 뜨는, 지는 시각(그 지역 시각, 예: "07:15 AM")과 이 Mac의 지금 시각을 견준다
        // (지금 위치의 날씨이므로 Mac의 시간대가 곧 그 지역 시간대다)
        var day = true
        if let astro = ((j["weather"] as? [[String: Any]])?.first?["astronomy"] as? [[String: Any]])?.first,
           let rise = minutes(astro["sunrise"] as? String), let setT = minutes(astro["sunset"] as? String) {
            let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
            let now = (c.hour ?? 12) * 60 + (c.minute ?? 0)
            day = now >= rise && now < setT
        }
        return Reading(temp: temp, mark: wwoMarkID(code: code, isDay: day))
    }

    private static func minutes(_ s: String?) -> Int? {
        guard let s else { return nil }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "hh:mm a"
        guard let d = f.date(from: s.trimmingCharacters(in: .whitespaces)) else { return nil }
        let c = Calendar(identifier: .gregorian).dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// wttr.in(World Weather Online) 날씨 코드 → 장면
    static func wwoMarkID(code: Int, isDay: Bool) -> String {
        switch code {
        case 113: return isDay ? "wx-clear" : "wx-night"
        case 116: return "wx-partly"
        case 119, 122: return "wx-cloudy"
        case 143, 248, 260: return "wx-fog"
        case 200, 386, 389, 392, 395: return "wx-storm"
        case 179, 227, 230, 323...338, 368, 371, 374, 377: return "wx-snow"
        case 176, 182, 185, 263...320, 350...365: return "wx-rain"
        default: return "wx-cloudy"
        }
    }

    private func set(_ s: State, force: Bool = false) {
        guard force || s != state else { return }
        state = s
        onChange?()
    }

    /// WMO 날씨 코드 → 장면
    static func markID(code: Int, isDay: Bool) -> String {
        switch code {
        case 0, 1: return isDay ? "wx-clear" : "wx-night"
        case 2: return "wx-partly"
        case 3: return "wx-cloudy"
        case 45, 48: return "wx-fog"
        case 51...67, 80...82: return "wx-rain"
        case 71...77, 85, 86: return "wx-snow"
        case 95...99: return "wx-storm"
        default: return "wx-cloudy"
        }
    }

    static func name(of mark: String) -> String {
        switch mark {
        case "wx-clear": return L("맑음", "Clear")
        case "wx-night": return L("맑은 밤", "Clear night")
        case "wx-partly": return L("구름 조금", "Partly cloudy")
        case "wx-cloudy": return L("흐림", "Cloudy")
        case "wx-fog": return L("안개", "Fog")
        case "wx-rain": return L("비", "Rain")
        case "wx-snow": return L("눈", "Snow")
        case "wx-storm": return L("뇌우", "Thunderstorm")
        default: return ""
        }
    }

    /// 패널에 보여 줄 한 줄
    var statusLine: String {
        switch state {
        case .off: return ""
        case .asking: return L("위치 권한을 허락하면 지금 날씨를 보여 줘요", "Allow location access to show the weather")
        case .denied: return L("위치 권한이 꺼져 있어요", "Location access is off")
        case .loading: return L("날씨를 받는 중…", "Getting the weather…")
        case .failed: return L("날씨를 받지 못했어요", "Couldn't get the weather")
        case .ready:
            let t = temperature.map { "\($0)°" } ?? ""
            let time = updatedAt.map { DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .short) } ?? ""
            return "\(t) \(conditionName), " + L("\(time)에 받음", "updated \(time)")
        }
    }
}
