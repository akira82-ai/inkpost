import AppKit
import SwiftUI
import UniformTypeIdentifiers
import PublishKit

// Logical point values and colors from the approved HTML specification.
enum InkStyle {
    static let paper = Color(hex: 0xFCFBF7)
    static let ink = Color(hex: 0x252923)
    static let muted = Color(hex: 0x85877E)
    static let placeholder = Color(hex: 0xA1A596)
    static let line = Color(hex: 0xE8E7DF)
    static let selected = Color(hex: 0xDCE3D3)
    static let selectedLine = Color(hex: 0xC3CCBA)
    static let warning = Color(hex: 0xAA7850)
    static func font(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom("Avenir Next", size: size).weight(weight)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

struct QuietIcon: View {
    let symbol: String
    let label: String
    var size: CGFloat = 26
    let action: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size == 30 ? 17 : 15, weight: .regular))
                .foregroundStyle(Color(hex: size == 30 ? 0x767F6D : 0xA5A99C))
                .frame(width: size, height: size)
                .background(hovered ? Color(hex: 0xECEEE5) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovered = $0 }.help(label).accessibilityLabel(label)
    }
}

private struct ComposerActionColor: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content.foregroundStyle(Color(hex: isEnabled ? 0x46643E : 0xA1A596))
    }
}

private struct DraftToolHint {
    let title: String
    let button: Anchor<CGRect>
    let alignLeading: Bool
    let hovering: Bool
}

private struct DraftToolbarAnchors: PreferenceKey {
    var line: Anchor<CGRect>?
    var hints: [DraftToolHint] = []

    static var defaultValue: Self { Self() }
    static func reduce(value: inout Self, nextValue: () -> Self) {
        let next = nextValue()
        value.line = next.line ?? value.line
        value.hints.append(contentsOf: next.hints)
    }
}

private struct DraftTool: View {
    let title: String
    let symbol: String
    var busy = false
    var alignHintLeading = false
    let action: () -> Void
    @State private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            Group {
                if busy { ProgressView().controlSize(.mini) }
                else if symbol == "title" {
                    Text(verbatim: "T").font(.system(size: 15))
                } else if symbol == "proofreading" {
                    ZStack(alignment: .bottomTrailing) {
                        Text(verbatim: "A").font(.system(size: 11))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        Image(systemName: "checkmark").font(.system(size: 8, weight: .semibold))
                    }.frame(width: 15, height: 15)
                } else {
                    Image(systemName: symbol).font(.system(size: 15))
                }
            }
            .frame(width: 25, height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .focused($focused)
        .disabled(busy)
        .accessibilityLabel(title)
        .anchorPreference(key: DraftToolbarAnchors.self, value: .bounds) { button in
            guard hovering || focused else { return DraftToolbarAnchors() }
            return DraftToolbarAnchors(hints: [DraftToolHint(title: title, button: button, alignLeading: alignHintLeading, hovering: hovering)])
        }
        .onHover { hovering = $0 }
    }
}

