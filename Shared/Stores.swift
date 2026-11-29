import Foundation
import Security
import UIKit
import UserNotifications

// MARK: - Preferences

enum SettingsStore {
    static func load() -> AppSettings {
        let store = AppGroup.defaults
        var settings = AppSettings()
        settings.showCompleted = store.object(forKey: "show_completed") as? Bool ?? false
        settings.themeMode = store.string(forKey: "theme_mode") ?? "auto"
        settings.weekStartDay = store.object(forKey: "week_start_day") as? Int ?? 1
        settings.widgetTaskCount = store.object(forKey: "widget_task_count") as? Int ?? 20
        if let text = store.string(forKey: "default_reminder_offsets"),
           let offsets = try? JSONDecoder().decode([Int].self, from: Data(text.utf8)) {
            settings.defaultReminderOffsets = (try? ReminderPlan.normalize(offsets)) ?? []
        }
        return settings
    }

    static func save(_ settings: AppSettings) throws {
        if !["auto", "light", "dark"].contains(settings.themeMode) { throw AppError("主题选项无效") }
        if ![0, 1].contains(settings.weekStartDay) { throw AppError("每周起始日无效") }
        if settings.widgetTaskCount < 1 || settings.widgetTaskCount > 20 { throw AppError("卡片条数须为 1–20") }
        let offsets = try ReminderPlan.normalize(settings.defaultReminderOffsets)
        let store = AppGroup.defaults
        store.set(settings.showCompleted, forKey: "show_completed")
        store.set(settings.themeMode, forKey: "theme_mode")
        store.set(settings.weekStartDay, forKey: "week_start_day")
        store.set(settings.widgetTaskCount, forKey: "widget_task_count")
        store.set(String(data: (try? JSONEncoder().encode(offsets)) ?? Data("[]".utf8), encoding: .utf8), forKey: "default_reminder_offsets")
    }
}

enum TimetableStore {
    private static let keyAccount = "timetable_ai_key"
    private static let keyService = "com.yzq219.xixitodo.timetable"

    static func load() -> TimetableSettings {
        let store = AppGroup.defaults
        var settings = TimetableSettings()
        settings.firstMonday = store.string(forKey: "timetable_first_monday") ?? ""
        settings.maxWeeks = store.object(forKey: "timetable_max_weeks") as? Int ?? 18
        settings.aiBaseUrl = store.string(forKey: "timetable_ai_base_url") ?? ""
        settings.aiModel = store.string(forKey: "timetable_ai_model") ?? ""
        if let text = store.string(forKey: "timetable_periods"),
           let periods = try? JSONDecoder().decode([PeriodTime].self, from: Data(text.utf8)),
           (try? TimetablePlan.validatePeriods(periods)) != nil {
            settings.periods = periods
        } else {
            settings.periods = TimetablePlan.defaultPeriods()
        }
        if TimetablePlan.parseDay(settings.firstMonday) == nil { settings.firstMonday = "" }
        if settings.maxWeeks < 1 || settings.maxWeeks > TimetablePlan.weekLimit { settings.maxWeeks = 18 }
        return settings
    }

    static func validate(_ settings: TimetableSettings) throws {
        if !settings.firstMonday.isEmpty && TimetablePlan.parseDay(settings.firstMonday) == nil { throw AppError("开学日期无效") }
        if settings.maxWeeks < 1 || settings.maxWeeks > TimetablePlan.weekLimit { throw AppError("本学期周数须为 1–\(TimetablePlan.weekLimit)") }
        try TimetablePlan.validatePeriods(settings.periods)
        let url = settings.aiBaseUrl.trimmed
        if !url.isEmpty && !Regex.test("^https?://[^\\s]+$", url) { throw AppError("服务地址需以 http:// 或 https:// 开头") }
        if settings.aiModel.trimmed.jsLength > 100 { throw AppError("模型名最多 100 个字符") }
    }

