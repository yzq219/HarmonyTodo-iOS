import SwiftUI
import UniformTypeIdentifiers

// MARK: - Memo list

struct MemoPage: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("重要事件备忘录").font(.system(size: 27, weight: .bold)).foregroundStyle(Palette.textPrimary)
                Text("\(model.memos.count) 条备忘").font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            List {
                if model.memos.isEmpty {
                    Text("暂无备忘，记下值得留住的重要事件").foregroundStyle(Palette.textSecondary)
                        .padding(.top, 48).frame(maxWidth: .infinity).clearRow()
                }
                ForEach(model.memos) { memo in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(memo.title).font(.system(size: 18, weight: .medium)).foregroundStyle(Palette.textPrimary).lineLimit(2)
                        if !memo.content.isEmpty {
                            Text(memo.content).font(.system(size: 14)).foregroundStyle(Palette.textSecondary).lineLimit(3)
                        }
                        HStack {
                            Text(DateUtil.formatDate(memo.updatedAt)).font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                            Spacer()
                            if !memo.noteImages.isEmpty {
                                Text("\(memo.noteImages.count) 张图片").font(.system(size: 12)).foregroundStyle(Palette.dateText)
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                    .contentShape(Rectangle())
                    .onTapGesture { model.open(.memoDetail(memo.id)) }
                    .clearRow()
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) { model.removeMemo(memo) } label: { Label("删除", systemImage: "trash") }
                    }
                }
                Color.clear.frame(height: model.undoable != nil ? 170 : 96).clearRow()
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }
}

// MARK: - Memo editor

struct MemoEditorView: View {
    @EnvironmentObject private var model: AppModel
    let initial: Memo
    @State private var title: String
    @State private var content: String
    @State private var noteImages: [NoteImage]
    @State private var importing = false
    @State private var error = ""
    @State private var owner = ""
    @State private var confirmCancel = false

    init(initial: Memo) {
        self.initial = initial
        _title = State(initialValue: initial.title)
        _content = State(initialValue: initial.content)
        _noteImages = State(initialValue: initial.noteImages)
    }

    private var dirty: Bool {
        importing || title != initial.title || content != initial.content || noteImages.map { $0.id } != initial.noteImages.map { $0.id }
    }

    private func submit() {
        if title.trimmed.isEmpty { error = "请填写备忘标题"; return }
        var memo = initial
        memo.title = title.trimmed
        memo.content = content
        memo.noteImages = noteImages
        error = ""
        model.saveMemo(memo)
    }

    var body: some View {
        Form {
            if !error.isEmpty || !model.error.isEmpty {
                Section { ErrorBanner(text: error.isEmpty ? model.error : error) }
            }
            Section {
                TextField("记下重要的事", text: $title).accessibilityLabel("备忘标题")
            }
            Section {
                TextField("添加正文（可选）", text: $content, axis: .vertical)
                    .lineLimit(8...30)
                    .accessibilityLabel("备忘正文")
                NoteImagesView(images: noteImages, editable: true) { id in noteImages.removeAll { $0.id == id } }
                AddImagesButton(images: $noteImages, owner: owner, importing: $importing, error: $error) {
                    Label(importing ? "添加中…" : "添加图片", systemImage: "photo.on.rectangle")
                }
            }
        }
        .disabled(model.busy)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .pageChrome(initial.id.isEmpty ? "新建备忘" : "编辑备忘")
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { if dirty { confirmCancel = true } else { model.back() } }.disabled(model.busy || importing)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(model.busy ? "保存中" : "保存") { submit() }.disabled(model.busy || importing).fontWeight(.semibold)
            }
        }
        .confirmationDialog("有尚未保存的修改", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("放弃并返回", role: .destructive) { model.editorDirty = false; model.back() }
            Button("继续编辑", role: .cancel) {}
        }
        .onAppear { if owner.isEmpty { owner = Attachments.pin(noteImages.map { $0.id }) } }
        .onDisappear { Attachments.release(owner) }
        .onChange(of: dirty) { _, value in model.editorDirty = value }
    }
}

// MARK: - Memo detail

struct MemoDetailView: View {
    @EnvironmentObject private var model: AppModel
    let memoId: String

