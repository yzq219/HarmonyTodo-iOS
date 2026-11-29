import SwiftUI
import WidgetKit

@main
struct XixiWidgets: WidgetBundle {
    var body: some Widget {
        TodoWidget()
        MemoWidget()
        TimetableWidget()
    }
}

private struct WidgetBackground: View {
    var body: some View {
        ZStack {
            Image("widget_background").resizable().scaledToFill()
            Palette.widgetOverlay
        }
    }
}

// MARK: - To-do countdown

struct TodoEntry: TimelineEntry {
    let date: Date
    let data: WidgetData
}

struct TodoProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodoEntry {
        var data = WidgetData()
        data.notice = "正在读取待办…"
        return TodoEntry(date: Date(), data: data)
    }

    private func load() -> ([TodoTask], Int) {
        let tasks = (try? Repository.shared.tasks()) ?? []
        return (tasks, SettingsStore.load().widgetTaskCount)
    }

    func getSnapshot(in context: Context, completion: @escaping (TodoEntry) -> Void) {
        let (tasks, count) = load()
        let now = nowMs()
        completion(TodoEntry(date: Clock.date(now), data: WidgetPlan.build(tasks, maximum: count, now: now)))
    }

    // Countdown texts change over time, so the timeline precomputes the next wake-ups from the same data.
    func getTimeline(in context: Context, completion: @escaping (Timeline<TodoEntry>) -> Void) {
        let (tasks, count) = load()
        let pending = tasks.filter { $0.status == 0 }.count
        WidgetHeartbeat.record(pending: pending, entries: 0)
        let start = nowMs()
        var time = start
        var entries: [TodoEntry] = []
        // WidgetKit renders every entry ahead of time; a short timeline keeps the extension well inside its memory limit.
        while entries.count < 12 && time < start + 86_400_000 {
            let data = WidgetPlan.build(tasks, maximum: count, now: time)
            entries.append(TodoEntry(date: Clock.date(time), data: data))
            if data.nextRefreshAt <= time { break }
            time = max(data.nextRefreshAt, time + 60_000)
        }
        WidgetHeartbeat.record(pending: pending, entries: entries.count)
        completion(Timeline(entries: entries, policy: .after(Clock.date(time))))
    }
}

struct TodoWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TodoEntry

    private var rowLimit: Int { family == .systemLarge ? 8 : family == .systemMedium ? 3 : 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("待办 \(entry.data.total)").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.textPrimary)
                Spacer()
                Button(intent: RefreshWidgetsIntent()) {
                    Image(systemName: "arrow.clockwise").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.accent)
                        .frame(width: 26, height: 20)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("刷新")
            }
            if !entry.data.notice.isEmpty {
                Text(entry.data.notice).font(.system(size: 11)).foregroundStyle(Palette.warning).lineLimit(1)
            }
            if entry.data.rows.isEmpty {
                Spacer()
                Text(entry.data.notice.isEmpty ? "暂无待办" : "").font(.system(size: 16)).foregroundStyle(Palette.textSecondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ForEach(entry.data.rows.prefix(rowLimit)) { row in
                    rowView(row)
                }
                Spacer(minLength: 0)
            }
        }
        .containerBackground(for: .widget) { WidgetBackground() }
        .widgetURL(DeepLink.todo)
    }

    @ViewBuilder
    private func rowView(_ row: WidgetRow) -> some View {
        HStack(spacing: 6) {
            Button(intent: CompleteTaskIntent(taskId: row.id, version: row.version)) {
                Image(systemName: "circle").font(.system(size: 18)).foregroundStyle(Palette.accent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("完成任务：\(row.title)")
            if family == .systemSmall {
                content(row)
            } else {
                Link(destination: DeepLink.task(row.id)) { content(row) }
            }
        }
    }

    private func content(_ row: WidgetRow) -> some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 1) {
                if family == .systemLarge {
                    Text(row.group).font(.system(size: 10)).foregroundStyle(Palette.textSecondary)
                }
                Text(row.title).font(.system(size: 14)).foregroundStyle(Palette.textPrimary)
                    .lineLimit(family == .systemSmall ? 1 : 1)
                Text(row.remaining).font(.system(size: 11)).lineLimit(1)
                    .foregroundStyle(row.overdue ? Palette.danger : Palette.textPrimary)
            }
            Spacer(minLength: 0)
            if row.hasNote { Image(systemName: "sparkle").font(.system(size: 12)).foregroundStyle(Palette.accent) }
        }
    }
}

struct TodoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodoWidget", provider: TodoProvider()) { entry in
            TodoWidgetView(entry: entry)
        }
        .configurationDisplayName("待办倒计时")
        .description("查看最近的待办和剩余时间，点圆圈直接完成。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Memo

struct MemoEntry: TimelineEntry {
    let date: Date
    let total: Int
    let ready: Bool
}

struct MemoProvider: TimelineProvider {
    func placeholder(in context: Context) -> MemoEntry { MemoEntry(date: Date(), total: 0, ready: false) }

    func getSnapshot(in context: Context, completion: @escaping (MemoEntry) -> Void) {
        completion(MemoEntry(date: Date(), total: (try? Repository.shared.memoCount()) ?? 0, ready: true))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MemoEntry>) -> Void) {
        let entry = MemoEntry(date: Date(), total: (try? Repository.shared.memoCount()) ?? 0, ready: true)
        completion(Timeline(entries: [entry], policy: .never))
    }
}