struct ComposerFields: View {
    @Bindable var model: DispatchModel
    var bodyFocusRequest: UUID?
    let onImages: (Data) -> Void
    let onFiles: ([String]) -> Void
    let controller: DispatchController
    @State private var topics = TopicController()
    @State private var titles = TitleController()
    @State private var layout = LayoutController()
    @State private var writing = WritingController()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var mainWindow: NSWindow? = nil
    @State private var writingContentHeight: CGFloat = 240
    @State private var composerHeight: CGFloat = 0
    @State private var writingAnchor: (frame: NSRect, composerHeight: CGFloat)?
    @State private var writingRange = NSRange(location: 0, length: 0)
    @State private var proofreading = ProofreadingController()
    @State private var expandedSuggestions = false
    @State private var bodySelection: EditorSelection?
    @State private var confirmClear = false
    @FocusState private var titleFocused: Bool
    private var editable: Bool { model.overallPhase == .pending }
    @State private var writingActive = false
    private var hasBody: Bool { !model.markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Text("主题").font(.system(size: 12)).foregroundStyle(.secondary)
                    .frame(width: 49, alignment: .leading)
                TextField("主题（选填）", text: $model.title)
                    .font(.system(size: 13, weight: .semibold)).textFieldStyle(.plain)
                    .focused($titleFocused).disabled(!editable)
                    .accessibilityLabel("主题，选填").frame(height: 30)
            }.padding(.horizontal, 14).padding(.vertical, 9)
            ComposerLine()
            VStack(alignment: .leading, spacing: 4) {
                ZStack(alignment: .topLeading) {
                    PasteEditor(text: $model.markdown, enabled: editable && !writingActive, onImages: onImages,
                                onFiles: onFiles, focusRequest: bodyFocusRequest, selection: bodySelection,
                                onSelection: { writingRange = $0 })
                    if model.markdown.isEmpty {
                        Text("写点什么…").font(.system(size: 13)).foregroundStyle(.secondary)
                            .padding(.top, 8).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }.frame(height: 217)
                if editable && !writingActive, let message = proofreading.message ?? layout.message ?? topics.message ?? titles.message {
                    Text(message).font(.caption)
                }
                if editable && !writingActive && !proofreading.suggestions.isEmpty { proofreadingResults }
            }.padding(.horizontal, 14).padding(.top, 8)
            HStack(alignment: .bottom, spacing: 8) {
                AttachmentStrip(model: model, controller: controller)
                Spacer(minLength: 0)
                Text("\(model.markdown.count) 字").font(.system(size: 11)).monospacedDigit()
                    .foregroundStyle(.secondary)
            }.padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 12)
            ComposerLine()
                .anchorPreference(key: DraftToolbarAnchors.self, value: .bounds) { DraftToolbarAnchors(line: $0) }
            HStack(spacing: 6) {
                tools
                Spacer(minLength: 0)
                if model.overallPhase == .needLogin {
                    Button("跳过", action: controller.skipWaitingLogins)
                        .disabled(model.isHandingOff || model.isSettling)
                } else if model.overallPhase == .preparing {
                    Button("停止", action: controller.cancel)
                }
                DispatchAction(model: model, controller: controller)
            }.padding(.horizontal, 11).padding(.vertical, 8).disabled(writingActive)
            if writingActive {
                ComposerLine()
                WritingPanel(writing: writing, contentHeight: writingContentHeight,
                             adopt: adoptWriting, cancel: endWriting)
                    .transition(reduceMotion ? .identity : .opacity)
            }
        }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                composerHeight = height
                guard let anchor = writingAnchor, let window = mainWindow,
                      let screen = window.screen else { return }
                let visible = screen.visibleFrame
                let newHeight = min(anchor.frame.height + height - anchor.composerHeight, visible.height - 16)
                let top = min(anchor.frame.maxY, visible.maxY - 8)
                var frame = window.frame
                frame.size.height = newHeight
                frame.origin.y = max(visible.minY + 8, top - newHeight)
                if frame != window.frame { window.setFrame(frame, display: true) }
                if !writingActive { writingAnchor = nil }
            }
            .overlayPreferenceValue(DraftToolbarAnchors.self) { anchors in
                if let line = anchors.line,
                   let hint = anchors.hints.first(where: \.hovering) ?? anchors.hints.first {
                    GeometryReader { geometry in
                        let button = geometry[hint.button]
                        Color.clear.frame(width: 0, height: 0)
                            .overlay(alignment: hint.alignLeading ? .bottomLeading : .bottom) {
                                Text(hint.title).font(.system(size: 11)).fixedSize()
                                    .padding(.horizontal, 7).padding(.vertical, 4)
                                    .foregroundStyle(.white)
                                    .background(Color(hex: 0x27282C), in: RoundedRectangle(cornerRadius: 5))
                            }
                            .offset(x: hint.alignLeading ? button.minX : button.midX,
                                    y: geometry[line].minY)
                    }
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .onChange(of: model.markdown) { _, body in if body.isEmpty { controller.clearWritingDraft() }; topics.contentChanged(to: body); titles.cancel(); layout.cancel(); proofreading.draftChanged(model) }
            .onChange(of: model.title) { topics.cancel(); titles.cancel(); proofreading.draftChanged(model) }
            .onChange(of: model.selectedPlatforms) { topics.cancel(); titles.cancel() }
            .onChange(of: editable) { topics.cancel(); titles.cancel(); layout.cancel(); proofreading.reset() }
            .onChange(of: editable) { _, value in
                if !value { endWriting() }
            }
            .onDisappear { endWriting(); topics.cancel(); titles.cancel(); layout.cancel(); proofreading.reset() }
    }

    private func endWriting() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { writingActive = false }
        writing.cancel()
    }

    private func adoptWriting() {
        guard editable, let body = writing.adopt(into: model.markdown) else { return }
        if writing.whole { controller.recordWritingReplacement(body) }
        model.markdown = body
        endWriting()
    }

    var tools: some View {
        HStack(spacing: 2) {
            DraftTool(title: "AI 扩写", symbol: "sparkles") {
                layout.cancel(); proofreading.reset(); bodySelection = nil
                if let window = mainWindow, let screen = window.screen {
                    writingAnchor = (window.frame, composerHeight)
                    writingContentHeight = min(240, max(120, screen.visibleFrame.height - window.frame.height - 120))
                }
                writing.start(body: model.markdown, range: writingRange)
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { writingActive = true }
            }.disabled(!editable || !hasBody)
            if editable && writing.canUndo(model.markdown) {
                DraftTool(title: "撤销 AI 替换", symbol: "arrow.uturn.backward") {
                    if let previous = writing.undo(model.markdown) {
                        if writing.lastAdoptionWasWhole { controller.undoWritingReplacement() }
                        model.markdown = previous
                    }
                }
            }
            DraftTool(title: "优化排版", symbol: "text.alignleft", busy: layout.isGenerating, alignHintLeading: true) {
                layout.format(for: model)
            }.disabled(!editable || !hasBody)
            DraftTool(title: "文字检查", symbol: "proofreading", busy: proofreading.isChecking) {
                expandedSuggestions = false
                proofreading.check(model)
            }.disabled(!editable || (!hasBody && model.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            toolSeparator
            DraftTool(title: "生成标题", symbol: "title", busy: titles.isGenerating) {
                titles.generate(for: model)
            }.disabled(!editable || !hasBody || !model.title.isEmpty)
            DraftTool(title: "生成话题", symbol: "number", busy: topics.isGenerating) {
                topics.generate(for: model)
            }.disabled(!editable || !hasBody)
            toolSeparator
            DraftTool(title: "清空正文", symbol: "trash") {
                confirmClear = true
            }.disabled(!editable || model.markdown.isEmpty)
        }
        .alert("清空正文？", isPresented: $confirmClear) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { controller.clearWritingDraft(); model.markdown = "" }
        }
    }

    private var toolSeparator: some View {
        Rectangle().fill(ComposerStyle.line).frame(width: 1, height: 26)
            .padding(.leading, 4).padding(.trailing, 3)
    }

    private var proofreadingResults: some View {
        let suggestions = proofreading.suggestions
        return VStack(alignment: .leading, spacing: 5) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(expandedSuggestions ? suggestions : Array(suggestions.prefix(1))) { item in
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 4) {
                                    Button { locate(item) } label: {
                                        Text(item.original).underline().modifier(ComposerActionColor())
                                    }
                                    Text("→")
                                    Text(item.replacement.isEmpty ? "删除" : item.replacement)
                                }
                                Text(item.reason).foregroundStyle(InkStyle.muted)
                            }
                            Spacer(minLength: 6)
                            Button("替换") { proofreading.replace(item.id, in: model) }.modifier(ComposerActionColor())
                            Button("忽略") { proofreading.ignore(item.id) }.modifier(ComposerActionColor())
                        }
                    }
                }
            }.frame(maxHeight: expandedSuggestions && suggestions.count > 1 ? 120 : nil)
                .fixedSize(horizontal: false, vertical: !expandedSuggestions || suggestions.count < 2)
            if suggestions.count > 1 {
                Button(expandedSuggestions ? "收起" : "还有 \(suggestions.count - 1) 条") {
                    expandedSuggestions.toggle()
                }.modifier(ComposerActionColor())
            }
        }
        .font(InkStyle.font(11))
        .buttonStyle(.plain)
        .padding(8)
        .background(InkStyle.selected.opacity(0.4), in: RoundedRectangle(cornerRadius: 7))
        .padding(.bottom, 8)
    }

    private func locate(_ item: ProofreadingController.Suggestion) {
        guard let location = proofreading.location(item.id, in: model) else { return }
        if location.isTitle {
            titleFocused = true
            DispatchQueue.main.async {
                guard let current = proofreading.location(item.id, in: model),
                      let editor = NSApp.keyWindow?.firstResponder as? NSTextView,
                      editor.isFieldEditor, editor.string == model.title else { return }
                editor.setSelectedRange(current.range)
                editor.scrollRangeToVisible(current.range)
            }
        } else {
            bodySelection = EditorSelection(text: model.markdown, range: location.range)
        }
    }

}

