import SwiftUI
import AppKit
import PublishKit

enum ComposerStyle {
    static let width: CGFloat = 465
    static let line = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.28, green: 0.29, blue: 0.33, alpha: 1)
            : NSColor(srgbRed: 219/255, green: 221/255, blue: 228/255, alpha: 1)
    })
    static let field = Color(nsColor: .textBackgroundColor)
    static let shell = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? .windowBackgroundColor
            : NSColor(srgbRed: 239/255, green: 239/255, blue: 240/255, alpha: 1)
    })
}

struct ComposerLine: View {
    var body: some View {
        Rectangle().fill(ComposerStyle.line).frame(height: 1)
    }
}

struct ChannelTagLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (frames, size) = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? size.width, height: frames.isEmpty ? 0 : size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (frames, _) = arrange(width: bounds.width, subviews: subviews)
        for (subview, frame) in zip(subviews, frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> ([CGRect], CGSize) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var extent = CGSize.zero
        let frames = subviews.map { subview in
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += 28
            }
            let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
            extent.width = max(extent.width, frame.maxX)
            extent.height = frame.maxY
            x = frame.maxX + 4
            return frame
        }
        return (frames, extent)
    }
}

struct ChannelPickerAnchor: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

struct CompactView: View {
    @Bindable var model: DispatchModel
    let controller: DispatchController
    let presentation: TaskPresentation
    var updates: UpdateController? = nil
    @State private var mainWindow: NSWindow?
    @State private var pickingChannels = false
    @FocusState private var focusedChannel: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("发布稿件").font(.system(size: 13, weight: .semibold)).fixedSize()
                Spacer(minLength: 0)
                DispatchStatus(model: model)
                if let updates, let label = updateReminderTitle(updates.state) {
                    Button(label, action: updates.show)
                        .font(.system(size: 10))
                        .help("查看墨驿软件更新")
                }
                Button { pickingChannels = false; mainWindow?.performClose(nil) } label: {
                    Image(systemName: "xmark").font(.system(size: 10))
                        .frame(width: 24, height: 26).contentShape(Rectangle())
                }.buttonStyle(.borderless).accessibilityLabel("收起发布窗口")
            }.padding(.horizontal, 13).padding(.vertical, 9)
            VStack(spacing: 0) {
                ChannelGrid(model: model, controller: controller, picking: $pickingChannels)
                ComposerLine()
                ComposerFields(model: model, bodyFocusRequest: presentation.bodyFocusRequest,
                               onImages: controller.pasteImage, onFiles: controller.addAssets, controller: controller)
                if let message = model.navigationMessage {
                    HStack(spacing: 6) {
                        Text(message).fixedSize(horizontal: false, vertical: true)
                        if model.canIgnoreWorkspaceError && model.hasEnded {
                            Button("我已处理，忽略", action: controller.ignoreWorkspaceError)
                                .disabled(model.isHandingOff || model.isSettling)
                        }
                    }.font(.system(size: 11)).padding(8)
                }
            }.background(ComposerStyle.field)
                .clipShape(RoundedRectangle(cornerRadius: 17))
                .padding([.horizontal, .bottom], 8)
        }
        .frame(width: min(ComposerStyle.width, (mainWindow?.screen?.visibleFrame.width ?? NSScreen.main?.visibleFrame.width ?? 1440) - 24))
        .fixedSize(horizontal: false, vertical: true)
        .background(ComposerStyle.shell)
        .clipShape(RoundedRectangle(cornerRadius: 23))
        .overlay(RoundedRectangle(cornerRadius: 23).strokeBorder(ComposerStyle.line).allowsHitTesting(false))
        .overlayPreferenceValue(ChannelPickerAnchor.self) { anchor in
            if pickingChannels, let anchor {
                GeometryReader { geometry in
                    let bounds = geometry[anchor]
                    ZStack(alignment: .topLeading) {
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture { pickingChannels = false }
                            .accessibilityHidden(true)
                        channelPicker
                            .offset(x: bounds.maxX - 210, y: bounds.maxY + 5)
                    }
                }
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(WindowReader { mainWindow = $0 })
        .modifier(NoticeOverlay(model: model))
        .onChange(of: model.overallPhase) { _, phase in
            if phase == .pending { presentation.bodyFocusRequest = UUID() }
        }
        .modifier(TaskWindowPresentation(model: model, presentation: presentation, dismiss: { mainWindow?.orderOut(nil) }))
    }

    private var channelPicker: some View {
        let channels = ChannelPresentation.all.filter(\.available)
        return VStack(spacing: 0) {
            ForEach(channels) { channel in
                Toggle(channel.displayName, isOn: Binding(
                    get: { channel.isSelected(in: model) },
                    set: { checked in
                        if let platform = channel.platform, checked != channel.isSelected(in: model) {
                            controller.select(platform)
                        }
                    }
                ))
                .toggleStyle(.checkbox).font(.system(size: 12))
                .focused($focusedChannel, equals: channel.id)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 30).padding(.horizontal, 7)
            }
        }
        .padding(5).frame(width: 210)
        .background(ComposerStyle.field, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ComposerStyle.line).allowsHitTesting(false))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 8)
        .onAppear { focusedChannel = channels.first?.id }
        .onExitCommand { pickingChannels = false }
    }

}