struct MemoWidgetView: View {
    let entry: MemoEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("记")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Palette.memoCardSeal)
                .frame(width: 34, height: 34)
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Palette.memoCardSeal, lineWidth: 1.5))
                .rotationEffect(.degrees(-8))
            Spacer(minLength: 0)
            Text(!entry.ready ? "备忘正在呈上…" : entry.total > 0 ? "\(entry.total) 件备忘" : "备忘已空")
                .font(.system(size: 18, weight: .bold)).foregroundStyle(Palette.memoCardText).lineLimit(1)
            Text(!entry.ready ? "请稍候" : entry.total > 0 ? "等朕翻牌" : "朕心甚慰")
                .font(.system(size: 14)).foregroundStyle(Palette.memoCardSecondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { Palette.memoCardBackground }
        .widgetURL(DeepLink.memos)
        .accessibilityLabel(entry.ready ? "备忘录，\(entry.total)条，点击查看" : "正在读取备忘录")
    }
}

struct MemoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MemoWidget", provider: MemoProvider()) { entry in
            MemoWidgetView(entry: entry)
        }
        .configurationDisplayName("备忘")
        .description("显示备忘条数，点击打开备忘录。")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - Today's timetable

struct TimetableEntry: TimelineEntry {
    let date: Date
    let data: TimetableWidgetData
}

struct TimetableProvider: TimelineProvider {
    func placeholder(in context: Context) -> TimetableEntry { TimetableEntry(date: Date(), data: TimetableWidgetData()) }

    private func data(_ time: Int) -> TimetableWidgetData {
        TimetablePlan.widgetData((try? Repository.shared.courses()) ?? [], TimetableStore.load(), time)
    }

    func getSnapshot(in context: Context, completion: @escaping (TimetableEntry) -> Void) {
        let now = nowMs()
        completion(TimetableEntry(date: Clock.date(now), data: data(now)))
    }

    // Finished classes leave the card when they end; a new day starts just after midnight.
    func getTimeline(in context: Context, completion: @escaping (Timeline<TimetableEntry>) -> Void) {
        let courses = (try? Repository.shared.courses()) ?? []
        let settings = TimetableStore.load()
        let start = nowMs()
        var time = start
        var entries: [TimetableEntry] = []
        while entries.count < 8 && time < start + 2 * 86_400_000 {
            let data = TimetablePlan.widgetData(courses, settings, time)
            entries.append(TimetableEntry(date: Clock.date(time), data: data))
            if data.nextRefreshAt <= time { break }
            time = data.nextRefreshAt
        }
        completion(Timeline(entries: entries, policy: .after(Clock.date(time))))
    }
}

struct TimetableWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TimetableEntry

    var body: some View {
        switch family {
        case .systemSmall: compact(limit: 2, showTime: false)
        case .systemMedium: compact(limit: 2, showTime: true)
        default: large
        }
    }

    private var emptyText: String { entry.data.ready ? entry.data.message : "" }

    /// Small and medium sizes: today's remaining classes, one line of name and one of time and room.
    private func compact(limit: Int, showTime: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.data.ready ? entry.data.title : "正在读取课表…")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.8)
            if entry.data.rows.isEmpty {
                Spacer(minLength: 0)
                Text(emptyText).font(.system(size: 15)).foregroundStyle(Palette.textSecondary)
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center)
                Spacer(minLength: 0)
            } else {
                ForEach(entry.data.rows.prefix(limit)) { row in
                    HStack(spacing: 8) {
                        if showTime {
                            VStack(spacing: 1) {
                                Text(row.start).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                                Text(row.end).font(.system(size: 11)).foregroundStyle(Palette.textSecondary)
                            }
                            .frame(width: 42)
                        }
                        RoundedRectangle(cornerRadius: 2).fill(Color(hex: row.color)).frame(width: 4, height: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.name).font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.textPrimary).lineLimit(1)
                            Text(showTime ? "\(row.location) · \(row.teachers)" : "\(row.start) · \(row.location)")
                                .font(.system(size: 11)).foregroundStyle(Palette.textSecondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 5).padding(.horizontal, 8)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityElement(children: .combine)
                }
                if entry.data.rows.count > limit {
                    Text("之后还有 \(entry.data.rows.count - limit) 节").font(.system(size: 11)).foregroundStyle(Palette.textSecondary)
                }
                Spacer(minLength: 0)
            }
        }
        .containerBackground(for: .widget) { WidgetBackground() }
        .widgetURL(DeepLink.timetable)
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.data.ready ? entry.data.title : "正在读取课表…")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.textSecondary).lineLimit(1)
            if entry.data.rows.isEmpty {
                Spacer()
                Text(entry.data.ready ? entry.data.message : "").font(.system(size: 16)).foregroundStyle(Palette.textSecondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ForEach(entry.data.rows.prefix(5)) { row in
                    HStack(spacing: 8) {
                        VStack(spacing: 2) {
                            Text(row.periods).font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.textPrimary)
                            Text(row.start).font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                            Text(row.end).font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                        }
                        .frame(width: 46)
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2).fill(Color(hex: row.color)).frame(width: 4, height: 40)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(row.name).font(.system(size: 16, weight: .bold)).foregroundStyle(Palette.textPrimary).lineLimit(1)
                                Text("上课地点：\(row.location)").font(.system(size: 12)).foregroundStyle(Palette.textSecondary).lineLimit(1)
                                Text("上课老师：\(row.teachers)").font(.system(size: 12)).foregroundStyle(Palette.textSecondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 8).padding(.leading, 8).padding(.trailing, 10)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .accessibilityElement(children: .combine)
                }
                Spacer(minLength: 0)
            }
        }
        .containerBackground(for: .widget) { WidgetBackground() }
        .widgetURL(DeepLink.timetable)
    }
}

struct TimetableWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TimetableWidget", provider: TimetableProvider()) { entry in
            TimetableWidgetView(entry: entry)
        }
        .configurationDisplayName("今日课表")
        .description("显示今天还没上完的课。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