struct EditorSelection {
    let id = UUID()
    let text: String
    let range: NSRange
}

struct PasteEditor: NSViewRepresentable {
    @Binding var text: String
    let enabled: Bool
    let onImages: (Data) -> Void
    let onFiles: ([String]) -> Void
    var focusRequest: UUID?
    var selection: EditorSelection?
    var onSelection: ((NSRange) -> Void)?
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.drawsBackground = false
        // Match the initial clip width so autoresizing does not preserve a fixed width offset.
        let editor = ImagePasteTextView(frame: NSRect(origin: .zero, size: scroll.contentSize))
        editor.delegate = context.coordinator; editor.isRichText = false
        editor.registerForDraggedTypes([.fileURL, .png, .tiff, .init(UTType.jpeg.identifier)])
        editor.font = NSFont.systemFont(ofSize: 13)
        editor.textColor = NSColor.textColor
        editor.drawsBackground = false
        editor.focusRingType = .none
        editor.insertionPointColor = editor.textColor ?? .textColor
        editor.isVerticallyResizable = true; editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]; editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.lineFragmentPadding = 0
        // The footer is a separate sibling of the scrolling editor.
        editor.textContainerInset = NSSize(width: 0, height: 8)
        editor.textContainer?.lineFragmentPadding = 0
        let paragraph = NSMutableParagraphStyle()
        // Use inter-line spacing rather than stretching the font line box and caret.
        paragraph.lineSpacing = max(0, 23 - (editor.layoutManager?.defaultLineHeight(for: editor.font!) ?? 18))
        editor.defaultParagraphStyle = paragraph
        editor.typingAttributes = [.font: editor.font!, .paragraphStyle: paragraph, .foregroundColor: editor.textColor!]
        scroll.documentView = editor
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let editor = scroll.documentView as? ImagePasteTextView else { return }
        if editor.string != text { editor.string = text }
        editor.isSelectable = true
        editor.isEditable = enabled; editor.onImages = onImages; editor.onFiles = onFiles
        editor.needsLayout = true
        if enabled, let focusRequest, context.coordinator.lastFocusRequest != focusRequest {
            context.coordinator.lastFocusRequest = focusRequest
            editor.requestBodyFocus()
        }
        if enabled, let selection, context.coordinator.lastSelection != selection.id {
            context.coordinator.lastSelection = selection.id
            if editor.string == selection.text {
                editor.requestBodyFocus()
                editor.setSelectedRange(selection.range)
                editor.scrollRangeToVisible(selection.range)
            }
        }
    }
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PasteEditor
        var lastFocusRequest: UUID?
        var lastSelection: UUID?
        init(_ parent: PasteEditor) { self.parent = parent }
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            let range = view.selectedRange()
            DispatchQueue.main.async { [weak self] in
                guard view.selectedRange() == range else { return }
                self?.parent.onSelection?(range)
            }
        }
        func textDidChange(_ notification: Notification) {
            if let view = notification.object as? NSTextView { parent.text = view.string }
        }
    }
}

