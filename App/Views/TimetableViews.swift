import PhotosUI
import SwiftUI

private let rowHeight: CGFloat = 56
private let leftWidth: CGFloat = 44

// MARK: - Week view

struct TimetablePage: View {
    @EnvironmentObject private var model: AppModel
    @State private var viewWeek = 1
    @State private var plusCell: (day: Int, period: Int)?
    @State private var selected: CourseOccurrence?
    @State private var showWeeks = false
    @State private var swipeOffset: CGFloat = 0
    @State private var message = ""
    @State private var scrollRequest = 0

    private var settings: TimetableSettings { model.timetableSettings }
    private var firstMonday: String {
        TimetablePlan.parseDay(settings.firstMonday) != nil ? settings.firstMonday : TimetablePlan.firstMondayFor(1, model.now)
    }
    private var currentWeek: Int { TimetablePlan.weekOf(model.now, firstMonday) }
    private var homeWeek: Int { TimetablePlan.viewWeek(currentWeek, settings.maxWeeks) }
    private var periods: [PeriodTime] { TimetablePlan.periodsOrDefault(settings) }

    private var banner: String {
        if TimetablePlan.parseDay(settings.firstMonday) == nil { return "还没有设置当前周，暂按本周为第 1 周显示 · 点此设置" }
        if currentWeek < 1 { return "还有 \(TimetablePlan.daysUntil(model.now, settings.firstMonday)) 天开学" }
        if currentWeek > settings.maxWeeks { return "本学期已结束" }
        return ""
    }

    private func opened() {
        viewWeek = homeWeek
        plusCell = nil
        message = ""
        scrollRequest += 1
    }

    private func openNew(day: Int, period: Int) {
        var course = Course()
        course.slots = [CourseSlot(id: newId(), day: day, startPeriod: period, endPeriod: min(TimetablePlan.periodCount, period + 1),
                                   weeks: [viewWeek], location: "")]
        plusCell = nil
        model.open(.courseEditor(course))
    }

    private func endDrag(_ value: DragGesture.Value) {
        let dx = value.translation.width
        guard abs(dx) > abs(value.translation.height) * 1.3 else {
            withAnimation(.easeOut(duration: 0.18)) { swipeOffset = 0 }
            return
        }
        let velocity = value.predictedEndTranslation.width - dx
        let direction = dx <= -60 || velocity <= -300 ? 1 : dx >= 60 || velocity >= 300 ? -1 : 0
        let target = viewWeek + direction
        if direction == 0 || target < 1 || target > settings.maxWeeks {
            withAnimation(.easeOut(duration: 0.18)) { swipeOffset = 0 }
            return
        }
        withAnimation(.easeIn(duration: 0.14)) { swipeOffset = CGFloat(-direction) * 420 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            viewWeek = target
            swipeOffset = CGFloat(direction) * 420
            withAnimation(.easeOut(duration: 0.18)) { swipeOffset = 0 }
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Text("课表").font(.system(size: 27, weight: .bold)).foregroundStyle(Palette.textPrimary)
                    Spacer()
                    if !model.courses.isEmpty {
                        Button { showWeeks = true } label: {
                            HStack(spacing: 4) {
                                Text("第 \(viewWeek) 周").font(.system(size: 15, weight: .medium))
                                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(Palette.dateText).padding(.horizontal, 14).frame(height: 38)
                            .background(Palette.dateControl, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("第 \(viewWeek) 周，点击选择周次")
                    }
                    Menu {
                        Button { openNew(day: TimetablePlan.weekdayOf(model.now), period: 1) } label: { Label("新建课程", systemImage: "plus") }
                        Button { model.open(.timetableImport) } label: { Label("导入课表", systemImage: "photo") }
                        Button { model.open(.timetableSettings) } label: { Label("课表设置", systemImage: "gearshape") }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.system(size: 20)).foregroundStyle(Palette.accent).frame(width: 40, height: 40)
                    }
                    .accessibilityLabel("课表菜单")
                    .disabled(model.busy)
                }
                if !banner.isEmpty {
                    Text(banner).font(.system(size: 12)).foregroundStyle(Palette.warning).frame(maxWidth: .infinity, alignment: .leading)
                        .onTapGesture { if TimetablePlan.parseDay(settings.firstMonday) == nil { model.open(.timetableSettings) } }
                }
                if model.courses.isEmpty {
                    emptyState
                    Spacer()
                } else {
                    GeometryReader { geometry in
                        let column = max(30, (geometry.size.width - leftWidth) / 7)
                        VStack(spacing: 0) {
                            header(column)
                            grid(column)
                        }
                        .offset(x: swipeOffset)
                        .simultaneousGesture(DragGesture(minimumDistance: 16)
                            .onChanged { value in
                                guard abs(value.translation.width) > abs(value.translation.height) * 1.3 else { return }
                                plusCell = nil
                                let target = viewWeek + (value.translation.width < 0 ? 1 : -1)
                                swipeOffset = target < 1 || target > settings.maxWeeks ? value.translation.width * 0.25 : value.translation.width
                            }
                            .onEnded { endDrag($0) })
                    }
                    .clipped()
                }
            }
            if !model.courses.isEmpty && viewWeek != homeWeek {
                Button("切回本周") { viewWeek = homeWeek; plusCell = nil }
                    .buttonStyle(PillButtonStyle(background: Palette.dateText, foreground: .white))
                    .padding(.trailing, 4)
                    .padding(.bottom, model.undoable != nil ? 84 : 12)
            }
        }
        .onAppear { opened() }
        .onChange(of: model.timetableOpenSignal) { _, _ in opened() }
        .sheet(isPresented: $showWeeks) {
            WeekPickerSheet(maxWeeks: settings.maxWeeks, selected: viewWeek, current: currentWeek) { viewWeek = $0 }
                .presentationDetents([.medium])
        }
        .sheet(item: Binding(get: { selected.map { OccurrenceItem(occurrence: $0) } }, set: { selected = $0?.occurrence })) { item in
            CourseDetailSheet(occurrence: item.occurrence, week: viewWeek, currentWeek: currentWeek, periods: periods) {
                selected = nil
                let course = item.occurrence.course
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { model.open(.courseEditor(course)) }
            } onCancelWeek: {
                if model.cancelCourseWeek(item.occurrence.course, slotId: item.occurrence.slot.id, week: viewWeek) { selected = nil }
            }
            .presentationDetents([.medium])
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Text("还没有课表").font(.system(size: 22, weight: .bold)).foregroundStyle(Palette.textPrimary)
            Text("导入一张教务系统的课表截图，或者手动添加课程。").font(.system(size: 14)).foregroundStyle(Palette.textSecondary)
            Button("导入课表") { model.open(.timetableImport) }
                .buttonStyle(PillButtonStyle(background: Palette.dateText, foreground: .white, fullWidth: true, height: 48))
            Button("手动添加课程") { openNew(day: TimetablePlan.weekdayOf(model.now), period: 1) }
                .buttonStyle(PillButtonStyle(fullWidth: true, height: 46))
            Button("课表设置") { model.open(.timetableSettings) }
                .buttonStyle(PillButtonStyle(fullWidth: true, height: 46))
        }
        .padding(20)
        .card(radius: 22)
        .padding(.top, 24)
    }

