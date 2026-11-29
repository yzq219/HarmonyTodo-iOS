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