final class ImagePasteTextView: NSTextView {
    var onImages: ((Data) -> Void)?
    var onFiles: (([String]) -> Void)?
    private var pendingBodyFocus = false
    func requestBodyFocus() {
        pendingBodyFocus = true
        schedulePendingBodyFocus()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // AppKit is still attaching the view here; never reorder/activate its window synchronously.
        schedulePendingBodyFocus()
    }
    private func schedulePendingBodyFocus() {
        DispatchQueue.main.async { [weak self] in self?.applyPendingBodyFocus() }
    }
    private func applyPendingBodyFocus() {
        guard pendingBodyFocus, isEditable, let window else { return }
        // Consume before entering AppKit, whose callbacks can re-enter the view lifecycle.
        pendingBodyFocus = false
        window.makeFirstResponder(self)
    }
    private static let imageTypes: [NSPasteboard.PasteboardType] = [.png, .tiff, .init(UTType.jpeg.identifier)]
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        for type in [.fileURL] + Self.imageTypes {
            if readSelection(from: pasteboard, type: type) { return true }
        }
        return super.performDragOperation(sender)
    }
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [.fileURL] + Self.imageTypes + super.readablePasteboardTypes.filter { !Self.imageTypes.contains($0) && $0 != .fileURL }
    }
    override func readSelection(from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard isEditable else { return false }
        if type == .fileURL {
            let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier]]
            guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !urls.isEmpty, let onFiles else { return false }
            onFiles(urls.map(\.path)); return true
        }
        if Self.imageTypes.contains(type) {
            guard let data = pasteboard.data(forType: type), let onImages else { return false }
            onImages(data); return true
        }
        return super.readSelection(from: pasteboard, type: type)
    }
}