    private func header(_ column: CGFloat) -> some View {
        let dates = TimetablePlan.weekDates(firstMonday, viewWeek)
        return HStack(spacing: 0) {
            Text("\(Clock.parts(dates[0]).month)月").font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.textPrimary)
                .frame(width: leftWidth)
            ForEach(Array(dates.enumerated()), id: \.offset) { index, time in
                let p = Clock.parts(time)
                VStack(spacing: 2) {
                    Text(String(TimetablePlan.weekdayName(index + 1).dropFirst())).font(.system(size: 13)).foregroundStyle(Palette.textSecondary)
                    Text(p.day == 1 && index > 0 ? "\(p.month)月" : "\(p.day)").font(.system(size: 13)).foregroundStyle(Palette.textSecondary)
                }
                .frame(width: column, height: 44)
            }
        }
        .frame(height: 48)
    }

    private func grid(_ column: CGFloat) -> some View {
        var items: [CourseOccurrence] = []
        for day in 1...7 { items += TimetablePlan.occurrences(model.courses, viewWeek, day) }
        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                HStack(alignment: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(periods.enumerated()), id: \.offset) { index, period in
                            VStack(spacing: 1) {
                                Text("\(index + 1)").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.textPrimary)
                                Text(period.start).font(.system(size: 10)).foregroundStyle(Palette.textSecondary)
                                Text(period.end).font(.system(size: 10)).foregroundStyle(Palette.textSecondary)
                            }
                            .frame(width: leftWidth, height: rowHeight)
                            .id("period-\(index + 1)")
                        }
                    }
                    ZStack(alignment: .topLeading) {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture(coordinateSpace: .local) { location in
                                guard !model.busy else { return }
                                let day = min(7, max(1, Int(location.x / column) + 1))
                                let period = min(TimetablePlan.periodCount, max(1, Int(location.y / rowHeight) + 1))
                                plusCell = (day, period)
                            }
                        ForEach([4, 8], id: \.self) { line in
                            Rectangle().fill(Palette.tint).frame(height: 1).offset(y: CGFloat(line) * rowHeight).allowsHitTesting(false)
                        }
                        if let cell = plusCell {
                            Button { openNew(day: cell.day, period: cell.period) } label: {
                                Image(systemName: "plus").font(.system(size: 22)).foregroundStyle(Palette.dateText)
                                    .frame(width: column - 4, height: rowHeight - 4)
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Palette.dateText, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                            }
                            .buttonStyle(.plain)
                            .offset(x: CGFloat(cell.day - 1) * column + 2, y: CGFloat(cell.period - 1) * rowHeight + 2)
                            .accessibilityLabel("新建课程")
                        }
                        ForEach(items, id: \.self) { item in
                            block(item, column: column)
                        }
                    }
                    .frame(width: column * 7, height: rowHeight * CGFloat(TimetablePlan.periodCount))
                }
                Color.clear.frame(height: model.undoable != nil ? 150 : 70)
            }
            .onChange(of: scrollRequest) { _, _ in
                let period = TimetablePlan.initialScrollPeriod(nowMs())
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { proxy.scrollTo("period-\(period)", anchor: .top) }
            }
            .onAppear {
                let period = TimetablePlan.initialScrollPeriod(nowMs())
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { proxy.scrollTo("period-\(period)", anchor: .top) }
            }
        }
    }

    private func block(_ item: CourseOccurrence, column: CGFloat) -> some View {
        let colors = TimetablePlan.color(item.course.color)
        let span = CGFloat(item.slot.endPeriod - item.slot.startPeriod + 1)
        let name = item.course.shortName.isEmpty ? item.course.name : item.course.shortName
        return VStack(spacing: 0) {
            Rectangle().fill(Color(hex: colors.band)).frame(height: 4)
            Text(name + (item.slot.location.isEmpty ? "" : "@" + item.slot.location))
                .font(.system(size: 12))
                .foregroundStyle(Color(hex: colors.text))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 2).padding(.top, 4)
                .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
        }
        .frame(width: column - 4, height: span * rowHeight - 4)
        .background(Color(hex: colors.fill))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .offset(x: CGFloat(item.slot.day - 1) * column + 2, y: CGFloat(item.slot.startPeriod - 1) * rowHeight + 2)
        .onTapGesture { message = ""; plusCell = nil; selected = item }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(TimetablePlan.weekdayName(item.slot.day))\(TimetablePlan.periodLabel(item.slot))，\(name)，\(item.slot.location.isEmpty ? "未填写教室" : item.slot.location)")
        .accessibilityAddTraits(.isButton)
    }
}

