import SwiftUI

struct LedgerPage: View {
    @EnvironmentObject private var model: AppModel
    @State private var filter = ""
    @State private var expanded: Set<String> = []
    @State private var overviewMonth = ""
    @State private var showFilter = false
    @State private var showMonths = false
    @State private var detail: LedgerEntry?
    @State private var scrollMonth: String?

    private var currentMonth: String { String(DateUtil.dayKey(model.now).prefix(7)) }
    private var shownMonth: String { overviewMonth.isEmpty ? currentMonth : overviewMonth }

    private var filterLabel: String {
        if filter.isEmpty { return "全部分类" }
        if filter.hasPrefix("exclude:") || filter.hasPrefix("exclude-multi:") {
            let excluded = LedgerPlan.filterExclusions(filter)
            if excluded.count == LedgerPlan.categoryKeys().count { return "全部排除" }
            if excluded.count == 1 {
                let parts = excluded[0].components(separatedBy: ":")
                return "排除\(parts[0] == "income" ? "收入" : "支出") · \(parts[1])"
            }
            return "排除\(excluded.count)类"
        }
        let selected = LedgerPlan.filterSelection(filter)
        if selected.count == 1 {
            let parts = selected[0].components(separatedBy: ":")
            return "\(parts[0] == "income" ? "收入" : "支出") · \(parts[1])"
        }
        return "已选\(selected.count)类"
    }

    private func openNew() {
        let selected = LedgerPlan.filterSelection(filter)
        let first = selected.count == LedgerPlan.categoryKeys().count || selected.isEmpty ? "expense:饮食" : selected[0]
        var entry = LedgerEntry()
        entry.type = first.hasPrefix("income:") ? "income" : "expense"
        entry.category = first.components(separatedBy: ":").last ?? "饮食"
        entry.day = DateUtil.dayKey(model.now)
        model.open(.ledgerEditor(entry))
    }