    static func save(_ settings: TimetableSettings) throws {
        try validate(settings)
        let store = AppGroup.defaults
        store.set(settings.firstMonday, forKey: "timetable_first_monday")
        store.set(settings.maxWeeks, forKey: "timetable_max_weeks")
        store.set(String(data: (try? JSONEncoder().encode(settings.periods)) ?? Data("[]".utf8), encoding: .utf8), forKey: "timetable_periods")
        store.set(Regex.replace("/+$", settings.aiBaseUrl.trimmed, ""), forKey: "timetable_ai_base_url")
        store.set(settings.aiModel.trimmed, forKey: "timetable_ai_model")
    }

    /// Semester and bell schedule only; used when importing a backup.
    static func saveSchedule(_ settings: TimetableSettings) {
        var merged = load()
        if settings.firstMonday.isEmpty || TimetablePlan.parseDay(settings.firstMonday) != nil { merged.firstMonday = settings.firstMonday }
        if settings.maxWeeks >= 1 && settings.maxWeeks <= TimetablePlan.weekLimit { merged.maxWeeks = settings.maxWeeks }
        if (try? TimetablePlan.validatePeriods(settings.periods)) != nil { merged.periods = settings.periods }
        try? save(merged)
    }

    // The API key lives in the Keychain, never in preferences, backups or logs.
    private static func keyQuery() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: keyService, kSecAttrAccount as String: keyAccount]
    }

    static func loadApiKey() -> String {
        var query = keyQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func saveApiKey(_ key: String) throws {
        SecItemDelete(keyQuery() as CFDictionary)
        let value = key.trimmed
        if value.isEmpty { return }
        var attributes = keyQuery()
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        if SecItemAdd(attributes as CFDictionary, nil) != errSecSuccess { throw AppError("密钥保存失败") }
    }
}

// MARK: - Note images

enum Attachments {
    static func validId(_ id: String) -> Bool {
        id.count == 36 && Regex.test("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", id, caseInsensitive: true)
    }

    static func validate(_ images: [NoteImage]) throws {
        if images.count > 9 { throw AppError("备注图片最多 9 张，附件列表须为数组") }
        var ids = Set<String>()
        for image in images {
            if !validId(image.id) { throw AppError("图片标识无效") }
            let id = image.id.lowercased()
            if ids.contains(id) { throw AppError("图片标识不能重复") }
            ids.insert(id)
            if !Regex.test("^image/[a-z0-9][a-z0-9.+-]*$", image.mimeType, caseInsensitive: true) { throw AppError("图片 MIME 类型无效") }
            if image.size <= 0 || image.width <= 0 || image.height <= 0 { throw AppError("图片大小和尺寸须为有效正整数") }
        }
    }