private struct OccurrenceItem: Identifiable {
    let occurrence: CourseOccurrence
    var id: String { "\(occurrence.course.id):\(occurrence.slot.id)" }
}

struct WeekPickerSheet: View {
    let maxWeeks: Int
    let selected: Int
    let current: Int
    let choose: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                    ForEach(1...max(1, maxWeeks), id: \.self) { week in
                        Button { choose(week); dismiss() } label: {
                            VStack(spacing: 1) {
                                Text("\(week)").font(.system(size: 16, weight: week == selected ? .bold : .regular))
                                    .foregroundStyle(week == selected ? Palette.dateText : Palette.textPrimary)
                                if week == current { Text("本周").font(.system(size: 10)).foregroundStyle(Palette.dateText) }
                            }
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(week == selected ? Palette.dateControl : Palette.ledgerSheet, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(18)
            }
            .navigationTitle("选择周次")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        }
    }
}

struct CourseDetailSheet: View {
    @EnvironmentObject private var model: AppModel
    let occurrence: CourseOccurrence
    let week: Int
    let currentWeek: Int
    let periods: [PeriodTime]
    let onEdit: () -> Void
    let onCancelWeek: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var problem: String {
        do { _ = try TimetablePlan.withoutWeek(occurrence.course, occurrence.slot.id, week); return "" }
        catch { return errorText(error) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(occurrence.course.name.isEmpty ? occurrence.course.shortName : occurrence.course.name)
                        .font(.system(size: 20, weight: .bold)).foregroundStyle(Palette.textPrimary)
                    Text(TimetablePlan.formatWeeks(occurrence.slot.weeks)).font(.system(size: 16)).foregroundStyle(Palette.textPrimary)
                    Text("\(TimetablePlan.weekdayName(occurrence.slot.day)) | \(TimetablePlan.periodLabel(occurrence.slot)) | \(TimetablePlan.timeRange(periods, occurrence.slot))")
                        .font(.system(size: 15)).foregroundStyle(Palette.textSecondary)
                    Text("教室：\(occurrence.slot.location.isEmpty ? "未填写" : occurrence.slot.location)").font(.system(size: 15)).foregroundStyle(Palette.textSecondary)
                    Text("老师：\(occurrence.course.teachers.isEmpty ? "未填写" : occurrence.course.teachers)").font(.system(size: 15)).foregroundStyle(Palette.textSecondary)
                    if !occurrence.course.note.isEmpty {
                        Text("备注：\(occurrence.course.note)").font(.system(size: 15)).foregroundStyle(Palette.textSecondary)
                    }
                    ErrorBanner(text: model.error)
                    Button("\(week == currentWeek ? "本周" : "第 \(week) 周")停课（第 \(week) 周）") {
                        if problem.isEmpty { onCancelWeek() } else { model.error = problem }
                    }
                    .buttonStyle(PillButtonStyle(background: Palette.dangerBackground, foreground: Palette.danger, fullWidth: true, height: 46))
                    .disabled(model.busy)
                }
                .padding(20)
            }
            .navigationTitle("课程详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("编辑") { onEdit() }.disabled(model.busy) }
            }
        }
    }
}

// MARK: - Course editor

struct CourseEditorRoute: View {
    @EnvironmentObject private var model: AppModel
    let course: Course

    var body: some View {
        CourseEditorView(initial: course, maxWeeks: model.timetableSettings.maxWeeks, periods: TimetablePlan.periodsOrDefault(model.timetableSettings),
                         allowDelete: true, saveLabel: "保存", externalError: model.error, busy: model.busy) { saved in
            if model.saveCourse(saved) { model.editorDirty = false; model.back() }
        } onCancel: {
            model.editorDirty = false
            model.back()
        } onDelete: {
            if model.removeCourse(course) { model.editorDirty = false; model.back() }
        } onDirty: { dirty in
            model.editorDirty = dirty
        }
        .pageChrome(course.id.isEmpty ? "新建课程" : "编辑课程")
    }
}

