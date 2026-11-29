import AppIntents
import Foundation
import WidgetKit

/// Completes a task straight from the home-screen widget, with the same version check as the app.
struct CompleteTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "完成任务"
    static var description = IntentDescription("在桌面卡片上完成一项待办")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "任务")
    var taskId: String

    @Parameter(title: "版本")
    var version: Int

    init() {
        taskId = ""
        version = 0
    }

    init(taskId: String, version: Int) {
        self.taskId = taskId
        self.version = version
    }

    func perform() async throws -> some IntentResult {
        let repository = Repository.shared
        try repository.open()
        if let task = try repository.tasks().first(where: { $0.id == taskId }), task.version == version, task.status == 0 {
            try repository.complete(task, source: 1)
        }
        WidgetCenter.shared.reloadAllTimelines()
        await ReminderService.reconcile((try? repository.tasks()) ?? [])
        return .result()
    }
}

/// The ↻ button on the to-do widget: reads the data again right away.
struct RefreshWidgetsIntent: AppIntent {
    static var title: LocalizedStringResource = "刷新小组件"
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// The widget notes when it last read the data, so the app can show whether the widget is keeping up.
enum WidgetHeartbeat {
    private static let key = "widget_heartbeat_todo"

    /// Called twice per refresh: after reading (entries 0) and after building the timeline.
    static func record(pending: Int, entries: Int) {
        AppGroup.defaults.set([nowMs(), pending, entries], forKey: key)
    }

    static var summary: String {
        guard AppGroup.isShared else { return "" }
        guard let values = AppGroup.defaults.array(forKey: key) as? [Int], values.count >= 2 else {
            return "待办小组件还没有刷新过。添加小组件后仍是这样，说明它和 App 不在同一个 App Group。"
        }
        let p = Clock.parts(values[0])
        let entries = values.count >= 3 ? values[2] : 0
        let stage = entries > 0 ? "已生成 \(entries) 个画面" : "读完数据后没有生成画面"
        return "待办小组件上次刷新：\(p.month)月\(p.day)日 \(pad2(p.hour)):\(pad2(p.minute)):\(pad2(p.second))，读到 \(values[1]) 项待办，\(stage)"
    }
}