    var body: some View {
        let totals = LedgerPlan.totals(model.ledgerEntries, shownMonth, filter)
        let months = LedgerPlan.months(model.ledgerEntries, filter, now: model.now, selectedMonth: overviewMonth)
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 12) {
                HStack {
                    Text("记账").font(.system(size: 27, weight: .bold)).foregroundStyle(Palette.textPrimary)
                    Spacer()
                    Button { showFilter = true } label: {
                        HStack(spacing: 5) {
                            Text(filterLabel).font(.system(size: 14))
                            Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(Palette.dateText)
                        .padding(.horizontal, 12).frame(height: 40)
                        .background(Palette.dateControl, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                summary(totals)
                ScrollViewReader { proxy in
                    List {
                        ForEach(months) { month in
                            monthHeader(month).id(month.key).clearRow(top: 0, bottom: 0)
                            if expanded.contains(month.key) {
                                ForEach(month.days) { day in
                                    HStack {
                                        Text(day.label).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.textSecondary)
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 2) {
                                            Text("支 ¥\(LedgerPlan.money(day.expenseCents))").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.dateText)
                                            Text("收 ¥\(LedgerPlan.money(day.incomeCents))").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.ledgerIncome)
                                        }
                                    }
                                    .padding(.horizontal, 8).padding(.top, 5)
                                    .clearRow(top: 4, bottom: 2)
                                    ForEach(day.entries) { entry in
                                        entryRow(entry)
                                            .clearRow(top: 3, bottom: 3)
                                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                                Button(role: .destructive) { model.removeLedgerEntry(entry) } label: { Label("删除", systemImage: "trash") }
                                            }
                                    }
                                }
                            }
                        }
                        Color.clear.frame(height: model.undoable != nil ? 170 : 90).clearRow()
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .onChange(of: scrollMonth) { _, key in
                        guard let key else { return }
                        withAnimation { proxy.scrollTo(key, anchor: .top) }
                        scrollMonth = nil
                    }
                }
            }
            Button { openNew() } label: {
                Image(systemName: "plus").font(.system(size: 26, weight: .medium)).foregroundStyle(Palette.dateText)
                    .frame(width: 56, height: 56).background(Palette.dateControl, in: Circle())
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
            .padding(.trailing, 4)
            .padding(.bottom, model.undoable != nil ? 84 : 12)
            .accessibilityLabel("新增记账")
            .disabled(model.busy)
        }
        .onAppear { if expanded.isEmpty { expanded = [currentMonth] } }
        .sheet(isPresented: $showFilter) {
            LedgerFilterSheet(filter: filter) { next in filter = next }
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showMonths) {
            LedgerMonthSheet(selected: shownMonth, current: currentMonth) { key in
                overviewMonth = key
                expanded.insert(key)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { scrollMonth = key }
            }
            .presentationDetents([.medium])
        }
        .sheet(item: $detail) { entry in
            LedgerDetailSheet(entryId: entry.id) { latest in
                detail = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { model.open(.ledgerEditor(latest)) }
            } onDelete: { latest in
                if model.removeLedgerEntry(latest) { detail = nil }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func summary(_ totals: (expense: Int, income: Int)) -> some View {
        let balance = totals.income - totals.expense
        return VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("月支出").font(.system(size: 13)).foregroundStyle(Palette.textSecondary)
                    Text("¥\(LedgerPlan.money(totals.expense))").font(.system(size: 25, weight: .bold)).foregroundStyle(Palette.dateText)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 5) {
                    Text("月收入").font(.system(size: 13)).foregroundStyle(Palette.textSecondary)
                    Text("¥\(LedgerPlan.money(totals.income))").font(.system(size: 25, weight: .bold)).foregroundStyle(Palette.ledgerIncome)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button { showMonths = true } label: {
                    Text(LedgerPlan.monthLabel(shownMonth)).font(.system(size: 13)).foregroundStyle(Palette.dateText)
                        .padding(.horizontal, 12).frame(height: 32).background(Palette.dateControl, in: Capsule())
                }
                .buttonStyle(.plain)
                Spacer()
                Text("结余 \(balance < 0 ? "−" : "")¥\(LedgerPlan.money(balance))").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.dateText)
            }
        }
        .padding(18)
        .card(radius: 22)
    }

    private func monthHeader(_ month: LedgerMonth) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.dateText)
                .rotationEffect(.degrees(expanded.contains(month.key) ? 90 : 0))
                .frame(width: 24)
            Text(month.label).font(.system(size: 17, weight: .bold)).foregroundStyle(Palette.textPrimary)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("支 ¥\(LedgerPlan.money(month.expenseCents))").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.dateText)
                Text("收 ¥\(LedgerPlan.money(month.incomeCents))").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.ledgerIncome)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 64)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeOut(duration: 0.2)) {
                if expanded.contains(month.key) { expanded.remove(month.key) } else { expanded.insert(month.key) }
            }
        }
    }

    private func entryRow(_ entry: LedgerEntry) -> some View {
        let category = LedgerPlan.category(entry.type, entry.category)
        return HStack(spacing: 12) {
            Text(category.icon).font(.system(size: 20)).foregroundStyle(Color(hex: category.color))
                .frame(width: 40, height: 40).background(Color(hex: category.background), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.note.trimmed.isEmpty ? entry.category : entry.note).font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Palette.textPrimary).lineLimit(1)
                if !entry.note.trimmed.isEmpty { Text(entry.category).font(.system(size: 12)).foregroundStyle(Palette.textSecondary) }
            }
            Spacer()
            Text("\(entry.type == "income" ? "+" : "−")¥\(LedgerPlan.money(entry.amountCents))").font(.system(size: 17, weight: .bold))
                .foregroundStyle(entry.type == "income" ? Palette.ledgerIncome : Palette.dateText)
        }
        .padding(12)
        .card(radius: 17)
        .contentShape(Rectangle())
        .onTapGesture { detail = entry }
    }
}

// MARK: - Sheets

struct LedgerFilterSheet: View {
    let filter: String
    let apply: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var mode = "include"
    @State private var includeAll = true
    @State private var includeDraft: [String] = []
    @State private var excludeDraft: [String] = []
    @State private var loaded = false

    private func chosen(_ key: String) -> Bool {
        mode == "exclude" ? excludeDraft.count < LedgerPlan.categoryKeys().count && excludeDraft.contains(key) : !includeAll && includeDraft.contains(key)
    }