    var body: some View {
        Group {
            if let memo = model.memos.first(where: { $0.id == memoId }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text(memo.title).font(.system(size: 28, weight: .bold)).foregroundStyle(Palette.textPrimary)
                        Text("更新于 \(DateUtil.formatDateTime(memo.updatedAt))").font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                        if !memo.content.isEmpty {
                            Text(memo.content).font(.system(size: 16)).foregroundStyle(Palette.textPrimary).textSelection(.enabled)
                        }
                        NoteImagesView(images: memo.noteImages)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .card()
                    .padding(16)
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button("编辑") { model.open(.memoEditor(memo)) }.disabled(model.busy)
                    }
                }
            } else {
                Text("备忘已删除").foregroundStyle(Palette.textSecondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .pageChrome("备忘详情")
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var theme = 0
    @State private var completed = false
    @State private var weekStart = 1
    @State private var share: ShareFile?
    @State private var importing = false
    @State private var pendingBackup: Backup?
    @State private var importError = ""
    @State private var reading = false
    @State private var loaded = false

    /// Large backups (images are embedded) are decoded off the main thread; the confirmation
    /// waits until the picker has finished dismissing so it can present.
    private func read(_ url: URL) {
        reading = true
        Task.detached(priority: .userInitiated) {
            let result: Result<Backup, Error>
            do { result = .success(try ImportService.read(url)) } catch { result = .failure(error) }
            try? await Task.sleep(nanoseconds: 400_000_000)
            await MainActor.run {
                reading = false
                switch result {
                case .success(let backup): pendingBackup = backup
                case .failure(let error): importError = errorText(error, "无法读取所选文件")
                }
            }
        }
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private func save() {
        var settings = model.settings
        settings.themeMode = ["auto", "light", "dark"][theme]
        settings.showCompleted = completed
        settings.weekStartDay = weekStart
        model.saveSettings(settings)
    }

    var body: some View {
        Form {
            if !model.error.isEmpty { Section { ErrorBanner(text: model.error) } }
            Section {
                Picker("主题", selection: $theme) {
                    Text("跟随系统").tag(0); Text("浅色").tag(1); Text("深色").tag(2)
                }
                Toggle("默认显示已完成", isOn: $completed)
                Picker("一周起始日", selection: $weekStart) {
                    Text("周日").tag(0); Text("周一").tag(1)
                }
            }
            Section {
                Button("导出 JSON") { share = model.export("json") }
                Button("导出 CSV") { share = model.export("csv") }
                Button("从 JSON 备份导入") { importError = ""; importing = true }
                    .disabled(reading)
                if reading {
                    HStack(spacing: 8) { ProgressView(); Text("正在读取备份…").foregroundStyle(Palette.textSecondary) }
                }
                if !importError.isEmpty { ErrorBanner(text: importError) }
            } header: {
                Text("数据")
            } footer: {
                Text("JSON 包含任务、备忘录及图片、回收箱、完成日志、课表和设置；CSV 仅导出正常任务。导入鸿蒙版或本 App 导出的 JSON 会替换当前全部数据。")
            }
            Section {
                Text(version.isEmpty ? "汐汐Todo · 数据仅保存在本机" : "汐汐Todo 版本 \(version) · 数据仅保存在本机")
                    .font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                Text(AppGroup.status).font(.system(size: 12))
                    .foregroundStyle(AppGroup.isShared ? Palette.textSecondary : Palette.warning)
                    .textSelection(.enabled)
                if !WidgetHeartbeat.summary.isEmpty {
                    Text(WidgetHeartbeat.summary).font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                        .textSelection(.enabled)
                }
            }
        }
        .disabled(model.busy)
        .scrollContentBackground(.hidden)
        .pageChrome("设置")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("保存") { save() }.fontWeight(.semibold) }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            theme = ["auto", "light", "dark"].firstIndex(of: model.settings.themeMode) ?? 0
            completed = model.settings.showCompleted
            weekStart = model.settings.weekStartDay
        }
        .sheet(item: $share) { file in ShareSheet(url: file.url).ignoresSafeArea() }
        .sheet(isPresented: $importing) {
            DocumentPicker(types: [.json]) { url in
                importing = false
                read(url)
            } onCancel: {
                importing = false
            }
            .ignoresSafeArea()
        }
        .alert("导入并替换全部数据？", isPresented: Binding(get: { pendingBackup != nil }, set: { if !$0 { pendingBackup = nil } })) {
            Button("取消", role: .cancel) {}
            Button("导入", role: .destructive) { if let backup = pendingBackup { model.importBackup(backup) } }
        } message: {
            if let backup = pendingBackup {
                Text("备份含 \(backup.tasks.count) 项任务、\(backup.memos.count) 条备忘、\(backup.ledgerEntries.count) 笔记账、\(backup.courses.count) 门课。当前 App 里的数据会被替换，无法撤销。")
            }
        }
    }
}
