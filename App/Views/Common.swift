import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Styles

struct CardBackground: ViewModifier {
    var color: Color = Palette.photoSurface
    var radius: CGFloat = 18
    func body(content: Content) -> some View {
        content.background(color, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

extension View {
    func card(_ color: Color = Palette.photoSurface, radius: CGFloat = 18) -> some View {
        modifier(CardBackground(color: color, radius: radius))
    }

    /// Clear rows for lists drawn over the photo background.
    func clearRow(top: CGFloat = 6, bottom: CGFloat = 6) -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: top, leading: 0, bottom: bottom, trailing: 0))
    }

    /// Native navigation bar over the page photo.
    func pageChrome(_ title: String, background: String = "calendar_background") -> some View {
        self
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .background(PhotoBackground(name: background))
    }
}

struct PillButtonStyle: ButtonStyle {
    var background: Color = Palette.dateControl
    var foreground: Color = Palette.dateText
    var fullWidth = false
    var height: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, 16)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: height)
            .background(background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct Chip: View {
    let label: String
    let selected: Bool
    var height: CGFloat = 36
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 14, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Palette.dateText : Palette.textPrimary)
                .frame(maxWidth: .infinity, minHeight: height)
                .background(selected ? Palette.dateControl : Palette.ledgerSheet, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(selected ? Palette.dateText : .clear, lineWidth: 1.2))
        }
        .buttonStyle(.plain)
    }
}

struct ErrorBanner: View {
    let text: String
    var body: some View {
        if !text.isEmpty {
            Text(text).font(.system(size: 14)).foregroundStyle(Palette.danger).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// The system file picker. Files are copied into the app first, so no security-scoped access is needed.
struct DocumentPicker: UIViewControllerRepresentable {
    let types: [UTType]
    let onPick: (URL) -> Void
    var onCancel: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick, onCancel: onCancel) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        let onCancel: () -> Void
        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) } else { onCancel() }
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { onCancel() }
    }
}

// MARK: - Note images

/// Three thumbnails per row; tap opens the viewer, editable grids show a remove button.
struct NoteImagesView: View {
    let images: [NoteImage]
    var editable = false
    var onRemove: (String) -> Void = { _ in }
    @State private var viewerIndex: Int?

    var body: some View {
        if !images.isEmpty {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Array(images.enumerated()), id: \.element.id) { index, item in
                    ZStack(alignment: .topTrailing) {
                        Thumbnail(id: item.id)
                            .frame(height: 88)
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .contentShape(Rectangle())
                            .onTapGesture { viewerIndex = index }
                            .accessibilityLabel("查看图片 \(index + 1)")
                        if editable {
                            Button { onRemove(item.id) } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 20))
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(Color(hex: "#182230"), Color.white.opacity(0.85))
                                    .padding(4)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("移除图片 \(index + 1)")
                        }
                    }
                }
            }
            .fullScreenCover(item: Binding(get: { viewerIndex.map { ViewerStart(index: $0) } }, set: { viewerIndex = $0?.index })) { start in
                ImageViewer(images: images, start: start.index)
            }
        }
    }
}

private struct ViewerStart: Identifiable {
    let index: Int
    var id: Int { index }
}

struct Thumbnail: View {
    let id: String
    var body: some View {
        ZStack {
            Palette.dateControl
            if let image = UIImage(contentsOfFile: Attachments.url(id, thumbnail: true).path) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo").foregroundStyle(Palette.textSecondary)
            }
        }
    }
}

struct ImageViewer: View {
    let images: [NoteImage]
    @State var current: Int
    @Environment(\.dismiss) private var dismiss

    init(images: [NoteImage], start: Int) {
        self.images = images
        _current = State(initialValue: start)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $current) {
                ForEach(Array(images.enumerated()), id: \.element.id) { index, item in
                    ZoomableImage(id: item.id).tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            VStack {
                HStack {
                    Button("关闭") { dismiss() }.buttonStyle(PillButtonStyle())
                    Spacer()
                    Text("\(current + 1) / \(images.count)").foregroundStyle(.white)
                    Spacer()
                    Color.clear.frame(width: 60, height: 1)
                }
                .padding()
                Spacer()
            }
        }
    }
}