private enum SlotSheet: Identifiable {
    case weeks(Int)
    case periods(Int)
    var id: String {
        switch self {
        case .weeks(let index): return "w\(index)"
        case .periods(let index): return "p\(index)"
        }
    }
}

struct CourseEditorView: View {
    let initial: Course
    let maxWeeks: Int
    let periods: [PeriodTime]
    let allowDelete: Bool
    let saveLabel: String
    var externalError: String = ""
    var busy: Bool = false
    let onSave: (Course) -> Void
    let onCancel: () -> Void
    var onDelete: () -> Void = {}
    var onDirty: (Bool) -> Void = { _ in }

    @State private var name = ""
    @State private var shortName = ""
    @State private var teachers = ""
    @State private var note = ""
    @State private var slots: [CourseSlot] = []
    @State private var error = ""
    @State private var sheet: SlotSheet?
    @State private var baseline = ""
    @State private var confirmCancel = false
    @State private var confirmDelete = false

    private var fingerprint: String {
        let slotText = slots.map { "\($0.id),\($0.day),\($0.startPeriod),\($0.endPeriod),\($0.weeks.map(String.init).joined(separator: ".")),\($0.location)" }
        return ([name, shortName, teachers, note] + slotText).joined(separator: "|")
    }

    private func load() {
        let course = TimetablePlan.normalizeCourse(initial)
        name = course.name
        teachers = course.teachers
        note = course.note
        shortName = !course.shortName.isEmpty && course.shortName != TimetablePlan.shortName(course.name) ? course.shortName : ""
        slots = course.slots.isEmpty ? [CourseSlot(id: newId())] : course.slots
        baseline = fingerprint
    }

    private func submit() {
        do {
            var course = initial
            course.name = name
            course.teachers = teachers
            course.note = note
            course.shortName = shortName.trimmed.isEmpty ? TimetablePlan.shortName(name) : shortName.trimmed
            course.slots = slots
            try TimetablePlan.validateCourse(course, maxWeeks: maxWeeks)
            error = ""
            onSave(TimetablePlan.normalizeCourse(course))
        } catch { self.error = errorText(error) }
    }

    private func field(_ label: String, _ text: Binding<String>, _ placeholder: String) -> some View {
        HStack(spacing: 12) {
            Text(label).frame(width: 72, alignment: .leading)
            TextField(placeholder, text: text).multilineTextAlignment(.trailing).accessibilityLabel(label)
        }
    }

    var body: some View {
        Form {
            if !error.isEmpty || !externalError.isEmpty {
                Section { ErrorBanner(text: error.isEmpty ? externalError : error) }
            }
            Section {
                field("课程名称", $name, "必填")
                field("显示名称", $shortName, name.isEmpty ? "默认去掉全角括号标签" : TimetablePlan.shortName(name))
                field("任课老师", $teachers, "多位老师用逗号分隔")
                field("备注", $note, "可不填")
            }
            ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                Section {
                    Button { sheet = .weeks(index) } label: {
                        LabeledContent("课程周期", value: TimetablePlan.formatWeeks(slot.weeks))
                    }
                    .foregroundStyle(Palette.textPrimary)
                    Button { sheet = .periods(index) } label: {
                        LabeledContent("课程节数", value: "\(TimetablePlan.weekdayName(slot.day)) \(TimetablePlan.periodLabel(slot))")
                    }
                    .foregroundStyle(Palette.textPrimary)
                    HStack(spacing: 12) {
                        Text("教室地点").frame(width: 72, alignment: .leading)
                        TextField("可不填", text: Binding(get: { index < slots.count ? slots[index].location : "" },
                                                        set: { if index < slots.count { slots[index].location = $0 } }))
                            .multilineTextAlignment(.trailing)
                    }
                } header: {
                    HStack {
                        Text(slots.count > 1 ? "上课时间 \(index + 1) / \(slots.count)" : "上课时间")
                        Spacer()
                        if slots.count > 1 {
                            Button("删除这组") { slots.remove(at: index) }.foregroundStyle(Palette.danger).font(.system(size: 13))
                        }
                    }
                }
            }
            Section {
                Button("如果有多个上课时间，点此增加上课时间  +") {
                    if slots.count < 20 { slots.append(CourseSlot(id: newId())) }
                }
                if !initial.id.isEmpty && allowDelete {
                    Button("删除课程", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .disabled(busy)
        .scrollContentBackground(.hidden)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { if fingerprint != baseline { confirmCancel = true } else { onCancel() } }.disabled(busy)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(busy ? "保存中" : saveLabel) { submit() }.disabled(busy).fontWeight(.semibold)
            }
        }
        .onAppear { if baseline.isEmpty { load() } }
        .onChange(of: fingerprint) { _, value in onDirty(value != baseline) }
        .sheet(item: $sheet) { item in
            switch item {
            case .weeks(let index):
                WeeksSheet(initial: index < slots.count ? slots[index].weeks : [], maxWeeks: maxWeeks) { weeks in
                    if index < slots.count { slots[index].weeks = weeks.sorted() }
                }
                .presentationDetents([.medium, .large])
            case .periods(let index):
                PeriodSheet(initial: index < slots.count ? slots[index] : CourseSlot(), periods: periods) { day, start, end in
                    if index < slots.count { slots[index].day = day; slots[index].startPeriod = start; slots[index].endPeriod = end }
                }
                .presentationDetents([.medium, .large])
            }
        }
        .confirmationDialog("有尚未保存的修改", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("放弃并返回", role: .destructive) { onCancel() }
            Button("继续编辑", role: .cancel) {}
        }
        .alert("删除这门课？", isPresented: $confirmDelete) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { onDelete() }
        } message: { Text("删除后 5 秒内可撤销。") }
    }
}

