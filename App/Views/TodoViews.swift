import SwiftUI

// MARK: - To-do list

struct TodoPage: View {
    @EnvironmentObject private var model: AppModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("待办").font(.system(size: 27, weight: .bold)).foregroundStyle(Palette.textPrimary)
                    Text("\(model.pendingCount) 件待办").font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                }
                Spacer()
                Button {
                    model.searchOpen.toggle()
                    if model.searchOpen { searchFocused = true } else { model.search = "" }
                } label: { Image(systemName: "magnifyingglass").font(.system(size: 18)).frame(width: 40, height: 40) }
                    .accessibilityLabel("搜索")
                Menu {
                    Button { model.open(.settings) } label: { Label("设置", systemImage: "gearshape") }
                    Button { model.openTrash() } label: { Label("回收箱", systemImage: "trash") }
                    Button { model.toggleShowCompleted() } label: {
                        Label(model.showCompleted ? "隐藏已完成" : "显示已完成", systemImage: model.showCompleted ? "eye.slash" : "eye")
                    }
                } label: { Image(systemName: "ellipsis.circle").font(.system(size: 20)).frame(width: 40, height: 40) }
                    .accessibilityLabel("更多")
                    .disabled(model.busy)
            }
            .foregroundStyle(Palette.accent)
            if model.searchOpen {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Palette.textSecondary)
                    TextField("搜索标题或备注", text: $model.search).focused($searchFocused).submitLabel(.search)
                    if !model.search.isEmpty {
                        Button { model.search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.textSecondary) }
                    }
                }
                .padding(10)
                .card(Palette.photoSurface, radius: 14)
            }
            if model.restoredHidden {
                Button("任务已恢复，被搜索隐藏 · 查看") { model.search = ""; model.restoredHidden = false }
                    .buttonStyle(PillButtonStyle(fullWidth: true))
            }
            ScrollViewReader { proxy in
                List {
                    if model.rows.isEmpty {
                        Text(model.search.isEmpty ? "暂无待办，记下下一件想做的事" : "没有匹配的任务")
                            .foregroundStyle(Palette.textSecondary).padding(.top, 48).frame(maxWidth: .infinity).clearRow()
                    }
                    ForEach(model.rows) { row in
                        if !row.heading.isEmpty {
                            Text(row.heading).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.textSecondary)
                                .padding(.top, 8).clearRow(top: 2, bottom: 2)
                        } else {
                            TaskRowView(row: row)
                                .id(row.task.id)
                                .clearRow()
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) { model.remove(row.task) } label: { Label("删除", systemImage: "trash") }
                                }
                        }
                    }
                    Color.clear.frame(height: model.undoable != nil ? 170 : 96).clearRow()
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.immediately)
                .onChange(of: model.scrollTarget) { _, target in
                    guard let target else { return }
                    withAnimation { proxy.scrollTo(target, anchor: .center) }
                    model.scrollTarget = nil
                }
            }
        }
    }
}

struct TaskRowView: View {
    @EnvironmentObject private var model: AppModel
    let row: TaskListRow

    private var pending: Bool { row.task.id == model.pendingCompleteId }
    private var done: Bool { row.task.status == 1 || pending }