struct AttachmentStrip: View {
    let model: DispatchModel
    let controller: DispatchController
    @State private var dragging: String?
    @State private var dropTarget: String?
    @State private var preview: String?
    private var editable: Bool { model.overallPhase == .pending }
    var body: some View {
        HStack(spacing: 6) {
            ForEach(model.assetPaths, id: \.self) { path in
                AttachmentTile(path: path, data: model.assetData[path],
                    editable: editable, dragging: dragging == path,
                    dragStarted: { dragging = path; dropTarget = nil }, dragEnded: clearDrag,
                    accepts: { model.overallPhase == .pending && model.assetPaths.contains($0) && model.assetPaths.contains(path) },
                    targeted: { value in
                        if value { dropTarget = path }
                        else if dropTarget == path { dropTarget = nil }
                    },
                    dropped: { source in controller.moveAsset(source, before: path); clearDrag() },
                    open: { preview = path }, remove: { controller.removeAsset(path) })
                    .overlay(alignment: .leading) {
                        if dropTarget == path {
                            Capsule().fill(Color(hex: 0x8A9779)).frame(width: 2).offset(x: -5).allowsHitTesting(false)
                        }
                    }
            }
        }
        .onChange(of: editable) { _, value in if !value { clearDrag() } }
        .onChange(of: model.assetPaths) { _, paths in
            if let dragging, !paths.contains(dragging) { clearDrag() }
        }
        .onDisappear(perform: clearDrag)
        .sheet(item: Binding(get: { preview.map(PreviewAsset.init) }, set: { preview = $0?.path })) { item in
            ZStack(alignment: .topTrailing) {
                Color(hex: 0x20271F)
                if let image = model.assetData[item.path].flatMap(NSImage.init(data:)) {
                    Image(nsImage: image).resizable().scaledToFit().padding(40)
                }
                QuietIcon(symbol: "xmark", label: "关闭图片预览", size: 30) { preview = nil }.padding(12)
            }.frame(minWidth: 560, minHeight: 420).onExitCommand { preview = nil }
        }
    }
    private func clearDrag() { dragging = nil; dropTarget = nil }

}
private struct PreviewAsset: Identifiable { let path: String; var id: String { path } }