private struct WeeksSheet: View {
    let maxWeeks: Int
    let accept: ([Int]) -> Void
    @State private var weeks: [Int]
    @Environment(\.dismiss) private var dismiss

    init(initial: [Int], maxWeeks: Int, accept: @escaping ([Int]) -> Void) {
        self.maxWeeks = maxWeeks
        self.accept = accept
        _weeks = State(initialValue: initial)
    }

    private func quick(_ parity: Int) {
        weeks = (1...max(1, maxWeeks)).filter { parity == 0 || (parity == 1 && $0 % 2 == 1) || (parity == 2 && $0 % 2 == 0) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 8) {
                        Chip(label: "全部", selected: false) { quick(0) }
                        Chip(label: "单周", selected: false) { quick(1) }
                        Chip(label: "双周", selected: false) { quick(2) }
                        Chip(label: "清空", selected: false) { weeks = [] }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                        ForEach(1...max(1, maxWeeks), id: \.self) { week in
                            Chip(label: "\(week)", selected: weeks.contains(week), height: 42) {
                                if weeks.contains(week) { weeks.removeAll { $0 == week } } else { weeks.append(week) }
                            }
                            .accessibilityLabel("第 \(week) 周\(weeks.contains(week) ? "，已选" : "")")
                        }
                    }
                    Text("结果：\(TimetablePlan.formatWeeks(weeks))").font(.system(size: 14)).foregroundStyle(Palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(18)
            }
            .navigationTitle("课程周期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("完成") { accept(weeks); dismiss() } }
            }
        }
    }
}

private struct PeriodSheet: View {
    let periods: [PeriodTime]
    let accept: (Int, Int, Int) -> Void
    @State private var day: Int
    @State private var start: Int
    @State private var end: Int
    @Environment(\.dismiss) private var dismiss

    init(initial: CourseSlot, periods: [PeriodTime], accept: @escaping (Int, Int, Int) -> Void) {
        self.periods = periods
        self.accept = accept
        _day = State(initialValue: initial.day)
        _start = State(initialValue: initial.startPeriod)
        _end = State(initialValue: initial.endPeriod)
    }

    private func periodGrid(_ label: String, selected: Int, minimum: Int, choose: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 13)).foregroundStyle(Palette.textSecondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(1...TimetablePlan.periodCount, id: \.self) { period in
                    Chip(label: "\(period)", selected: selected == period, height: 38) { choose(period) }
                        .disabled(period < minimum)
                        .opacity(period < minimum ? 0.35 : 1)
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 6) {
                        ForEach(1...7, id: \.self) { value in
                            Chip(label: String(TimetablePlan.weekdayName(value).dropFirst()), selected: day == value, height: 34) { day = value }
                        }
                    }
                    periodGrid("开始", selected: start, minimum: 1) { period in
                        start = period
                        if end < period { end = min(TimetablePlan.periodCount, period + 1) }
                    }
                    periodGrid("结束", selected: end, minimum: start) { end = $0 }
                    let last = max(start, end)
                    Text("\(TimetablePlan.weekdayName(day)) 第\(start)\(last > start ? "-\(last)" : "")节" +
                         (periods.count == TimetablePlan.periodCount ? "  \(periods[start - 1].start)-\(periods[last - 1].end)" : ""))
                        .font(.system(size: 14)).foregroundStyle(Palette.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(18)
            }
            .navigationTitle("课程节数")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("完成") { accept(day, start, max(start, end)); dismiss() } }
            }
        }
    }
}

// MARK: - AI import

struct TimetableImportView: View {
    @EnvironmentObject private var model: AppModel
    private enum Step { case start, recognizing, review }
    @State private var step = Step.start
    @State private var pickerItem: PhotosPickerItem?
    @State private var imageData: Data?
    @State private var confirmSend = false
    @State private var courses: [Course] = []
    @State private var issues: [ReviewIssue] = []
    @State private var error = ""
    @State private var showPhoto = false
    @State private var editing: Course?
    @State private var elapsed = 0
    @State private var task: Task<Void, Never>?
    @State private var timer: Timer?
    @State private var confirmReplace = false
    @State private var confirmDiscard = false

    private var settings: TimetableSettings { model.timetableSettings }
    private var configured: Bool { !settings.aiBaseUrl.isEmpty && !settings.aiModel.isEmpty && model.hasAiKey }
    private var host: String {
        Regex.replace("^https?://", settings.aiBaseUrl, "").components(separatedBy: "/").first ?? settings.aiBaseUrl
    }

