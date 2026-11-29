import Foundation

/// A user-facing error whose message is shown as-is.
struct AppError: LocalizedError, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func errorText(_ error: Error, _ fallback: String = "操作失败") -> String {
    if let app = error as? AppError { return app.message }
    let text = error.localizedDescription
    return text.isEmpty ? fallback : text
}

/// Milliseconds since 1970, matching the HarmonyOS data format.
func nowMs() -> Int { Int((Date().timeIntervalSince1970 * 1000).rounded(.down)) }

func newId() -> String { UUID().uuidString.lowercased() }

func ceilDiv(_ a: Int, _ b: Int) -> Int { a >= 0 ? (a + b - 1) / b : -((-a) / b) }
func floorDiv(_ a: Int, _ b: Int) -> Int { a >= 0 ? a / b : -((-a + b - 1) / b) }
func floorMod(_ a: Int, _ b: Int) -> Int { a - floorDiv(a, b) * b }

func pad2(_ value: Int) -> String { value < 10 && value >= 0 ? "0\(value)" : String(value) }

/// Local-time calendar helpers mirroring the JavaScript Date operations of the original app.
enum Clock {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        calendar.locale = Locale(identifier: "zh_CN")
        return calendar
    }

    struct Parts {
        var year: Int
        var month: Int   // 1-12
        var day: Int
        var hour: Int
        var minute: Int
        var second: Int
        var millisecond: Int
        var weekday: Int // JavaScript getDay(): 0 = Sunday
    }

    static func date(_ ms: Int) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }
    static func ms(_ date: Date) -> Int { Int((date.timeIntervalSince1970 * 1000).rounded()) }

    static func parts(_ ms: Int) -> Parts {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond, .weekday], from: date(ms))
        let millis = floorMod(ms, 1000)
        return Parts(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1, hour: c.hour ?? 0,
                     minute: c.minute ?? 0, second: c.second ?? 0, millisecond: millis, weekday: (c.weekday ?? 1) - 1)
    }

    /// Like `new Date(y, m - 1, d, h, mi, s, ms)`: month and day may overflow in either direction.
    static func make(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0, _ millisecond: Int = 0) -> Int {
        let y = year + floorDiv(month - 1, 12)
        let m = floorMod(month - 1, 12) + 1
        var c = DateComponents()
        c.year = y; c.month = m; c.day = 1; c.hour = 0; c.minute = 0; c.second = 0
        let cal = calendar
        guard let first = cal.date(from: c) else { return 0 }
        guard let shifted = cal.date(byAdding: .day, value: day - 1, to: first) else { return 0 }
        var t = cal.dateComponents([.year, .month, .day], from: shifted)
        t.hour = hour; t.minute = minute; t.second = second
        let base = cal.date(from: t) ?? shifted
        return ms(base) + millisecond
    }

    static func daysInMonth(_ year: Int, _ month: Int) -> Int {
        let first = make(year, month, 1, 12)
        return calendar.range(of: .day, in: .month, for: date(first))?.count ?? 30
    }
}

/// Small regular-expression helpers.
enum Regex {
    static func test(_ pattern: String, _ text: String, caseInsensitive: Bool = false) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : []) else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// Capture groups of the first match (index 0 is the whole match); nil when there is no match.
    static func match(_ pattern: String, _ text: String) -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        var groups: [String?] = []
        for index in 0..<result.numberOfRanges {
            let range = result.range(at: index)
            if range.location == NSNotFound { groups.append(nil); continue }
            if let swiftRange = Range(range, in: text) { groups.append(String(text[swiftRange])) } else { groups.append(nil) }
        }
        return groups
    }

    static func replace(_ pattern: String, _ text: String, _ template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    static func split(_ pattern: String, _ text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [text] }
        var result: [String] = []
        var last = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            result.append(String(text[last..<range.lowerBound]))
            last = range.upperBound
        }
        result.append(String(text[last...]))
        return result
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    /// JavaScript-style length (UTF-16 code units), used for the original length limits.
    var jsLength: Int { utf16.count }
}

/// Decodes one array element, or nothing when that element is malformed.
private struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

extension KeyedDecodingContainer {
    /// An array where a malformed element is skipped instead of discarding the whole list.
    func list<T: Decodable>(_ key: Key) -> [T] {
        if let items = try? decodeIfPresent([Lossy<T>].self, forKey: key) { return items.compactMap { $0.value } }
        return []
    }

    /// Tolerant decoding: a missing, null or mistyped value falls back to the default.
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        if let decoded = try? decodeIfPresent(T.self, forKey: key) { return decoded }
        return fallback
    }
}

/// Where the database, images and shared preferences live. Falls back to the app's own
/// storage when the App Group is not available (for example, signed without the entitlement).
enum AppGroup {
    static let defaultIdentifier = "group.com.yzq219.xixitodo"

    /// App Groups listed in the provisioning profile the app was signed with. The signer may use a group
    /// name other than the default, so the app and the widget both look it up instead of assuming one.
    static let provisioned: [String] = {
        var bundles = [Bundle.main.bundleURL]
        // A widget extension lives in App.app/PlugIns/X.appex; the app's own profile is two levels up.
        if Bundle.main.bundleURL.pathExtension == "appex" {
            bundles.append(Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent())
        }
        var result: [String] = []
        for bundle in bundles {
            for group in groups(inProfileAt: bundle.appendingPathComponent("embedded.mobileprovision")) where !result.contains(group) {
                result.append(group)
            }
        }
        return result
    }()

    static func groups(inProfileAt url: URL) -> [String] {
        guard let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any] else { return [] }
        return entitlements["com.apple.security.application-groups"] as? [String] ?? []
    }

    /// The first group this signature can actually open, or nil when there is none.
    static let identifier: String? = {
        let candidates = provisioned.filter { !$0.contains("*") } + [defaultIdentifier]
        return candidates.first { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil }
    }()

    static var isShared: Bool { identifier != nil }

    static var container: URL {
        identifier.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) } ?? localContainer
    }

    /// A short explanation for the settings page.
    static var status: String {
        if let identifier { return "App Group：\(identifier)" }
        if provisioned.isEmpty { return "未启用 App Group：签名用的描述文件里没有 App Group，桌面小组件暂时读不到数据。" }
        return "未启用 App Group：描述文件里有 \(provisioned.joined(separator: "、"))，但签名没有带上这项权限，请在签名工具里保留描述文件的权限后重签。"
    }

    /// The app's own storage, used when there is no App Group.
    static var localContainer: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var defaults: UserDefaults {
        identifier.flatMap { UserDefaults(suiteName: $0) } ?? .standard
    }
}

enum DeepLink {
    static let scheme = "xixitodo"
    static let todo = URL(string: "xixitodo://todo")!
    static let memos = URL(string: "xixitodo://memos")!
    static let timetable = URL(string: "xixitodo://timetable")!
    static func task(_ id: String) -> URL { URL(string: "xixitodo://task/\(id)") ?? todo }
}