private struct AttachmentTile: View {
    let path: String
    let data: Data?
    private var name: String { URL(fileURLWithPath: path).lastPathComponent }
    let editable: Bool
    let dragging: Bool
    let dragStarted: () -> Void
    let dragEnded: () -> Void
    let accepts: (String) -> Bool
    let targeted: (Bool) -> Void
    let dropped: (String) -> Void
    let open: () -> Void
    let remove: () -> Void
    @State private var hovered = false
    @FocusState private var focused: Bool
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: open) {
                GeometryReader { geometry in
                    if let image = data.flatMap(NSImage.init(data:)) {
                        Image(nsImage: image).resizable().scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                    }
                }.background(Color(hex: 0xEEEEE7)).clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(InkStyle.ink.opacity(0.07)))
            }.buttonStyle(.plain).focused($focused).accessibilityLabel("预览图片 \(name)")
                .overlay {
                    AttachmentDragSource(path: path, data: data, editable: editable,
                        started: dragStarted, ended: dragEnded, clicked: { focused = true; open() },
                        removed: remove, hovered: { hovered = $0 },
                        accepts: accepts, targeted: targeted, dropped: dropped)
                        .accessibilityHidden(true)
                }
            if editable {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 9))
                        .foregroundStyle(Color(hex: 0x4E5648)).frame(width: 17, height: 17)
                        .background(InkStyle.paper.opacity(0.92), in: Circle()).shadow(color: .black.opacity(0.13), radius: 2, y: 1)
                }.buttonStyle(.plain).padding(1).help("移除图片")
                    .opacity(hovered || focused ? 1 : 0)
                    .accessibilityLabel("移除图片 \(name)")
                    .accessibilityHidden(!hovered && !focused)
            }
        }.frame(width: 29, height: 28)
            .opacity(dragging ? 0.35 : 1).scaleEffect(dragging ? 0.94 : 1)
            .onHover { hovered = $0 }
    }
}

struct ChannelPresentation: Identifiable {
    let id: String
    let platform: PlatformID?
    let name: String
    let badge: String
    let tone: UInt32
    var available: Bool { platform?.isAvailable == true }
    var displayName: String { platform == .wechatSticker ? "微信贴图" : name }
    static let all: [Self] = {
        let styled: [Self] = [
            .init(id: "zhihu", platform: .zhihu, name: "知乎", badge: "知", tone: 0x3C78B6),
            .init(id: "jike", platform: .jike, name: "即刻", badge: "即", tone: 0xC6A344),
            .init(id: "x", platform: .x, name: "X", badge: "𝕏", tone: 0x31332F),
            .init(id: "weibo", platform: .weibo, name: "微博", badge: "微", tone: 0xD85B43),
            .init(id: "juejin", platform: .juejin, name: "掘金沸点", badge: "掘", tone: 0x1E80FF),
            .init(id: "bilibili", platform: .bilibili, name: "B站动态", badge: "B", tone: 0x1682A6)
        ]
        let styledPlatforms = Set(styled.compactMap(\.platform))
        return styled + PlatformID.allCases.filter { $0 != .simFixture && !styledPlatforms.contains($0) }.map {
            Self(id: $0.id, platform: $0, name: $0.title, badge: String($0.title.prefix(1)), tone: 0x44473F)
        }
    }()
    @MainActor func isSelected(in model: DispatchModel) -> Bool { platform.map { model.selectedPlatforms.contains($0) } ?? false }
}
struct ChannelBadge: View {
    let channel: ChannelPresentation
    var size: CGFloat = 17
    var body: some View {
        Text(channel.badge).font(InkStyle.font(size == 17 ? 10 : 14, weight: .semibold))
            .foregroundStyle(.white).frame(width: size, height: size)
            .background(Color(hex: channel.tone), in: RoundedRectangle(cornerRadius: size == 17 ? 4 : 7))
    }
}