private struct ZoomableImage: View {
    let id: String
    @State private var zoom: CGFloat = 1
    @State private var base: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        Group {
            if let image = UIImage(contentsOfFile: Attachments.url(id).path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(zoom)
                    .offset(offset)
                    .gesture(MagnificationGesture()
                        .onChanged { zoom = min(5, max(1, base * $0)) }
                        .onEnded { _ in base = zoom; if zoom == 1 { offset = .zero; lastOffset = .zero } })
                    .simultaneousGesture(DragGesture()
                        .onChanged { offset = CGSize(width: lastOffset.width + $0.translation.width, height: lastOffset.height + $0.translation.height) }
                        .onEnded { _ in lastOffset = offset }, including: zoom > 1 ? .all : .subviews)
                    .onTapGesture(count: 2) {
                        withAnimation { zoom = 1; base = 1; offset = .zero; lastOffset = .zero }
                    }
            } else {
                Text("图片暂时无法读取").foregroundStyle(.white)
            }
        }
    }
}

/// Picks images from the photo library and stores them as note attachments.
struct AddImagesButton<Label: View>: View {
    @Binding var images: [NoteImage]
    let owner: String
    @Binding var importing: Bool
    @Binding var error: String
    @ViewBuilder var label: () -> Label
    @State private var selection: [PhotosPickerItem] = []

    var body: some View {
        PhotosPicker(selection: $selection, maxSelectionCount: max(1, 9 - images.count), matching: .images) { label() }
            .disabled(importing || images.count >= 9)
            .onChange(of: selection) { _, items in
                guard !items.isEmpty else { return }
                importing = true
                Task { @MainActor in
                    var added: [NoteImage] = []
                    do {
                        for item in items {
                            guard let data = try await item.loadTransferable(type: Data.self) else { throw AppError("图片无法读取") }
                            let mime = item.supportedContentTypes.first?.preferredMIMEType ?? "image/jpeg"
                            added.append(try Attachments.store(data: data, mimeType: mime, owner: owner))
                        }
                        images = Array((images + added).prefix(9))
                        error = ""
                    } catch {
                        for item in added { Attachments.discard(item.id) }
                        self.error = "图片添加失败，请重新选择可读取的图片"
                    }
                    selection = []
                    importing = false
                }
            }
    }
}

// MARK: - Date picker with lunar dates

struct PickerRequest: Identifiable {
    let id = UUID()
    let initial: Int
    let dateOnly: Bool
    let accept: (Int) -> Void
}

struct DatePickerSheet: View {
    let request: PickerRequest
    let weekStart: Int
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Int
    @State private var month: Int
    @State private var dragX: CGFloat = 0
    @State private var error = ""

    init(request: PickerRequest, weekStart: Int) {
        self.request = request
        self.weekStart = weekStart
        let initial = request.initial > 0 ? request.initial : nowMs()
        _draft = State(initialValue: initial)
        _month = State(initialValue: CalendarPlan.monthStart(initial))
    }

    private var monthParts: Clock.Parts { Clock.parts(month) }
    private var labels: [String] { weekStart == 0 ? ["日", "一", "二", "三", "四", "五", "六"] : ["一", "二", "三", "四", "五", "六", "日"] }

    private func turn(_ offset: Int) {
        let next = CalendarPlan.month(month, offset)
        let year = Clock.parts(next).year
        guard year >= 1970 && year <= 2100 else { return }
        month = next
        draft = DatePickerPlan.defaultSelection(draft, next, nowMs())
    }