    private func recognize() {
        guard let data = imageData else { return }
        task?.cancel()
        error = ""
        step = .recognizing
        elapsed = 0
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in Task { @MainActor in elapsed += 1 } }
        let settings = self.settings
        task = Task { @MainActor in
            defer { timer?.invalidate() }
            do {
                let items = try await TimetableRecognizer.recognize(imageData: data, settings: settings, key: TimetableStore.loadApiKey())
                if Task.isCancelled { return }
                if items.isEmpty { throw AppError("没有识别到任何课程，请换一张更清晰的截图") }
                let draft = TimetablePlan.buildDrafts(items, maxWeeks: settings.maxWeeks)
                courses = draft.courses
                issues = draft.issues
                step = .review
            } catch {
                if Task.isCancelled { return }
                self.error = errorText(error, "识别失败，请重试")
                step = .start
            }
        }
    }

    private func cancelRecognition() {
        task?.cancel()
        task = nil
        timer?.invalidate()
        step = .start
        error = "已取消识别"
    }

    private func issuesOf(_ course: Course) -> [ReviewIssue] { issues.filter { $0.courseId == course.id } }

    private func refreshConflicts() {
        issues = issues.filter { $0.kind != "overlap" } + TimetablePlan.overlaps(courses)
    }

    private func saveDraft(_ input: Course) {
        var course = input
        if let index = courses.firstIndex(where: { $0.id == course.id }) {
            courses[index] = course
            issues = issues.filter { $0.courseId != course.id || $0.kind == "overlap" }
        } else {
            course.id = newId()
            course.color = TimetablePlan.nextColor(courses, course.shortName)
            courses.append(course)
        }
        refreshConflicts()
        editing = nil
    }

    private func removeDraft(_ course: Course) {
        courses.removeAll { $0.id == course.id }
        issues.removeAll { $0.courseId == course.id }
        refreshConflicts()
    }

    private func finish() {
        if courses.isEmpty { error = "没有可保存的课程"; return }
        let invalid = courses.filter { (try? TimetablePlan.validateCourse($0, maxWeeks: settings.maxWeeks)) == nil }
        if !invalid.isEmpty { error = "还有 \(invalid.count) 门课需要修改（标黄的条目），点开修改后再保存"; return }
        error = ""
        if !model.courses.isEmpty { confirmReplace = true } else { save() }
    }

    private func save() {
        guard model.replaceCourses(courses) else { return }
        if TimetablePlan.parseDay(model.timetableSettings.firstMonday) == nil {
            model.showToast("课表已保存，请设置当前是第几周")
            model.path = [.timetableSettings]
        } else {
            model.showToast("课表已保存")
            model.back()
        }
    }

    private func slotLine(_ slot: CourseSlot) -> String {
        "\(TimetablePlan.weekdayName(slot.day)) \(TimetablePlan.periodLabel(slot)) · \(TimetablePlan.formatWeeks(slot.weeks))\(slot.location.isEmpty ? "" : " · \(slot.location)")"
    }

    var body: some View {
        Group {
            switch step {
            case .start: startView
            case .recognizing: recognizingView
            case .review: reviewView
            }
        }
        .background(Palette.ledgerSheet.ignoresSafeArea())
        .navigationTitle(step == .review ? "核对课表" : "导入课表")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(step != .start)
        .toolbar {
            if step == .review {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { confirmDiscard = true }.disabled(model.busy) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(model.busy ? "保存中" : "保存课表") { finish() }.disabled(model.busy).fontWeight(.semibold)
                }
            }
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { @MainActor in
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw AppError("图片无法读取") }
                    imageData = data
                    confirmSend = true
                } catch { self.error = "无法打开相册，请重试" }
                pickerItem = nil
            }
        }
        .onDisappear { task?.cancel(); timer?.invalidate() }
        .alert("发送图片进行识别？", isPresented: $confirmSend) {
            Button("取消", role: .cancel) {}
            Button("发送") { recognize() }
        } message: { Text("这张课表图片将发送到 \(host)，由你设置的 AI 服务识别。") }
        .alert("替换当前课表？", isPresented: $confirmReplace) {
            Button("取消", role: .cancel) {}
            Button("替换", role: .destructive) { save() }
        } message: { Text("当前的 \(model.courses.count) 门课会被这次导入的 \(courses.count) 门课替换。") }
        .alert("放弃这次导入？", isPresented: $confirmDiscard) {
            Button("继续核对", role: .cancel) {}
            Button("放弃", role: .destructive) { model.back() }
        } message: { Text("识别结果不会保存，当前课表保持不变。") }
        .sheet(item: $editing) { course in
            NavigationStack {
                CourseEditorView(initial: course, maxWeeks: settings.maxWeeks, periods: TimetablePlan.periodsOrDefault(settings),
                                 allowDelete: false, saveLabel: "确定") { saved in
                    saveDraft(saved)
                } onCancel: {
                    editing = nil
                }
                .navigationTitle(course.slots.isEmpty && course.name.isEmpty ? "添加课程" : "修改课程")
                .navigationBarTitleDisplayMode(.inline)
                .background(Palette.ledgerSheet.ignoresSafeArea())
            }
            .interactiveDismissDisabled()
        }
    }

    private var startView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("选一张教务系统的课表截图，AI 识别后会列出每门课让你逐条核对，确认后才保存。")
                    .font(.system(size: 15)).foregroundStyle(Palette.textSecondary)
                ErrorBanner(text: error)
                if configured {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Text("从相册选择课表图片").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PillButtonStyle(background: Palette.dateText, foreground: .white, fullWidth: true, height: 50))
                    .disabled(model.busy)
                    if imageData != nil {
                        Button("用刚才的图片重新识别") { recognize() }.buttonStyle(PillButtonStyle(fullWidth: true, height: 46))
                    }
                } else {
                    Text("还没有设置 AI 识别服务。请先在课表设置里填写服务地址、模型名和 API 密钥。")
                        .font(.system(size: 14)).foregroundStyle(Palette.warning)
                    Button("去课表设置") { model.path = [.timetableSettings] }
                        .buttonStyle(PillButtonStyle(background: Palette.dateText, foreground: .white, fullWidth: true, height: 50))
                }
            }
            .padding(20)
            .card(radius: 22)
            .padding(16)
        }
    }

    private var recognizingView: some View {
        VStack(spacing: 18) {
            ProgressView().controlSize(.large).tint(Palette.dateText)
            Text("正在识别课表…").font(.system(size: 20, weight: .bold)).foregroundStyle(Palette.textPrimary)
            Text("已用 \(elapsed) 秒，通常需要 10–60 秒").font(.system(size: 14)).foregroundStyle(Palette.textSecondary)
            Button("取消") { cancelRecognition() }.buttonStyle(PillButtonStyle())
        }
        .padding(28)
        .card(radius: 22)
        .padding(16)
        .frame(maxHeight: .infinity)
    }

    private var reviewView: some View {
        List {
            HStack {
                Text("识别到 \(courses.count) 门课 · \(Set(issues.map { $0.courseId }).count) 门需确认")
                    .font(.system(size: 13)).foregroundStyle(Palette.textSecondary)
                Spacer()
                Button(showPhoto ? "收起原图" : "查看原图") { showPhoto.toggle() }
                    .buttonStyle(PillButtonStyle(height: 32))
            }
            .clearRow()
            if !error.isEmpty { ErrorBanner(text: error).clearRow() }
            if showPhoto, let data = imageData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 360)
                    .clipShape(RoundedRectangle(cornerRadius: 14)).clearRow()
            }
            ForEach(courses) { course in
                courseCard(course).clearRow(top: 5, bottom: 5)
            }
            Button("+ 添加课程") { editing = Course() }
                .buttonStyle(PillButtonStyle(fullWidth: true, height: 48))
                .clearRow()
            Color.clear.frame(height: 24).clearRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .padding(.horizontal, 16)
    }

    private func courseCard(_ course: Course) -> some View {
        let problems = issuesOf(course)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 3).fill(Color(hex: TimetablePlan.color(course.color).band)).frame(width: 6, height: 22)
                Text(course.shortName.isEmpty ? "未命名课程" : course.shortName).font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Palette.textPrimary).lineLimit(2)
                Spacer()
                Button("删除") { removeDraft(course) }.font(.system(size: 13)).foregroundStyle(Palette.danger).buttonStyle(.borderless)
            }
            if !course.teachers.isEmpty { Text(course.teachers).font(.system(size: 13)).foregroundStyle(Palette.textSecondary) }
            ForEach(course.slots) { slot in
                Text(slotLine(slot)).font(.system(size: 14)).foregroundStyle(Palette.textPrimary)
            }
            ForEach(Array(problems.enumerated()), id: \.offset) { _, issue in
                Text("⚠ \(issue.message)").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.warning)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(problems.isEmpty ? .clear : Palette.warning, lineWidth: 2))
        .contentShape(Rectangle())
        .onTapGesture { editing = course }
    }
}