    static var directory: URL {
        let url = AppGroup.container.appendingPathComponent("note-images", isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    static func url(_ id: String, thumbnail: Bool = false) -> URL {
        directory.appendingPathComponent(id.lowercased() + (thumbnail ? ".thumb.jpg" : ".original"))
    }

    /// Images held by open editors (and the memo undo window), so cleanup never removes them.
    private static var pins: [String: Set<String>] = [:]
    private static let pinLock = NSLock()

    static func pin(_ ids: [String]) -> String {
        let owner = newId()
        pinLock.lock(); pins[owner] = Set(ids.map { $0.lowercased() }); pinLock.unlock()
        return owner
    }

    static func add(_ id: String, to owner: String) {
        pinLock.lock(); pins[owner, default: []].insert(id.lowercased()); pinLock.unlock()
    }

    static func release(_ owner: String) {
        pinLock.lock(); pins.removeValue(forKey: owner); pinLock.unlock()
    }

    private static func pinned() -> Set<String> {
        pinLock.lock(); defer { pinLock.unlock() }
        return pins.values.reduce(into: Set<String>()) { $0.formUnion($1) }
    }

    /// Stores the original bytes and a 320 px JPEG thumbnail.
    static func store(data: Data, mimeType: String, owner: String, id: String = newId()) throws -> NoteImage {
        guard let image = UIImage(data: data) else { throw AppError("图片无法读取") }
        add(id, to: owner)
        do {
            try data.write(to: url(id), options: .atomic)
            try writeThumbnail(image, id: id)
        } catch {
            discard(id)
            throw AppError("图片保存失败")
        }
        let pixelWidth = Int(image.size.width * image.scale), pixelHeight = Int(image.size.height * image.scale)
        let mime = Regex.test("^image/[a-z0-9][a-z0-9.+-]*$", mimeType, caseInsensitive: true) ? mimeType.lowercased() : "image/jpeg"
        return NoteImage(id: id, mimeType: mime, size: data.count, width: max(1, pixelWidth), height: max(1, pixelHeight))
    }

    static func writeThumbnail(_ image: UIImage, id: String) throws {
        let longSide = max(image.size.width, image.size.height)
        let ratio = min(1, 320 / max(1, longSide))
        let size = CGSize(width: max(1, (image.size.width * ratio).rounded()), height: max(1, (image.size.height * ratio).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let thumbnail = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let jpeg = thumbnail.jpegData(compressionQuality: 0.85) else { throw AppError("缩略图生成失败") }
        try jpeg.write(to: url(id, thumbnail: true), options: .atomic)
    }

    static func discard(_ id: String) {
        try? FileManager.default.removeItem(at: url(id))
        try? FileManager.default.removeItem(at: url(id, thumbnail: true))
    }

    static func references(_ backup: Backup) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        var tasks = backup.tasks
        tasks.append(contentsOf: backup.completionHistory.map { $0.snapshot })
        let images = tasks.flatMap { $0.noteImages } + backup.memos.flatMap { $0.noteImages }
        for image in images where !seen.contains(image.id.lowercased()) {
            seen.insert(image.id.lowercased()); result.append(image.id)
        }
        return result
    }

    /// Removes unreferenced files older than a day (the grace period also protects interrupted imports).
    static func cleanup() {
        guard let backup = try? Repository.shared.backup() else { return }
        let referenced = Set(references(backup).map { $0.lowercased() }).union(pinned())
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names {
            let id = String(name.prefix { $0 != "." })
            guard validId(id), name == id + ".original" || name == id + ".thumb.jpg", !referenced.contains(id) else { continue }
            let path = directory.appendingPathComponent(name).path
            let modified = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? Date()
            if Date().timeIntervalSince(modified) < 86_400 { continue }
            try? FileManager.default.removeItem(atPath: path)
        }
    }
}

// MARK: - Reminders

/// Task data is authoritative; notifications are rebuilt from it. iOS keeps at most 64 pending local
/// notifications per app, so only the earliest ones are scheduled and the rest follow on later syncs.
enum ReminderService {
    static let limit = 60
    static let soundName = UNNotificationSoundName("reminder.wav")

    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional { return true }
        if settings.authorizationStatus == .denied { return false }
        return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    @discardableResult
    static func reconcile(_ tasks: [TodoTask]) async -> String {
        let center = UNUserNotificationCenter.current()
        let now = nowMs()
        let planned = ReminderPlan.build(tasks)
        let future = Array(planned.filter { $0.trigger > now }.prefix(limit))
        let wanted = Set(future.map { $0.key })
        let allKeys = Set(planned.map { $0.key })
        let pending = await center.pendingNotificationRequests()
        let stale = pending.map { $0.identifier }.filter { !wanted.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        // Shown notifications for tasks that were completed, deleted or edited are withdrawn too.
        let delivered = await center.deliveredNotifications()
        let outdated = delivered.map { $0.request.identifier }.filter { !allKeys.contains($0) }
        if !outdated.isEmpty { center.removeDeliveredNotifications(withIdentifiers: outdated) }
        let existing = Set(pending.map { $0.identifier })
        let missing = future.filter { !existing.contains($0.key) }
        if missing.isEmpty { return "" }
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return "任务已保存，通知权限未开启，提醒尚未生效"
        }
        var failures = 0
        for item in missing {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = ReminderPlan.body(item)
            content.sound = UNNotificationSound(named: soundName)
            content.userInfo = ["taskId": item.taskId]
            let date = Clock.date(item.trigger)
            let components = Clock.calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            let request = UNNotificationRequest(identifier: item.key, content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
            do { try await center.add(request) } catch { failures += 1 }
        }
        return failures > 0 ? "任务已保存，\(failures) 个提醒同步未完成，请重试" : ""
    }
}