    private var timeBinding: Binding<Date> {
        Binding(get: { Clock.date(draft) }, set: { value in
            let t = Clock.parts(Clock.ms(value))
            if let next = try? DatePickerPlan.time(draft, hour: t.hour, minute: t.minute) { draft = next }
        })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Button { turn(-1) } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(PillButtonStyle()).accessibilityLabel("上个月")
                        Menu {
                            ForEach((1970...2100).reversed(), id: \.self) { year in
                                Button(String(year)) {
                                    let p = Clock.parts(month)
                                    month = Clock.make(year, p.month, 1, 12)
                                    draft = DatePickerPlan.defaultSelection(draft, month, nowMs())
                                }
                            }
                        } label: {
                            Text("\(String(monthParts.year))年 \(monthParts.month)月").font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(Palette.textPrimary)
                        }
                        .frame(maxWidth: .infinity)
                        Button { turn(1) } label: { Image(systemName: "chevron.right") }
                            .buttonStyle(PillButtonStyle()).accessibilityLabel("下个月")
                    }
                    HStack(spacing: 2) {
                        ForEach(labels, id: \.self) { label in
                            Text("周" + label).font(.system(size: 12)).foregroundStyle(Palette.textPrimary).frame(maxWidth: .infinity)
                        }
                    }
                    grid
                        .offset(x: dragX)
                        .gesture(DragGesture(minimumDistance: 12)
                            .onChanged { value in if abs(value.translation.width) > abs(value.translation.height) { dragX = value.translation.width } }
                            .onEnded { value in
                                let width = value.translation.width
                                withAnimation(.easeOut(duration: 0.2)) { dragX = 0 }
                                if abs(width) > 60 && abs(width) > abs(value.translation.height) { turn(width < 0 ? 1 : -1) }
                            })
                    if !request.dateOnly {
                        VStack(spacing: 10) {
                            DatePicker("时间", selection: timeBinding, displayedComponents: .hourAndMinute)
                                .datePickerStyle(.wheel)
                                .labelsHidden()
                                .frame(maxHeight: 150)
                                .clipped()
                            HStack(spacing: 10) {
                                Button("一小时后") {
                                    let quick = DatePickerPlan.oneHourLater(nowMs())
                                    let q = Clock.parts(quick)
                                    if let next = try? DatePickerPlan.time(draft, hour: q.hour, minute: q.minute) { draft = next }
                                }
                                .buttonStyle(PillButtonStyle(fullWidth: true))
                                Button("当天结束 24:00") {
                                    if let next = try? DatePickerPlan.time(draft, hour: 24, minute: 0) { draft = next; month = CalendarPlan.monthStart(next) }
                                }
                                .buttonStyle(PillButtonStyle(fullWidth: true))
                            }
                            Text("已选：\(DateUtil.formatDateTime(draft))").font(.system(size: 14)).foregroundStyle(Palette.dateText)
                        }
                        .padding(14)
                        .card(Palette.pickerInput, radius: 16)
                    }
                    ErrorBanner(text: error)
                }
                .padding(14)
                .card(Palette.pickerPanel, radius: 24)
                .padding(12)
            }
            .background(PhotoBackground(name: "picker_background", overlay: Palette.pageOverlay))
            .navigationTitle(request.dateOnly ? "选择日期" : "选择日期和时间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") { request.accept(draft); dismiss() }
                }
            }
        }
        .onAppear { DatePickerPlan.loadIfNeeded() }
    }

    private var grid: some View {
        let days = DatePickerPlan.days(month, weekStart)
        let selected = DateUtil.dayKey(draft)
        return VStack(spacing: 3) {
            ForEach(0..<6, id: \.self) { week in
                HStack(spacing: 2) {
                    ForEach(days[(week * 7)..<(week * 7 + 7)]) { day in
                        let isSelected = DateUtil.dayKey(day.value) == selected
                        VStack(spacing: 2) {
                            Text("\(day.number)").font(.system(size: 19, weight: .medium))
                                .foregroundStyle(day.inMonth ? Palette.textPrimary : Palette.textTertiary)
                            Text(day.label).font(.system(size: 10)).lineLimit(1)
                                .foregroundStyle(day.term ? Palette.dateText : Palette.textSecondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(isSelected ? Palette.dateControl : .clear, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(isSelected ? Palette.textSecondary : .clear, lineWidth: 1))
                        .contentShape(Rectangle())
                        .onTapGesture { draft = DatePickerPlan.selectDay(draft, day.value) }
                    }
                }
            }
        }
    }
}
