import SwiftUI

// MARK: - Month view (shows completion records only, by design)

struct CompletionCalendarView: View {
    @EnvironmentObject private var model: AppModel
    @State private var month = CalendarPlan.monthStart(nowMs())
    @State private var logs: [CompletionLog] = []
    @State private var selectedDay = ""
    @State private var error = ""
    @State private var dragX: CGFloat = 0

    private var weekStart: Int { model.settings.weekStartDay }
    private var labels: [String] { weekStart == 1 ? ["一", "二", "三", "四", "五", "六", "日"] : ["日", "一", "二", "三", "四", "五", "六"] }

    private func reload() {
        let first = CalendarPlan.days(CalendarPlan.month(month, -1), weekStart, [])
        let last = CalendarPlan.days(CalendarPlan.month(month, 1), weekStart, [])
        guard let from = first.first?.key, let to = last.last?.key else { return }
        do { logs = try Repository.shared.history(from: from, to: to); error = "" }
        catch { self.error = "记录读取失败，请重试" }
    }

    private func apply(_ next: Int) {
        let year = Clock.parts(next).year
        guard year >= 1970 && year <= 2100 else { return }
        month = next
        selectedDay = CalendarPlan.defaultSelection(next, nowMs())
        reload()
    }

    var body: some View {
        let p = Clock.parts(month)
        let days = CalendarPlan.days(month, weekStart, logs)
        let rows = max(1, days.count / 7)
        let today = DateUtil.dayKey(nowMs())
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("\(String(p.year))年\(p.month)月").font(.system(size: 23, weight: .bold)).foregroundStyle(Palette.textPrimary)
                Spacer()
                Button { apply(CalendarPlan.month(month, -1)) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(PillButtonStyle(height: 36)).accessibilityLabel("上个月")
                Button("今天") { apply(CalendarPlan.monthStart(nowMs())) }.buttonStyle(PillButtonStyle(height: 36))
                Button { apply(CalendarPlan.month(month, 1)) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(PillButtonStyle(height: 36)).accessibilityLabel("下个月")
            }
            if !error.isEmpty { Button(error) { reload() }.foregroundStyle(Palette.danger) }
            HStack(spacing: 0) {
                ForEach(labels, id: \.self) { label in
                    Text(label).font(.system(size: 14)).foregroundStyle(Palette.accent).frame(maxWidth: .infinity)
                }
            }
            GeometryReader { geometry in
                let cellHeight = max(56, geometry.size.height / CGFloat(rows))
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(0..<rows, id: \.self) { week in
                            HStack(spacing: 0) {
                                ForEach(days[(week * 7)..<(week * 7 + 7)]) { day in
                                    cell(day, today: today, height: cellHeight)
                                }
                            }
                        }
                    }
                    .offset(x: dragX)
                }
                .scrollDisabled(cellHeight * CGFloat(rows) <= geometry.size.height + 1)
            }
            .simultaneousGesture(DragGesture(minimumDistance: 12)
                .onChanged { value in
                    if abs(value.translation.width) > abs(value.translation.height) * 1.3 { dragX = value.translation.width }
                }
                .onEnded { value in
                    let width = value.translation.width
                    withAnimation(.easeOut(duration: 0.2)) { dragX = 0 }
                    if abs(width) > 60 && abs(width) > abs(value.translation.height) * 1.3 {
                        apply(CalendarPlan.month(month, width < 0 ? 1 : -1))
                    }
                })
            Color.clear.frame(height: 4)
        }
        .onAppear {
            if selectedDay.isEmpty { selectedDay = CalendarPlan.defaultSelection(month, nowMs()) }
            reload()
        }
        .onChange(of: model.historyRevision) { _, _ in reload() }
        .onChange(of: model.settings.weekStartDay) { _, _ in reload() }
    }

    private func cell(_ day: CalendarDay, today: String, height: CGFloat) -> some View {
        VStack(spacing: 4) {
            Text("\(day.number)")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(day.inMonth ? Palette.textPrimary : Palette.textTertiary)
                .frame(width: 30, height: 30)
                .background(day.key == today ? Palette.tint : .clear, in: Circle())
            ForEach(day.logs.prefix(2)) { log in
                Text(log.snapshot.title)
                    .font(.system(size: 11)).lineLimit(1)
                    .foregroundStyle(Palette.textPrimary)
                    .padding(.horizontal, 3).padding(.vertical, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.tint, in: RoundedRectangle(cornerRadius: 3))
            }
            if day.logs.count > 2 {
                Text("还有\(day.logs.count - 2)条").font(.system(size: 10)).foregroundStyle(Palette.accent)
            }
            Spacer(minLength: 0)
        }
        .padding(3)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .top)
        .background(Palette.calendarSurface)
        .overlay(Rectangle().stroke(day.key == selectedDay ? Palette.accent : Palette.pageBackground, lineWidth: day.key == selectedDay ? 1 : 0.5))
        .contentShape(Rectangle())
        .onTapGesture {
            selectedDay = day.key
            model.open(.calendarDay(day.key))
        }
    }
}

// MARK: - One day's records