struct ChannelGrid: View {
    let model: DispatchModel
    let controller: DispatchController
    @Binding var picking: Bool
    @FocusState private var pickerFocused: Bool
    private var channels: [ChannelPresentation] { ChannelPresentation.all.filter(\.available) }
    private var editing: Bool { model.overallPhase == .pending }

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Text("投递到").font(.system(size: 12)).foregroundStyle(.secondary)
                .frame(width: 49, height: 30, alignment: .leading)
            HStack(alignment: .top, spacing: 6) {
                ChannelTagLayout {
                    ForEach(channels.filter { channel in
                        if editing { return channel.isSelected(in: model) }
                        return channel.platform.map { model.taskPlatforms.contains($0) } ?? false
                    }) { channel in
                        Group {
                            if editing {
                                Button {
                                    if let platform = channel.platform { controller.select(platform) }
                                } label: { label(channel) }
                                .accessibilityAddTraits(channel.isSelected(in: model) ? .isSelected : [])
                            } else if let platform = channel.platform, controller.canRetry(platform) {
                                Button { controller.retry(platform) } label: { label(channel) }
                                    .disabled(model.overallPhase == .preparing || model.isHandingOff || model.isSettling)
                                    .accessibilityLabel("重试\(channel.name)")
                            } else if let status = status(for: channel), status.canOpen, let platform = channel.platform, platform.usesBrowser {
                                Button { controller.openChannel(platform) } label: { label(channel) }
                                    .disabled(model.isHandingOff || model.isSettling)
                                    .help("\(channel.name)：\(status.title)，点击前往对应页面")
                                    .accessibilityLabel("\(channel.name)，\(status.title)，前往对应页面")
                            } else {
                                label(channel)
                            }
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                        .background(ComposerStyle.field, in: Capsule())
                        .overlay(Capsule().strokeBorder(ComposerStyle.line))
                        .fixedSize()
                    }
                }.padding(.top, 3).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                if editing {
                    Button { picking.toggle() } label: {
                        Image(systemName: "plus").font(.system(size: 17))
                            .frame(width: 30, height: 30)
                            .background(RoundedRectangle(cornerRadius: 6).strokeBorder(ComposerStyle.line))
                            .contentShape(Rectangle())
                    }.buttonStyle(.borderless).accessibilityLabel("调整投递渠道")
                    .focused($pickerFocused)
                    .anchorPreference(key: ChannelPickerAnchor.self, value: .bounds) { $0 }
                    .onChange(of: picking) { wasOpen, isOpen in
                        if wasOpen && !isOpen && editing { pickerFocused = true }
                    }
                }
            }
        }.padding(.horizontal, 14).padding(.vertical, 9)
            .onChange(of: editing) { _, editable in if !editable { picking = false } }
    }

    private func status(for channel: ChannelPresentation) -> ChannelStatusPresentation? {
        guard !editing, let platform = channel.platform, model.taskPlatforms.contains(platform),
              let phase = model.platformPhase[platform], phase != .pending else { return nil }
        return ChannelStatusPresentation(phase: phase)
    }

    private func label(_ channel: ChannelPresentation) -> some View {
        HStack(spacing: 6) {
            Text(channel.displayName).font(.system(size: 11)).lineLimit(1)
            Group {
                if let status = status(for: channel) {
                    statusIcon(status, channel: channel)
                } else if editing {
                    Image(systemName: "xmark").font(.system(size: 9))
                        .foregroundStyle(Color(hex: 0x0566D8))
                }
            }.frame(width: 12, height: 12).accessibilityHidden(true)
        }.padding(.horizontal, 8).frame(height: 24)
            .contentShape(Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(editing ? "移除" + channel.name : channel.name)
            .accessibilityValue(status(for: channel)?.title ?? "已选择")
    }

    @ViewBuilder private func statusIcon(_ status: ChannelStatusPresentation, channel: ChannelPresentation) -> some View {
        if status == .filling {
            ProgressView().controlSize(.mini)
        } else {
            let canRetry = channel.platform.map { controller.canRetry($0) } == true
            Image(systemName: canRetry ? "arrow.clockwise" : status == .ready ? "checkmark.circle" : "exclamationmark.circle")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(Color(hex: status == .ready ? 0x567749 : 0xA16C42))
        }
    }
}