    private func toggle(_ key: String) {
        if mode == "exclude" { excludeDraft = LedgerPlan.toggleExclusion(excludeDraft, key); return }
        if includeAll { includeAll = false; includeDraft = [key]; return }
        let next = includeDraft.contains(key) ? includeDraft.filter { $0 != key } : includeDraft + [key]
        includeAll = next.count == LedgerPlan.categoryKeys().count
        includeDraft = includeAll ? [] : next
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Picker("模式", selection: $mode) {
                        Text("只看分类").tag("include")
                        Text("排除分类").tag("exclude")
                    }
                    .pickerStyle(.segmented)
                    HStack(spacing: 6) {
                        Text(mode == "include" ? "选中的分类会显示在列表和统计里" : "选中的分类不计入列表和统计")
                            .font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                        Spacer()
                        if mode == "include" {
                            Button("全部分类") { includeAll = true; includeDraft = [] }
                                .font(.system(size: 13)).padding(.horizontal, 10).frame(height: 30)
                                .background(includeAll ? Palette.dateControl : .clear, in: Capsule())
                            Button("清空") { includeAll = false; includeDraft = [] }.font(.system(size: 13))
                        } else {
                            Button("全部排除") { excludeDraft = LedgerPlan.categoryKeys() }
                                .font(.system(size: 13)).padding(.horizontal, 10).frame(height: 30)
                                .background(excludeDraft.count == LedgerPlan.categoryKeys().count ? Palette.dateControl : .clear, in: Capsule())
                            Button("清空") { excludeDraft = [] }.font(.system(size: 13))
                        }
                    }
                    .foregroundStyle(Palette.dateText)
                    group("支出分类", "expense")
                    group("收入分类", "income")
                }
                .padding(18)
            }
            .navigationTitle("选择分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") {
                        apply(mode == "include" && includeAll ? "" : LedgerPlan.selectionFilter(mode == "exclude" ? excludeDraft : includeDraft, mode: mode))
                        dismiss()
                    }
                    .disabled(!(mode == "exclude" || includeAll || !includeDraft.isEmpty))
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            mode = filter.hasPrefix("exclude:") || filter.hasPrefix("exclude-multi:") ? "exclude" : "include"
            includeAll = mode == "exclude" || filter.isEmpty
            includeDraft = includeAll ? [] : LedgerPlan.filterSelection(filter)
            excludeDraft = LedgerPlan.filterExclusions(filter)
        }
    }

    private func group(_ title: String, _ type: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13)).foregroundStyle(Palette.textSecondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(LedgerPlan.categories(type)) { category in
                    let key = "\(type):\(category.name)"
                    Button { toggle(key) } label: {
                        HStack(spacing: 5) {
                            Text(chosen(key) ? "✓" : category.icon).foregroundStyle(chosen(key) ? Palette.dateText : Color(hex: category.color))
                            Text(category.name).foregroundStyle(Palette.textPrimary)
                        }
                        .font(.system(size: 14))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(chosen(key) ? Palette.dateControl : Palette.ledgerSheet, in: Capsule())
                        .overlay(Capsule().stroke(chosen(key) ? Palette.dateText : .clear, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(chosen(key) ? "已选" : "未选")：\(type == "income" ? "收入" : "支出")\(category.name)")
                }
            }
        }
    }
}

struct LedgerMonthSheet: View {
    let selected: String
    let current: String
    let choose: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var year = 2026
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 15) {
                HStack(spacing: 12) {
                    Button { year -= 1 } label: { Image(systemName: "chevron.left") }.buttonStyle(PillButtonStyle()).disabled(year <= 1970)
                    Text("\(String(year))年").font(.system(size: 18, weight: .bold)).frame(maxWidth: .infinity)
                    Button { year += 1 } label: { Image(systemName: "chevron.right") }.buttonStyle(PillButtonStyle()).disabled(year >= 2100)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(1...12, id: \.self) { month in
                        let key = "\(year)-\(pad2(month))"
                        Button("\(month)月") { choose(key); dismiss() }
                            .buttonStyle(PillButtonStyle(background: key == selected ? Palette.dateControl : Palette.ledgerSheet, fullWidth: true))
                    }
                }
                Button("回到本月") { choose(current); dismiss() }.buttonStyle(PillButtonStyle(fullWidth: true))
                Spacer()
            }
            .padding(18)
            .navigationTitle("选择总览月份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            year = Int(selected.prefix(4)) ?? Clock.parts(nowMs()).year
        }
    }
}

