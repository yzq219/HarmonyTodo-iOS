import Foundation
import UIKit

// MARK: - Export

enum ExportService {
    static func cell(_ value: String) -> String {
        let safe = Regex.test("^[\\s]*[=+\\-@]", value) || Regex.test("^[\\t\\r]", value) ? "'\(value)" : value
        return "\"\(safe.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    private static func iso(_ ms: Int) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: Clock.date(ms))
    }

    static func csv(_ backup: Backup) -> String {
        var lines = ["id,title,note,deadline,all_day,priority,status,category,repeat_rule,reminder_offsets,created_at,completed_at,start_at,reminder_enabled,start_reminder_enabled,image_count"]
        let encoder = JSONEncoder()
        for task in backup.tasks where task.status != 2 {
            let category = backup.categories.first { $0.id == task.categoryId }?.name ?? ""
            let rule = task.repeatRule.flatMap { try? encoder.encode($0) }.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let offsets = (try? encoder.encode(task.reminderOffsets)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
            let fields = [task.id, task.title, task.note, task.ddl > 0 ? iso(task.ddl) : "", String(task.isAllDay), String(task.priority),
                          String(task.status), category, rule, offsets, iso(task.createdAt), task.completedAt > 0 ? iso(task.completedAt) : "",
                          task.startAt > 0 ? iso(task.startAt) : "", String(task.reminderEnabled), String(task.startReminderEnabled),
                          String(task.noteImages.count)]
            lines.append(fields.map(cell).joined(separator: ","))
        }
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }

    /// Writes a backup to a temporary file for the share sheet. JSON includes images; CSV lists normal tasks only.
    static func write(format: String) throws -> URL {
        var backup = try Repository.shared.backup()
        backup.settings = SettingsStore.load()
        backup.timetable = TimetableStore.load()
        backup.timetable.aiBaseUrl = ""
        backup.timetable.aiModel = ""
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("export", isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("汐汐Todo-\(nowMs()).\(format)")
        if format == "csv" {
            try Data(csv(backup).utf8).write(to: url, options: .atomic)
            return url
        }
        let all = backup.tasks.flatMap { $0.noteImages } + backup.memos.flatMap { $0.noteImages } + backup.completionHistory.flatMap { $0.snapshot.noteImages }
        backup.images = Attachments.references(backup).compactMap { id in
            guard let item = all.first(where: { $0.id == id }), let data = try? Data(contentsOf: Attachments.url(id)) else { return nil }
            return BackupImage(id: item.id, mimeType: item.mimeType, data: data.base64EncodedString())
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        try encoder.encode(backup).write(to: url, options: .atomic)
        return url
    }
}

// MARK: - Import

enum ImportService {
    static func read(_ url: URL) throws -> Backup {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw AppError("无法读取所选文件") }
        let backup: Backup
        do { backup = try JSONDecoder().decode(Backup.self, from: data) } catch { throw AppError("文件不是有效的汐汐Todo JSON 备份") }
        if backup.format != "HarmonyTodo" { throw AppError("文件不是汐汐Todo 导出的 JSON 备份") }
        if backup.schemaVersion > 5 { throw AppError("备份由较新版本创建，请先更新应用") }
        return backup
    }

    /// Replaces every record, image and preference with the backup's contents.
    static func apply(_ backup: Backup) throws {
        let owner = Attachments.pin([])
        defer { Attachments.release(owner) }
        var written = Set<String>()
        for image in backup.images where Attachments.validId(image.id) && !written.contains(image.id.lowercased()) {
            guard let data = Data(base64Encoded: image.data, options: .ignoreUnknownCharacters), !data.isEmpty else { continue }
            if (try? Attachments.store(data: data, mimeType: image.mimeType, owner: owner, id: image.id.lowercased())) != nil {
                written.insert(image.id.lowercased())
            }
        }
        // Image ids are stored lowercase on disk; references keep their original spelling.
        var copy = backup
        copy.tasks = copy.tasks.map { task in
            var item = task
            item.noteImages = item.noteImages.filter { written.contains($0.id.lowercased()) }
            return item
        }
        copy.memos = copy.memos.map { memo in
            var item = memo
            item.noteImages = item.noteImages.filter { written.contains($0.id.lowercased()) }
            return item
        }
        copy.completionHistory = copy.completionHistory.map { log in
            var item = log
            item.snapshot.noteImages = item.snapshot.noteImages.filter { written.contains($0.id.lowercased()) }
            return item
        }
        try Repository.shared.replaceAll(with: copy)
        var settings = SettingsStore.load()
        settings.weekStartDay = [0, 1].contains(backup.settings.weekStartDay) ? backup.settings.weekStartDay : settings.weekStartDay
        settings.showCompleted = backup.settings.showCompleted
        settings.themeMode = ["auto", "light", "dark"].contains(backup.settings.themeMode) ? backup.settings.themeMode : settings.themeMode
        if (1...20).contains(backup.settings.widgetTaskCount) { settings.widgetTaskCount = backup.settings.widgetTaskCount }
        settings.defaultReminderOffsets = (try? ReminderPlan.normalize(backup.settings.defaultReminderOffsets)) ?? []
        try? SettingsStore.save(settings)
        TimetableStore.saveSchedule(backup.timetable)
    }
}

// MARK: - Timetable recognition

enum TimetableRecognizer {
    /// Scales the picture to at most 2048 px on the long side and re-encodes it as JPEG.
    static func encodeImage(_ data: Data) throws -> String {
        guard let image = UIImage(data: data) else { throw AppError("图片无法读取，请换一张") }
        let pixelWidth = image.size.width * image.scale, pixelHeight = image.size.height * image.scale
        let ratio = min(1, 2048 / max(1, max(pixelWidth, pixelHeight)))
        let size = CGSize(width: max(1, (pixelWidth * ratio).rounded()), height: max(1, (pixelHeight * ratio).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let jpeg = resized.jpegData(compressionQuality: 0.9) else { throw AppError("图片编码失败") }
        return jpeg.base64EncodedString()
    }

    private static func send(_ settings: TimetableSettings, key: String, body: [String: Any]) async throws -> String {
        if settings.aiBaseUrl.isEmpty || settings.aiModel.isEmpty || key.isEmpty {
            throw AppError("请先在课表设置里填写 AI 服务地址、模型名和密钥")
        }
        guard let url = URL(string: TimetablePlan.endpoint(settings.aiBaseUrl)) else { throw AppError("服务地址无效") }
        var request = URLRequest(url: url, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: request)
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw AppError("已取消识别") }
            throw AppError("网络连接失败或超时，请检查网络和服务地址后重试")
        }
        let text = String(data: result.0, encoding: .utf8) ?? ""
        let code = (result.1 as? HTTPURLResponse)?.statusCode ?? 0
        if code != 200 { throw AppError(TimetablePlan.httpError(code, text)) }
        return text
    }

    static func recognize(imageData: Data, settings: TimetableSettings, key: String) async throws -> [RecognizedCourse] {
        let encoded = try encodeImage(imageData)
        try Task.checkCancellation()
        let body: [String: Any] = [
            "model": settings.aiModel,
            "temperature": 0,
            "messages": [
                ["role": "system", "content": TimetablePlan.prompt],
                ["role": "user", "content": [
                    ["type": "text", "text": "请识别这张课程表，只输出 JSON。"],
                    ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(encoded)"]]
                ]]
            ]
        ]
        let reply = try await send(settings, key: key, body: body)
        return try TimetablePlan.parseRecognition(try TimetablePlan.extractContent(reply))
    }

    static func testConnection(_ settings: TimetableSettings, key: String) async throws {
        let body: [String: Any] = [
            "model": settings.aiModel, "temperature": 0, "max_tokens": 5,
            "messages": [["role": "user", "content": "请只回复 OK"]]
        ]
        _ = try TimetablePlan.extractContent(try await send(settings, key: key, body: body))
    }
}