struct DispatchAction: View {
    let model: DispatchModel
    let controller: DispatchController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    private var filling: Bool { model.overallPhase == .preparing }
    private var title: String {
        if model.isHandingOff { return "正在打开…" }
        if model.isSettling { return "正在交还浏览器…" }
        switch model.overallPhase {
        case .pending:
            if model.selectedPlatforms == [.wechatMoments] { return "准备朋友圈素材" }
            return model.isDraftEmpty ? "直达渠道" : "开始填写"
        case .preparing: return "正在填写 · \(model.currentPlatform?.title ?? "所选渠道")"
        case .needLogin: return "我已登录，继续"
        case .awaitingConfirm:
            return model.taskPlatforms == [.wechatMoments] ? "完成" : "去手工发布"
        default: return model.taskPlatforms == [.wechatMoments] ? "返回编辑" : "去查看"
        }
    }
    var body: some View {
        Button(action: act) {
            HStack(spacing: 9) {
                if filling {
                    Circle().fill(Color(hex: 0xCEDBBF)).frame(width: 5, height: 5)
                        .opacity(reduceMotion || !pulse ? 1 : 0.3).scaleEffect(reduceMotion || !pulse ? 1 : 0.7)
                        .onAppear { pulse = true }.onDisappear { pulse = false }
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.65).repeatForever(autoreverses: true), value: pulse)
                }
                if filling && !model.isSettling {
                    HStack(spacing: 6) {
                        Text("正在填写 ·")
                        Text(model.currentPlatform?.title ?? "所选渠道")
                            .id(model.currentPlatform)
                            .transition(reduceMotion ? .identity : .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                    }.frame(height: 20).clipped()
                } else {
                    Text(title).frame(height: 20)
                }
            }.font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12).frame(height: 28)
                .foregroundStyle(.white).background(Color(hex: 0x242428), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(RoundedRectangle(cornerRadius: 6))
        }.buttonStyle(.plain).disabled(filling || model.isHandingOff || model.isSettling)
            .animation(reduceMotion ? nil : .timingCurve(0.2, 0.7, 0.3, 1, duration: 0.42), value: model.currentPlatform)
            .accessibilityLabel(title)
    }
    private func act() {
        if model.overallPhase == .needLogin { controller.resumeWaitingLogins(); return }
        guard model.overallPhase == .pending else { controller.openTaskDestination(); return }
        if model.isDraftEmpty && model.selectedPlatforms != [.wechatMoments] { controller.openSelectedChannelEntries(); return }
        guard controller.canDispatch else { model.notice = "请填写正文并至少选择一个渠道；标题和图片可不填"; return }
        controller.dispatch()
    }
}

struct DispatchStatus: View {
    let model: DispatchModel
    private var message: String {
        switch model.overallPhase {
        case .pending:
            return ""
        case .preparing:
            let index = model.currentPlatform.flatMap { model.taskPlatforms.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            return "正在填写 \(index)/\(model.taskPlatforms.count) 个渠道，可以先忙别的，完成后我会提醒你"
        case .needLogin:
            let ready = model.taskPlatforms.filter { model.platformPhase[$0] == .awaitingConfirm }.count
            return "\(ready) 个已填好 · \(model.waitingLoginPlatforms.count) 个待登录"
        case .awaitingConfirm:
            if model.taskPlatforms == [.wechatMoments] { return "请在微信朋友圈手动发布" }
            return "\(model.taskPlatforms.count) 个渠道已准备好，请确认后手工发布。"
        default:
            let attention = model.attentionPlatforms
            let readyCount = model.taskPlatforms.count - attention.count
            if model.overallPhase == .cancelled { return "已停止填写，内容已保留，请检查页面。" }
            guard !attention.isEmpty else { return "填写已结束，请检查页面。" }
            if readyCount == 0 { return "\(attention.count) 个渠道需处理" }
            return "\(readyCount) 个已填好 · \(attention.map(\.title).joined(separator: "、"))需处理"
        }
    }
    var body: some View {
        Text(message).font(InkStyle.font(11)).foregroundStyle(InkStyle.muted)
            .multilineTextAlignment(.center).lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct NoticeOverlay: ViewModifier {
    @Bindable var model: DispatchModel
    func body(content: Content) -> some View {
        content.overlay {
            if let notice = model.notice {
                Text(notice).font(InkStyle.font(12)).lineSpacing(5).multilineTextAlignment(.center)
                    .padding(.horizontal, 18).padding(.vertical, 13).foregroundStyle(InkStyle.paper)
                    .background(InkStyle.ink.opacity(0.93), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.07)))
                    .shadow(color: InkStyle.ink.opacity(0.13), radius: 12, y: 6).padding(20).allowsHitTesting(false)
                    .accessibilityAddTraits(.updatesFrequently)
                    .task(id: notice) {
                        do { try await Task.sleep(for: .seconds(2.4)) } catch { return }
                        if model.notice == notice { model.notice = nil }
                    }
            }
        }
    }
}