    private var flags: String {
        var parts: [String] = []
        if row.task.repeatRule != nil { parts.append("重复") }
        if row.task.priority > 0 { parts.append(["", "低优先级", "中优先级", "高优先级"][min(3, row.task.priority)]) }
        if row.task.pinned { parts.append("置顶") }
        return parts.joined(separator: "  ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Button { model.beginComplete(row.task) } label: {
                Image(systemName: done ? "checkmark" : "circle")
                    .font(.system(size: done ? 18 : 22, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 40, height: 40)
                    .background(Palette.tint, in: Circle())
            }
            .buttonStyle(.borderless)
            .disabled(model.busy || row.task.status != 0)
            .accessibilityLabel(pending ? "取消完成：\(row.task.title)" : "完成任务：\(row.task.title)")
            VStack(alignment: .leading, spacing: 7) {
                Text(row.task.title).font(.system(size: 18, weight: .medium)).foregroundStyle(Palette.textPrimary)
                    .lineLimit(2).strikethrough(done)
                if pending {
                    Text("已完成 · 再点一次圆圈取消").font(.system(size: 13)).foregroundStyle(Palette.accent)
                } else if row.starting.isEmpty {
                    Text(row.remaining).font(.system(size: 13))
                        .foregroundStyle(row.task.ddl > 0 && row.task.ddl < model.now && row.task.status == 0 ? Palette.danger : Palette.textSecondary)
                }
                if !flags.isEmpty { Text(flags).font(.system(size: 11)).foregroundStyle(Palette.accent) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if row.task.hasNote {
                Image("note_star").resizable().frame(width: 20, height: 20).accessibilityLabel("有备注")
            }
            if !row.starting.isEmpty && !pending {
                Text(row.starting).font(.system(size: 12)).foregroundStyle(Palette.dateText).lineLimit(1)
            }
        }
        .padding(16)
        .background(row.task.id == model.highlightId ? Palette.tint : Palette.photoSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .opacity(pending ? 0.6 : 1)
        .contentShape(Rectangle())
        .onTapGesture { model.open(.taskDetail(row.task.id)) }
    }
}

// MARK: - Task editor

private enum TaskPicker { case start, deadline, endDate }

struct TaskEditorView: View {
    @EnvironmentObject private var model: AppModel
    let initial: TodoTask

    @State private var title: String
    @State private var note: String
    @State private var noteImages: [NoteImage]
    @State private var hasDate: Bool
    @State private var date: Int
    @State private var deadlineChosen: Bool
    @State private var hasStart: Bool
    @State private var startDate: Int
    @State private var startChosen: Bool
    @State private var reminders: Bool
    @State private var startReminder: Bool
    @State private var offsets: [Int]
    @State private var customOffset = "30"
    @State private var priority: Int
    @State private var pinned: Bool
    @State private var repeatMode: Int
    @State private var interval: String
    @State private var repeatBase: Int
    @State private var weekdays: [Int]
    @State private var monthDay: String
    @State private var endType: Int
    @State private var count: String
    @State private var endDate: Int
    @State private var moreOpen = false
    @State private var error = ""
    @State private var importing = false
    @State private var picker: PickerRequest?
    @State private var confirmCancel = false
    @State private var confirmDelete = false
    @State private var owner = ""
    @State private var baseline = ""

    init(initial: TodoTask) {
        self.initial = initial
        let now = nowMs()
        _title = State(initialValue: initial.title)
        _note = State(initialValue: initial.note)
        _noteImages = State(initialValue: initial.noteImages)
        _hasDate = State(initialValue: initial.id.isEmpty ? true : initial.ddl > 0)
        _deadlineChosen = State(initialValue: initial.ddl > 0)
        var deadline = initial.ddl > 0 ? initial.ddl : now
        if initial.isAllDay && initial.ddl > 0 {
            let p = Clock.parts(initial.ddl)
            deadline = Clock.make(p.year, p.month, p.day, 23, 59)
        }
        _date = State(initialValue: deadline)
        _hasStart = State(initialValue: initial.startAt > 0)
        _startDate = State(initialValue: initial.startAt > 0 ? initial.startAt : floorDiv(now, 60_000) * 60_000)
        _startChosen = State(initialValue: initial.startAt > 0)
        _reminders = State(initialValue: initial.reminderEnabled)
        _startReminder = State(initialValue: initial.startReminderEnabled)
        _offsets = State(initialValue: initial.reminderOffsets)
        _priority = State(initialValue: initial.priority)
        _pinned = State(initialValue: initial.pinned)
        let weekday = (Clock.parts(deadline).weekday + 6) % 7 + 1
        if let rule = initial.repeatRule {
            _repeatMode = State(initialValue: (["daily", "weekly", "monthly", "custom"].firstIndex(of: rule.freq) ?? 0) + 1)
            _interval = State(initialValue: String(rule.interval))
            _repeatBase = State(initialValue: rule.base == "ddl" ? 0 : 1)
            _weekdays = State(initialValue: rule.byWeekday)
            _monthDay = State(initialValue: String(rule.byMonthDay))
            _endType = State(initialValue: ["never", "date", "count"].firstIndex(of: rule.endType) ?? 0)
            _endDate = State(initialValue: rule.endDate > 0 ? rule.endDate : deadline)
            _count = State(initialValue: String(rule.count > 0 ? rule.count : 10))
        } else {
            _repeatMode = State(initialValue: 0)
            _interval = State(initialValue: "1")
            _repeatBase = State(initialValue: 0)
            _weekdays = State(initialValue: [weekday])
            _monthDay = State(initialValue: String(Clock.parts(deadline).day))
            _endType = State(initialValue: 0)
            _endDate = State(initialValue: deadline)
            _count = State(initialValue: "10")
        }
    }

    private var fingerprint: String {
        [title, note, noteImages.map { $0.id }.joined(separator: ","), String(hasDate), String(deadlineChosen), String(date), String(hasStart),
         String(startDate), String(reminders), String(startReminder), String(priority), String(pinned), String(repeatMode), interval,
         String(repeatBase), weekdays.map(String.init).joined(separator: ","), monthDay, String(endType), count, String(endDate),
         offsets.map(String.init).joined(separator: ",")].joined(separator: "|")
    }

    private var dirty: Bool { importing || fingerprint != baseline }

    private var canOfferStartReminder: Bool { hasDate && hasStart && startDate > model.now }

    private var moreSummary: String {
        var parts: [String] = []
        if hasDate && reminders && (!offsets.isEmpty || startReminder) { parts.append("有提醒") }
        if repeatMode > 0 { parts.append(["", "每天", "每周", "每月", "每 N 天"][repeatMode]) }
        if priority > 0 { parts.append("\(["", "低", "中", "高"][priority])优先级") }
        if pinned { parts.append("置顶") }
        return parts.isEmpty ? "提醒、重复、优先级、置顶" : parts.joined(separator: " · ")
    }

    private func offsetBinding(_ offset: Int) -> Binding<Bool> {
        Binding(get: { offsets.contains(offset) }, set: { enabled in
            do {
                offsets = enabled ? try ReminderPlan.normalize(offsets + [offset]) : offsets.filter { $0 != offset }
                error = ""
            } catch { self.error = errorText(error) }
        })
    }

    private func choose(_ kind: TaskPicker) {
        switch kind {
        case .start:
            picker = PickerRequest(initial: startDate, dateOnly: false) { value in startDate = value; startChosen = true }
        case .deadline:
            picker = PickerRequest(initial: date, dateOnly: false) { value in date = value; deadlineChosen = true }
        case .endDate:
            picker = PickerRequest(initial: endDate, dateOnly: true) { value in endDate = value }
        }
    }

    private func submit() {
        var inMore = false
        do {
            var task = initial
            task.title = title.trimmed
            if task.title.isEmpty { throw AppError("请填写任务标题") }
            task.note = note
            task.noteImages = noteImages
            if hasDate && !deadlineChosen { throw AppError("请选择截止日期和时间") }
            task.ddl = hasDate ? date : 0
            task.isAllDay = false
            task.startAt = hasDate && hasStart ? startDate : 0
            if task.startAt > 0 && task.startAt >= task.ddl { throw AppError("开始时间必须早于截止时间") }
            task.reminderEnabled = hasDate && reminders
            task.startReminderEnabled = task.reminderEnabled && startReminder && hasDate && hasStart && startDate > nowMs()
            task.priority = priority
            task.pinned = pinned
            task.repeatRule = nil
            task.reminderOffsets = task.reminderEnabled ? try ReminderPlan.normalize(offsets) : []
            inMore = true
            if repeatMode > 0 {
                if !hasDate { throw AppError("重复任务需要截止日期") }
                var rule = RepeatRule()
                rule.freq = ["daily", "weekly", "monthly", "custom"][repeatMode - 1]
                rule.interval = Int(interval) ?? 0
                rule.byWeekday = weekdays
                rule.byMonthDay = Int(monthDay) ?? 0
                rule.base = repeatBase == 0 ? "ddl" : "complete"
                rule.endType = ["never", "date", "count"][endType]
                rule.endDate = endDate
                rule.count = Int(count) ?? 0
                rule.doneCount = initial.repeatRule?.doneCount ?? 0
                try DateUtil.validateRepeat(rule)
                if rule.endType == "count" && (rule.count < rule.doneCount || (task.status == 0 && rule.count == rule.doneCount)) {
                    throw AppError("总次数必须大于待办任务的已完成次数")
                }
                if rule.endType == "date" && DateUtil.dayEnd(rule.endDate) < task.ddl { throw AppError("结束日期不能早于截止日期") }
                task.repeatRule = rule
            }
            error = ""
            Task { await model.saveTask(task) }
        } catch {
            self.error = errorText(error)
            if inMore { moreOpen = true }
        }
    }

    var body: some View {
        Form {
            if !error.isEmpty || !model.error.isEmpty {
                Section { ErrorBanner(text: error.isEmpty ? model.error : error) }
            }
            Section {
                TextField("想要完成什么？", text: $title)
                    .accessibilityLabel("任务标题")
                TextField("添加备注（可选）", text: $note, axis: .vertical)
                    .lineLimit(3...10)
                    .accessibilityLabel("任务备注")
                NoteImagesView(images: noteImages, editable: true) { id in noteImages.removeAll { $0.id == id } }
                AddImagesButton(images: $noteImages, owner: owner, importing: $importing, error: $error) {
                    Label(importing ? "添加中…" : "添加图片", systemImage: "photo.on.rectangle")
                }
            }
            Section {
                Toggle("设置开始时间", isOn: $hasStart)
                    .onChange(of: hasStart) { _, value in
                        if value {
                            hasDate = true
                            if !startChosen { startDate = floorDiv(nowMs(), 60_000) * 60_000; startChosen = true }
                        }
                    }
                if hasStart && hasDate {
                    Button(DateUtil.formatDateTime(startDate)) { choose(.start) }
                }
                Toggle("设置截止日期", isOn: $hasDate)
                    .onChange(of: hasDate) { _, value in if !value { hasStart = false } }
                if hasDate {
                    Button(deadlineChosen ? DateUtil.formatDateTime(date) : "待选择") { choose(.deadline) }
                }
            }
            Section {
                DisclosureGroup(isExpanded: $moreOpen) {
                    moreOptions
                } label: {
                    HStack {
                        Text("更多选项")
                        Spacer()
                        Text(moreSummary).font(.system(size: 13)).foregroundStyle(Palette.textSecondary).lineLimit(1)
                    }
                }
            }
            if !initial.id.isEmpty {
                Section {
                    Button("删除任务", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .disabled(model.busy)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .pageChrome(initial.id.isEmpty ? "新建任务" : "编辑任务")
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { if dirty { confirmCancel = true } else { model.back() } }.disabled(model.busy || importing)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(model.busy ? "保存中" : "保存") { submit() }.disabled(model.busy || importing).fontWeight(.semibold)
            }
        }
        .sheet(item: $picker) { request in DatePickerSheet(request: request, weekStart: model.settings.weekStartDay) }
        .confirmationDialog("有尚未保存的修改", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("放弃并返回", role: .destructive) { model.editorDirty = false; model.back() }
            Button("继续编辑", role: .cancel) {}
        } message: { Text("继续编辑，或放弃修改并返回。") }
        .alert("移入回收箱？", isPresented: $confirmDelete) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { model.remove(initial) }
        } message: { Text("任务保留 7 天，可恢复；日历完成记录会一直保留。") }
        .onAppear {
            if owner.isEmpty { owner = Attachments.pin(noteImages.map { $0.id }) }
            if baseline.isEmpty { baseline = fingerprint }
        }
        .onDisappear { Attachments.release(owner) }
        .onChange(of: fingerprint) { _, _ in model.editorDirty = dirty }
    }

    @ViewBuilder
    private var moreOptions: some View {
        if hasDate {
            Toggle("提醒时间", isOn: $reminders)
            if reminders {
                if canOfferStartReminder { Toggle("任务开始时", isOn: $startReminder) }
                Toggle("到期时", isOn: offsetBinding(0))
                Toggle("提前 1 小时", isOn: offsetBinding(60))
                Toggle("提前 1 天", isOn: offsetBinding(1440))
                HStack {
                    TextField("提前分钟数", text: $customOffset).keyboardType(.numberPad)
                    Button("添加") {
                        do {
                            guard let value = Int(customOffset.trimmed) else { throw AppError("请输入提前分钟数") }
                            offsets = try ReminderPlan.normalize(offsets + [value])
                            error = ""
                        } catch { self.error = errorText(error) }
                    }
                    .buttonStyle(.borderless)
                }
                ForEach(offsets.filter { ![0, 60, 1440].contains($0) }, id: \.self) { offset in
                    Button { offsets.removeAll { $0 == offset } } label: {
                        HStack { Text(ReminderPlan.label(offset)); Spacer(); Image(systemName: "xmark.circle.fill") }
                    }
                }
            }
            Text("通知权限未开启或提醒发布失败时，任务仍会保存，并提示重试。").font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
        }
        Picker("优先级", selection: $priority) {
            Text("无").tag(0); Text("低").tag(1); Text("中").tag(2); Text("高").tag(3)
        }
        Toggle("置顶任务", isOn: $pinned)
        Picker("重复", selection: $repeatMode) {
            Text("不重复").tag(0); Text("每天").tag(1); Text("每周").tag(2); Text("每月").tag(3); Text("每 N 天").tag(4)
        }
        .onChange(of: repeatMode) { _, value in if value > 0 { hasDate = true } }
        if repeatMode > 0 {
            HStack {
                Text("每")
                TextField("N", text: $interval).keyboardType(.numberPad).multilineTextAlignment(.center).frame(width: 60)
                Text(repeatMode == 2 ? "周" : repeatMode == 3 ? "个月" : "天")
                Spacer()
            }
            if repeatMode == 2 {
                HStack(spacing: 4) {
                    ForEach(model.settings.weekStartDay == 0 ? [7, 1, 2, 3, 4, 5, 6] : [1, 2, 3, 4, 5, 6, 7], id: \.self) { day in
                        Chip(label: ["一", "二", "三", "四", "五", "六", "日"][day - 1], selected: weekdays.contains(day), height: 32) {
                            if weekdays.contains(day) { weekdays.removeAll { $0 == day } } else { weekdays.append(day) }
                        }
                    }
                }
            }
            if repeatMode == 3 {
                HStack {
                    Text("每月几号")
                    TextField("1–31", text: $monthDay).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                Text("当月没有该日期时，安排在月末").font(.system(size: 13)).foregroundStyle(Palette.textSecondary)
            }
            Picker("推进方式", selection: $repeatBase) {
                Text("按截止日期推进").tag(0); Text("按完成日期推进").tag(1)
            }
            Picker("结束", selection: $endType) {
                Text("永不结束").tag(0); Text("在指定日期结束").tag(1); Text("完成指定次数结束").tag(2)
            }
            if endType == 1 {
                Button("结束于 \(DateUtil.formatDate(endDate))") { choose(.endDate) }
            }
            if endType == 2 {
                HStack {
                    Text("总次数（包含首次）")
                    TextField("10", text: $count).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
            }
        }
    }
}

// MARK: - Task detail

struct TaskDetailView: View {
    @EnvironmentObject private var model: AppModel
    let taskId: String

    var body: some View {
        Group {
            if let task = model.tasks.first(where: { $0.id == taskId }) {
                ScrollView {
                    VStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 20) {
                            Text(task.title).font(.system(size: 28, weight: .bold)).foregroundStyle(Palette.textPrimary)
                            Text(task.status == 1 ? "已完成" : task.startAt > model.now ? DateUtil.formatStart(task.startAt, model.now) :
                                    DateUtil.formatRemainTime(task.ddl, task.isAllDay, model.now))
                                .font(.system(size: 18)).foregroundStyle(Palette.accent)
                            if task.startAt > 0 { Text("开始：\(DateUtil.formatDateTime(task.startAt))").foregroundStyle(Palette.textSecondary) }
                            if task.ddl > 0 {
                                Text("截止：\(DateUtil.formatDate(task.ddl)) \(task.isAllDay ? "全天" : DateUtil.formatTime(task.ddl))").foregroundStyle(Palette.textSecondary)
                            }
                            if task.status == 1 && task.completedAt > 0 { Text("完成：\(DateUtil.formatDateTime(task.completedAt))").foregroundStyle(Palette.textSecondary) }
                            Text(["无优先级", "低优先级", "中优先级", "高优先级"][min(3, task.priority)])
                            if let rule = task.repeatRule { Text("重复任务 · 已完成 \(rule.doneCount) 次") }
                            if !task.note.trimmed.isEmpty {
                                Text(task.note).font(.system(size: 16)).foregroundStyle(Palette.textSecondary).textSelection(.enabled)
                            } else if task.noteImages.isEmpty {
                                Text("没有备注").foregroundStyle(Palette.textSecondary)
                            }
                            NoteImagesView(images: task.noteImages)
                            if task.reminderEnabled && (!task.reminderOffsets.isEmpty || task.startReminderEnabled) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("已设置的提醒时间").fontWeight(.medium)
                                    if task.startReminderEnabled { Text("任务开始时").foregroundStyle(Palette.textSecondary) }
                                    ForEach(task.reminderOffsets, id: \.self) { Text(ReminderPlan.label($0)).foregroundStyle(Palette.textSecondary) }
                                }
                            }
                        }
                        .foregroundStyle(Palette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .card()
                        Button(task.status == 1 ? "取消完成" : "标记完成") {
                            if task.status == 1 { model.reopen(task) } else { model.complete(task) }
                        }
                        .buttonStyle(PillButtonStyle(fullWidth: true, height: 48))
                        .disabled(model.busy)
                    }
                    .padding(16)
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button("编辑") { model.open(.taskEditor(task)) }.disabled(model.busy)
                    }
                }
            } else {
                Text("任务已移入回收箱或不存在").foregroundStyle(Palette.textSecondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .pageChrome("任务详情")
    }
}

// MARK: - Trash

struct TrashView: View {
    @EnvironmentObject private var model: AppModel
    @State private var choosing = false
    @State private var checked: Set<String> = []
    @State private var confirmPurge: [TodoTask]?
    @State private var confirmRestore: [TodoTask]?

    private var selected: [TodoTask] { model.trash.filter { checked.contains($0.id) } }

    private func daysLeft(_ task: TodoTask) -> Int {
        max(0, ceilDiv(task.deletedAt + Repository.retentionMs - nowMs(), 86_400_000))
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(choosing ? "点击任务卡片选择" : "任务保留 7 天；清理不会删除日历中的完成日志。")
                    .font(.system(size: 13)).foregroundStyle(Palette.textSecondary)
                Spacer()
                if choosing {
                    Button(checked.count == model.trash.count ? "取消全选" : "全选") {
                        checked = checked.count == model.trash.count ? [] : Set(model.trash.map { $0.id })
                    }
                    .disabled(model.trash.isEmpty)
                } else {
                    Button("清空") { confirmPurge = model.trash }.foregroundStyle(Palette.danger).disabled(model.trash.isEmpty)
                }
            }
            .padding(.horizontal, 16)
            if model.trash.isEmpty {
                Text("回收箱是空的").foregroundStyle(Palette.textSecondary).padding(.top, 40)
                Spacer()
            } else {
                List {
                    ForEach(model.trash) { task in
                        HStack(spacing: 12) {
                            if choosing {
                                Image(systemName: checked.contains(task.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 22)).foregroundStyle(Palette.dateText)
                            }
                            VStack(alignment: .leading, spacing: 10) {
                                Text(task.title).font(.system(size: 18)).foregroundStyle(Palette.textPrimary)
                                Text("\(DateUtil.dayKey(task.deletedAt)) 删除 · \(daysLeft(task)) 天后清理")
                                    .font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                                if !choosing {
                                    HStack(spacing: 12) {
                                        Button("恢复") { model.restore([task]) }.buttonStyle(PillButtonStyle(height: 36))
                                        Button("永久删除") { confirmPurge = [task] }
                                            .buttonStyle(PillButtonStyle(foreground: Palette.danger, height: 36))
                                    }
                                    .disabled(model.busy)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(16)
                        .card(radius: 16)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard choosing else { return }
                            if checked.contains(task.id) { checked.remove(task.id) } else { checked.insert(task.id) }
                        }
                        .clearRow()
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 16)
            }
            if choosing {
                HStack(spacing: 12) {
                    Button("恢复已选 \(checked.count) 项") { confirmRestore = selected }
                        .buttonStyle(PillButtonStyle(fullWidth: true)).disabled(checked.isEmpty || model.busy)
                    Button("永久删除 \(checked.count) 项") { confirmPurge = selected }
                        .buttonStyle(PillButtonStyle(background: Palette.dangerBackground, foreground: Palette.danger, fullWidth: true))
                        .disabled(checked.isEmpty || model.busy)
                }
                .padding(16)
            }
        }
        .pageChrome(choosing ? "已选 \(checked.count) 项" : "回收箱")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(choosing ? "取消" : "选择") { choosing.toggle(); checked = [] }
                    .disabled(model.busy || (!choosing && model.trash.isEmpty))
            }
        }
        .onChange(of: model.trash) { _, items in
            checked = checked.filter { id in items.contains { $0.id == id } }
            if items.isEmpty { choosing = false }
        }
        .alert("永久删除 \(confirmPurge?.count ?? 0) 项任务？", isPresented: Binding(get: { confirmPurge != nil }, set: { if !$0 { confirmPurge = nil } })) {
            Button("取消", role: .cancel) {}
            Button("永久删除", role: .destructive) { if let items = confirmPurge { model.purge(items); checked = [] } }
        } message: { Text("任务本体将无法恢复。日历完成记录和其中的图片仍会保留。") }
        .alert("恢复 \(confirmRestore?.count ?? 0) 项任务？", isPresented: Binding(get: { confirmRestore != nil }, set: { if !$0 { confirmRestore = nil } })) {
            Button("取消", role: .cancel) {}
            Button("恢复") { if let items = confirmRestore { model.restore(items); checked = [] } }
        } message: { Text("任务将恢复到删除前的状态，并保留备注、图片和时间。") }
    }
}