struct CalendarDayView: View {
    @EnvironmentObject private var model: AppModel
    let day: String
    @State private var logs: [CompletionLog] = []
    @State private var choosing = false
    @State private var checked: Set<String> = []
    @State private var confirm: [String]?
    @State private var error = ""

    private func reload() {
        do {
            logs = try Repository.shared.history(from: day, to: day)
            checked = checked.filter { id in logs.contains { $0.id == id } }
            error = ""
        } catch { self.error = "记录读取失败，请重试" }
    }

    var body: some View {
        VStack(spacing: 12) {
            if !error.isEmpty { Button(error) { reload() }.foregroundStyle(Palette.danger) }
            if logs.isEmpty {
                Text("这天还没有完成记录").foregroundStyle(Palette.textSecondary).padding(.top, 48)
                Spacer()
            } else {
                List {
                    ForEach(logs) { log in
                        HStack(spacing: 10) {
                            if choosing {
                                Image(systemName: checked.contains(log.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 22)).foregroundStyle(Palette.dateText)
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                Text(log.snapshot.title).font(.system(size: 18)).foregroundStyle(Palette.textPrimary)
                                Text("\(DateUtil.formatTime(log.completedAt)) 完成  ›").font(.system(size: 13)).foregroundStyle(Palette.textSecondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(16)
                        .card(radius: 16)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if choosing {
                                if checked.contains(log.id) { checked.remove(log.id) } else { checked.insert(log.id) }
                            } else {
                                model.open(.history(log.id))
                            }
                        }
                        .clearRow()
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            if choosing {
                HStack(spacing: 12) {
                    Button(checked.count == logs.count ? "取消全选" : "全选当天") {
                        checked = checked.count == logs.count ? [] : Set(logs.map { $0.id })
                    }
                    .buttonStyle(PillButtonStyle())
                    Button("删除已选 \(checked.count) 条") { confirm = Array(checked) }
                        .buttonStyle(PillButtonStyle(background: Palette.dangerBackground, foreground: Palette.danger, fullWidth: true))
                        .disabled(checked.isEmpty || model.busy)
                }
            }
        }
        .padding(16)
        .pageChrome(day)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(choosing ? "取消" : "选择") { choosing.toggle(); checked = [] }
                    .disabled(model.busy || (!choosing && logs.isEmpty))
            }
        }
        .onAppear { reload() }
        .onChange(of: model.historyRevision) { _, _ in reload() }
        .alert("删除 \(confirm?.count ?? 0) 条完成记录？", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                if let ids = confirm, model.deleteHistory(ids) { checked = []; choosing = false; reload() }
            }
        } message: { Text("只删除所选历史，无法恢复；待办任务及其完成状态不受影响。") }
    }
}

// MARK: - One record

struct HistoryDetailView: View {
    @EnvironmentObject private var model: AppModel
    let logId: String
    @State private var log: CompletionLog?
    @State private var loaded = false
    @State private var confirm = false

    var body: some View {
        Group {
            if let log {
                ScrollView {
                    VStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 20) {
                            Text(log.snapshot.title).font(.system(size: 26, weight: .bold))
                            Text("✓ 完成于 \(DateUtil.formatDateTime(log.completedAt))").foregroundStyle(Palette.accent)
                            Text("归档日期：\(log.completedDay)").font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                            if log.snapshot.startAt > 0 { Text("当次开始：\(DateUtil.formatDateTime(log.snapshot.startAt))") }
                            Text(log.ddlAt > 0 ? "当次截止：\(DateUtil.formatDate(log.ddlAt)) \(log.snapshot.isAllDay ? "全天" : DateUtil.formatTime(log.ddlAt))" : "无截止日期")
                            Text(["无优先级", "低优先级", "中优先级", "高优先级"][min(3, log.snapshot.priority)])
                            if let rule = log.snapshot.repeatRule { Text(DateUtil.repeatLabel(rule)).font(.system(size: 14)) }
                            if !log.snapshot.note.trimmed.isEmpty {
                                Text(log.snapshot.note).font(.system(size: 17)).textSelection(.enabled)
                            } else if log.snapshot.noteImages.isEmpty {
                                Text("没有备注")
                            }
                            NoteImagesView(images: log.snapshot.noteImages)
                            Text("保留完成时的内容，不随后续编辑或删除改变。").font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                        }
                        .foregroundStyle(Palette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .card()
                        Button("删除这条记录") { confirm = true }
                            .buttonStyle(PillButtonStyle(background: Palette.dangerBackground, foreground: Palette.danger, fullWidth: true))
                            .disabled(model.busy)
                    }
                    .padding(16)
                }
            } else if loaded {
                Text("这条记录已删除").foregroundStyle(Palette.textSecondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .pageChrome("完成记录")
        .onAppear {
            log = try? Repository.shared.historyDetail(logId)
            loaded = true
        }
        .alert("删除这条完成记录？", isPresented: $confirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { if model.deleteHistory([logId]) { model.back() } }
        } message: { Text("只删除这条历史，无法恢复；待办任务及其完成状态不受影响。") }
    }
}
