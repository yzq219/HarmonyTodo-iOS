import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack(path: $model.path) {
            HomeView()
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Route.self) { route in
                    destination(route)
                }
        }
        .tint(Palette.accent)
        .preferredColorScheme(model.colorScheme)
        .overlay(alignment: .top) {
            if let toast = model.toast {
                Text(toast)
                    .font(.system(size: 14))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Color.black.opacity(0.75), in: Capsule())
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            if !model.progress.isEmpty {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    VStack(spacing: 14) {
                        ProgressView().controlSize(.large)
                        Text(model.progress).font(.system(size: 15)).foregroundStyle(Palette.textPrimary)
                    }
                    .padding(28)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
        }
        .onOpenURL { model.handle($0) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.foreground() }
            if phase == .background { model.background() }
        }
        .onChange(of: model.path) { _, path in
            if !(path.last?.isEditor ?? false) { model.editorDirty = false }
        }
        .alert("有尚未保存的修改", isPresented: Binding(get: { model.pendingLink != nil }, set: { if !$0 { model.pendingLink = nil } })) {
            Button("继续编辑", role: .cancel) { model.pendingLink = nil }
            Button("放弃并跳转", role: .destructive) { if let url = model.pendingLink { model.accept(url) } }
        } message: {
            Text("继续编辑，或放弃修改并打开所选页面。")
        }
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case .taskEditor(let task): TaskEditorView(initial: task)
        case .taskDetail(let id): TaskDetailView(taskId: id)
        case .memoEditor(let memo): MemoEditorView(initial: memo)
        case .memoDetail(let id): MemoDetailView(memoId: id)
        case .settings: SettingsView()
        case .trash: TrashView()
        case .calendarDay(let day): CalendarDayView(day: day)
        case .history(let id): HistoryDetailView(logId: id)
        case .ledgerEditor(let entry): LedgerEditorView(initial: entry)
        case .courseEditor(let course): CourseEditorRoute(course: course)
        case .timetableImport: TimetableImportView()
        case .timetableSettings: TimetableSettingsView()
        }
    }
}

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    private let tabs = [("checkmark.circle", "待办"), ("calendar", "日历"), ("note.text", "备忘"), ("yensign.circle", "记账"), ("tablecells", "课表")]

    var body: some View {
        ZStack {
            PhotoBackground(name: "calendar_background")
            PhotoBackground(name: "todo_background")
                .opacity(model.tab == 0 ? 1 : 0)
            // The timetable grid reads better over a blurred, lighter background. It is a pre-blurred picture,
            // so fading it in and out during a tab switch costs no live blur.
            PhotoBackground(name: "timetable_background", overlay: Palette.timetableBlurOverlay)
                .opacity(model.tab == 4 ? 1 : 0)
            VStack(spacing: 8) {
                if !model.error.isEmpty {
                    Button { model.error = ""; model.foreground() } label: {
                        Text(model.error + " · 重试").font(.system(size: 14)).foregroundStyle(Palette.danger)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(10).card(Palette.dateControl, radius: 12)
                    }
                    .buttonStyle(.plain)
                }
                if !model.reminderWarning.isEmpty {
                    Button { model.retryReminders() } label: {
                        Text(model.reminderWarning + " · 点击重试").font(.system(size: 12)).foregroundStyle(Palette.warning)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
                if model.ready {
                    GeometryReader { geometry in
                        ZStack(alignment: .bottomTrailing) {
                            // Only the page being left and the page being opened move; pages in between stay
                            // hidden, so jumping from the first tab to the last is one clean slide.
                            ForEach(0..<5, id: \.self) { index in
                                let width = geometry.size.width + 32
                                page(index)
                                    .frame(width: geometry.size.width, height: geometry.size.height)
                                    // Visibility switches instantly (no fade), so the two pages slide side by side like a pager.
                                    .opacity(index == model.tab || index == model.previousTab ? 1 : 0)
                                    .animation(nil, value: model.tab)
                                    .offset(x: index == model.tab ? 0 : index < model.tab ? -width : width)
                                    .allowsHitTesting(index == model.tab)
                                    .accessibilityHidden(index != model.tab)
                            }
                            overlayControls
                        }
                        .clipped()
                    }
                    tabBar
                } else {
                    Spacer()
                    Text("正在读取待办…").foregroundStyle(Palette.textSecondary)
                    Spacer()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
    }

    @ViewBuilder
    private func page(_ index: Int) -> some View {
        switch index {
        case 0: TodoPage()
        case 1: CompletionCalendarView()
        case 2: MemoPage()
        case 3: LedgerPage()
        default: TimetablePage()
        }
    }

    private var showsFab: Bool { model.tab == 0 || model.tab == 2 }

    @ViewBuilder
    private var overlayControls: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if showsFab {
                Button {
                    if model.tab == 2 { model.open(.memoEditor(Memo())) } else { model.open(.taskEditor(TodoTask())) }
                } label: {
                    Image(systemName: "plus").font(.system(size: 26, weight: .medium)).foregroundStyle(Palette.dateText)
                        .frame(width: 56, height: 56).background(Palette.dateControl, in: Circle())
                        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 4)
                .accessibilityLabel(model.tab == 2 ? "新建备忘" : "新建任务")
                .disabled(model.busy)
            }
            if model.undoable != nil && model.tab != 1 {
                UndoBar()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.bottom, 8)
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(0..<5, id: \.self) { index in
                Button { model.switchTab(index) } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tabs[index].0).font(.system(size: 17))
                        Text(tabs[index].1).font(.system(size: 11))
                    }
                    .foregroundStyle(model.tab == index ? Palette.accent : Palette.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(model.tab == index ? Palette.tint : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .padding(.bottom, 4)
    }
}

/// "已完成，5 秒内可撤销" with an undo button; swipe sideways to dismiss.
struct UndoBar: View {
    @EnvironmentObject private var model: AppModel
    @State private var dragX: CGFloat = 0

    var body: some View {
        HStack(spacing: 8) {
            Text(model.undoCaption).font(.system(size: 13)).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
            Button("撤销") { model.undo() }
                .buttonStyle(PillButtonStyle(height: 38))
                .disabled(model.busy)
        }
        .padding(10)
        .frame(minHeight: 64)
        .background {
            ZStack {
                Image("undo_background").resizable().scaledToFill()
                Palette.undoOverlay
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .offset(x: dragX)
        .gesture(DragGesture(minimumDistance: 8)
            .onChanged { value in
                if abs(value.translation.width) > abs(value.translation.height) * 1.3 { dragX = value.translation.width }
            }
            .onEnded { value in
                let distance = value.translation.width
                let fast = abs(value.predictedEndTranslation.width) > 220
                if abs(distance) >= 72 || (abs(distance) >= 12 && fast) {
                    withAnimation(.easeOut(duration: 0.2)) { dragX = distance < 0 ? -500 : 500 }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { model.dismissUndo(); dragX = 0 }
                } else {
                    withAnimation(.easeOut(duration: 0.18)) { dragX = 0 }
                }
            })
    }
}
