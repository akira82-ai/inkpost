import SwiftUI
import AppKit
import PublishKit

enum ComposerStyle {
    static let title = "InkPost 墨驿"
    static let width: CGFloat = 465
    static let line = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.28, green: 0.29, blue: 0.33, alpha: 1)
            : NSColor(srgbRed: 219/255, green: 221/255, blue: 228/255, alpha: 1)
    })
    static let field = Color(nsColor: .textBackgroundColor)
    static let shell = Color(nsColor: .windowBackgroundColor)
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
            let updateLabel = updates.flatMap { updateReminderTitle($0.state) }
            if model.overallPhase != .pending || updateLabel != nil {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    if model.overallPhase != .pending {
                        DispatchStatus(model: model)
                    }
                    if let updates, let updateLabel {
                        Button(updateLabel, action: updates.show)
                            .font(.system(size: 10))
                            .help("查看墨驿软件更新")
                    }
                }.padding(.horizontal, 13).padding(.vertical, 9)
            }
            VStack(spacing: 0) {
                ChannelGrid(model: model, controller: controller, picking: $pickingChannels)
                ComposerLine()
                ComposerFields(model: model, bodyFocusRequest: presentation.bodyFocusRequest,
                               onImages: controller.pasteImage, onFiles: controller.addAssets, controller: controller,
                               mainWindow: mainWindow)
                if let message = model.platformMessages[.wechatMoments] {
                    HStack(spacing: 6) {
                        Text(message).fixedSize(horizontal: false, vertical: true)
                        if !controller.revealMomentsImages().isEmpty {
                            Button("查看图片") {
                                NSWorkspace.shared.activateFileViewerSelecting(controller.revealMomentsImages())
                            }
                        }
                    }.font(.system(size: 11)).padding(8)
                }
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
        .overlayPreferenceValue(ChannelPickerAnchor.self) { anchor in
            if pickingChannels, let anchor {
                GeometryReader { geometry in
                    let bounds = geometry[anchor]
                    ZStack(alignment: .topLeading) {
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture { pickingChannels = false }
                            .onContinuousHover { phase in
                                if case .active = phase { NSCursor.arrow.set() }
                            }
                            .accessibilityHidden(true)
                        channelPicker
                            .offset(x: bounds.maxX - 210, y: bounds.maxY + 5)
                    }
                }
            }
        }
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
                ChannelPickerRow(name: channel.displayName, checked: channel.isSelected(in: model)) {
                    if let platform = channel.platform { controller.select(platform) }
                }
                .focused($focusedChannel, equals: channel.id)
            }
        }
        .padding(5).frame(width: 210)
        .background(ComposerStyle.field, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ComposerStyle.line).allowsHitTesting(false))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 8)
        .onContinuousHover { phase in
            if case .active(let point) = phase {
                let insideRow = point.x >= 5 && point.x < 205
                    && point.y >= 5 && point.y < CGFloat(channels.count) * 30 + 5
                (insideRow ? NSCursor.pointingHand : NSCursor.arrow).set()
            }
        }
        .onAppear { focusedChannel = channels.first?.id }
        .onExitCommand { pickingChannels = false }
    }

}


private struct ChannelPickerRow: View {
    let name: String
    let checked: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 14))
                    .foregroundStyle(checked ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
                Text(name).font(.system(size: 12))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .frame(height: 30)
            .background(hovering ? Color(nsColor: NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                    ? .selectedContentBackgroundColor.withAlphaComponent(0.25)
                    : NSColor(srgbRed: 234/255, green: 242/255, blue: 1, alpha: 1)
            }) : .clear, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(name)
        .accessibilityAddTraits(checked ? .isSelected : [])
        .accessibilityValue(checked ? "已选" : "未选")
    }
}