struct LedgerDetailSheet: View {
    @EnvironmentObject private var model: AppModel
    let entryId: String
    let onEdit: (LedgerEntry) -> Void
    let onDelete: (LedgerEntry) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let entry = model.ledgerEntries.first(where: { $0.id == entryId }) {
                    VStack(alignment: .leading, spacing: 15) {
                        Text("\(entry.type == "income" ? "+" : "−")¥\(LedgerPlan.money(entry.amountCents))")
                            .font(.system(size: 35, weight: .bold))
                            .foregroundStyle(entry.type == "income" ? Palette.ledgerIncome : Palette.dateText)
                        row("类型", entry.type == "income" ? "收入" : "支出")
                        row("分类", entry.category)
                        row("日期", LedgerPlan.dayLabel(entry.day))
                        row("备注", entry.note.isEmpty ? "无" : entry.note)
                        Button("编辑这笔") { onEdit(entry) }
                            .buttonStyle(PillButtonStyle(background: Palette.dateText, foreground: .white, fullWidth: true, height: 48))
                        Button("删除这笔", role: .destructive) { onDelete(entry) }
                            .frame(maxWidth: .infinity).disabled(model.busy)
                        Spacer()
                    }
                    .padding(20)
                } else {
                    Text("这笔记账已删除").foregroundStyle(Palette.textSecondary)
                }
            }
            .navigationTitle("记账详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Text(label).font(.system(size: 16)).foregroundStyle(Palette.textSecondary).frame(width: 56, alignment: .leading)
            Text(value).font(.system(size: 16)).foregroundStyle(Palette.textPrimary).textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Editor

struct LedgerEditorView: View {
    @EnvironmentObject private var model: AppModel
    let initial: LedgerEntry
    @State private var type: String
    @State private var category: String
    @State private var amount: String
    @State private var day: String
    @State private var note: String
    @State private var error = ""
    @State private var picker: PickerRequest?
    @State private var confirmCancel = false
    @FocusState private var amountFocused: Bool

    init(initial: LedgerEntry) {
        self.initial = initial
        _type = State(initialValue: initial.type)
        _category = State(initialValue: initial.category)
        _amount = State(initialValue: initial.amountCents > 0 ? String(format: "%.2f", Double(initial.amountCents) / 100) : "")
        _day = State(initialValue: initial.day.isEmpty ? DateUtil.dayKey(nowMs()) : initial.day)
        _note = State(initialValue: initial.note)
    }

    private var baselineAmount: String { initial.amountCents > 0 ? String(format: "%.2f", Double(initial.amountCents) / 100) : "" }
    private var dirty: Bool { type != initial.type || category != initial.category || amount != baselineAmount || day != initial.day || note != initial.note }

    private func save() {
        do {
            var entry = initial
            entry.type = type
            entry.category = category
            entry.amountCents = try LedgerPlan.parseAmount(amount)
            entry.day = day
            entry.note = note
            if !LedgerPlan.validDay(entry.day) { throw AppError("请选择有效日期") }
            error = ""
            if model.saveLedgerEntry(entry) { model.editorDirty = false; model.back() }
        } catch { self.error = errorText(error) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("类型", selection: $type) {
                    Text("支出").tag("expense")
                    Text("收入").tag("income")
                }
                .pickerStyle(.segmented)
                .onChange(of: type) { _, value in
                    if !LedgerPlan.categories(value).contains(where: { $0.name == category }) { category = LedgerPlan.categories(value)[0].name }
                }
                Text(type == "income" ? "收入金额" : "支出金额").font(.system(size: 14)).foregroundStyle(Palette.textSecondary)
                TextField("¥ 0.00", text: $amount)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 30, weight: .semibold))
                    .focused($amountFocused)
                    .padding(.horizontal, 14).frame(height: 62)
                    .card(Palette.surface, radius: 14)
                    .accessibilityLabel("金额")
                Text(type == "income" ? "收入分类" : "支出分类").font(.system(size: 14)).foregroundStyle(Palette.textSecondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(LedgerPlan.categories(type)) { item in
                        Button("\(item.icon) \(item.name)") { category = item.name }
                            .buttonStyle(PillButtonStyle(background: category == item.name ? Palette.dateControl : Palette.surface,
                                                         foreground: category == item.name ? Palette.dateText : Palette.textPrimary, fullWidth: true))
                    }
                }
                Text("日期").font(.system(size: 14)).foregroundStyle(Palette.textSecondary)
                Button(LedgerPlan.dayLabel(day)) {
                    picker = PickerRequest(initial: LedgerPlan.dayValue(day), dateOnly: true) { value in day = DateUtil.dayKey(value) }
                }
                .buttonStyle(PillButtonStyle(background: Palette.surface, fullWidth: true, height: 46))
                Text("备注（可选）").font(.system(size: 14)).foregroundStyle(Palette.textSecondary)
                TextField(type == "income" ? "例如：九月工资" : "例如：和朋友吃晚餐", text: $note)
                    .padding(.horizontal, 14).frame(height: 46)
                    .card(Palette.surface, radius: 14)
                ErrorBanner(text: error.isEmpty ? model.error : error)
                Button(model.busy ? "保存中" : initial.id.isEmpty ? "保存这笔" : "保存修改") { save() }
                    .buttonStyle(PillButtonStyle(background: Palette.dateText, foreground: .white, fullWidth: true, height: 52))
                    .disabled(model.busy)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.ledgerSheet.ignoresSafeArea())
        .navigationTitle(initial.id.isEmpty ? "记一笔账" : "编辑记账")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { if dirty { confirmCancel = true } else { model.back() } }
            }
        }
        .sheet(item: $picker) { request in DatePickerSheet(request: request, weekStart: model.settings.weekStartDay) }
        .confirmationDialog("有尚未保存的修改", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("放弃修改", role: .destructive) { model.editorDirty = false; model.back() }
            Button("继续编辑", role: .cancel) {}
        }
        .onAppear { if initial.id.isEmpty { amountFocused = true } }
        .onChange(of: dirty) { _, value in model.editorDirty = value }
    }
}