// MARK: - Timetable settings

struct TimetableSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var firstMonday = ""
    @State private var weekText = ""
    @State private var maxWeeks = "18"
    @State private var periods: [PeriodTime] = []
    @State private var baseUrl = ""
    @State private var aiModel = ""
    @State private var apiKey = ""
    @State private var error = ""
    @State private var testing = false
    @State private var testResult = ""
    @State private var picker: PickerRequest?
    @State private var baseline = ""
    @State private var confirmCancel = false

    private var fingerprint: String {
        ([firstMonday, maxWeeks, baseUrl, aiModel, apiKey] + periods.map { "\($0.start)-\($0.end)" }).joined(separator: "|")
    }

    private func setFirstMonday(_ value: String) {
        firstMonday = value
        weekText = value.isEmpty ? "" : String(TimetablePlan.weekOf(model.now, value))
    }

    private func changeWeek(_ text: String) {
        guard let week = Int(text), Regex.test("^\\d{1,2}$", text), week >= 1 && week <= TimetablePlan.weekLimit else { return }
        firstMonday = TimetablePlan.firstMondayFor(week, model.now)
        error = ""
    }

    private func collect() -> TimetableSettings {
        TimetableSettings(firstMonday: firstMonday, maxWeeks: Int(maxWeeks) ?? 0, periods: periods,
                          aiBaseUrl: baseUrl.trimmed, aiModel: aiModel.trimmed)
    }

    private func submit() {
        do {
            if !weekText.isEmpty && !Regex.test("^\\d{1,2}$", weekText) { throw AppError("当前周须为数字") }
            let settings = collect()
            try TimetableStore.validate(settings)
            error = ""
            if model.saveTimetableSettings(settings, key: apiKey.trimmed) { model.editorDirty = false; model.back() }
        } catch { self.error = errorText(error) }
    }

    private func test() {
        guard !testing else { return }
        testing = true
        testResult = ""
        let settings = collect()
        let key = apiKey.trimmed.isEmpty ? TimetableStore.loadApiKey() : apiKey.trimmed
        Task { @MainActor in
            do {
                try TimetableStore.validate(settings)
                try await TimetableRecognizer.testConnection(settings, key: key)
                testResult = "连接成功"
            } catch { testResult = errorText(error, "连接失败") }
            testing = false
        }
    }

    private func row(_ label: String, _ text: Binding<String>, _ placeholder: String, secure: Bool = false) -> some View {
        HStack(spacing: 12) {
            Text(label).frame(width: 84, alignment: .leading)
            Group {
                if secure { SecureField(placeholder, text: text) } else { TextField(placeholder, text: text) }
            }
            .multilineTextAlignment(.trailing)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        }
    }

    var body: some View {
        Form {
            if !error.isEmpty || !model.error.isEmpty { Section { ErrorBanner(text: error.isEmpty ? model.error : error) } }
            Section {
                HStack {
                    Text("当前是第几周")
                    TextField("例如 13", text: $weekText).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                        .onChange(of: weekText) { _, text in changeWeek(text) }
                }
                Button {
                    picker = PickerRequest(initial: TimetablePlan.parseDay(firstMonday) ?? model.now, dateOnly: true) { value in
                        setFirstMonday(TimetablePlan.firstMondayFor(1, value))
                    }
                } label: {
                    LabeledContent("第 1 周周一", value: firstMonday.isEmpty ? "未设置" : firstMonday)
                }
                .foregroundStyle(Palette.textPrimary)
                row("本学期周数", $maxWeeks, "18").keyboardType(.numberPad)
            } header: { Text("学期") } footer: { Text("填当前周或第 1 周周一的日期都可以，两者会自动互相换算。") }
            Section {
                ForEach(periods.indices, id: \.self) { index in
                    HStack(spacing: 8) {
                        Text("第 \(index + 1) 节")
                        Spacer()
                        TextField("08:30", text: Binding(get: { index < periods.count ? periods[index].start : "" },
                                                         set: { if index < periods.count { periods[index].start = $0.trimmed } }))
                            .frame(width: 64).multilineTextAlignment(.center).keyboardType(.numbersAndPunctuation)
                        Text("–").foregroundStyle(Palette.textSecondary)
                        TextField("09:15", text: Binding(get: { index < periods.count ? periods[index].end : "" },
                                                         set: { if index < periods.count { periods[index].end = $0.trimmed } }))
                            .frame(width: 64).multilineTextAlignment(.center).keyboardType(.numbersAndPunctuation)
                    }
                }
                Button("恢复默认作息") { periods = TimetablePlan.defaultPeriods() }
            } header: { Text("作息时间") }
            Section {
                row("服务地址", $baseUrl, "https://…/v1").keyboardType(.URL)
                row("模型名", $aiModel, "需支持看图")
                row("API 密钥", $apiKey, model.hasAiKey ? "已保存，留空则不修改" : "粘贴密钥", secure: true)
                HStack(spacing: 12) {
                    Button(testing ? "测试中…" : "测试连接") { test() }.disabled(testing || model.busy).buttonStyle(.borderless)
                    Text(testResult).font(.system(size: 13)).lineLimit(3)
                        .foregroundStyle(testResult == "连接成功" ? Palette.ledgerIncome : Palette.danger)
                }
            } header: { Text("AI 识别服务（OpenAI 兼容接口）") } footer: {
                Text("只有在你确认识别时，才会把选中的那张课表图片发送到这里填写的服务。密钥保存在系统钥匙串中，不会导出。")
            }
        }
        .disabled(model.busy)
        .scrollContentBackground(.hidden)
        .background(Palette.ledgerSheet.ignoresSafeArea())
        .navigationTitle("课表设置")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { if fingerprint != baseline { confirmCancel = true } else { model.back() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(model.busy ? "保存中" : "保存") { submit() }.fontWeight(.semibold)
            }
        }
        .sheet(item: $picker) { request in DatePickerSheet(request: request, weekStart: model.settings.weekStartDay) }
        .confirmationDialog("有尚未保存的修改", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("放弃并返回", role: .destructive) { model.editorDirty = false; model.back() }
            Button("继续编辑", role: .cancel) {}
        }
        .onAppear {
            guard baseline.isEmpty else { return }
            let initial = model.timetableSettings
            setFirstMonday(initial.firstMonday)
            maxWeeks = String(initial.maxWeeks)
            periods = TimetablePlan.periodsOrDefault(initial)
            baseUrl = initial.aiBaseUrl
            aiModel = initial.aiModel
            baseline = fingerprint
        }
        .onChange(of: fingerprint) { _, value in model.editorDirty = value != baseline }
    }
}
