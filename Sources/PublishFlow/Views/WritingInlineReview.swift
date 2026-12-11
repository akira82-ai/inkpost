import PublishKit
import SwiftUI

struct WritingInlineReview: View {
    let writing: WritingController
    @State private var active: Int?
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(writing.step == .polished ? "润色稿" : "扩写稿").font(.caption.weight(.semibold))
                Spacer()
                Button(editing ? "预览改动" : "编辑试稿") {
                    active = nil
                    editing.toggle()
                }.buttonStyle(.borderless).font(.caption).disabled(writing.busy)
            }
            if editing {
                TextEditor(text: Binding(get: { writing.reviewedText }, set: writing.editReview))
                    .accessibilityLabel("编辑试稿")
                    .disabled(writing.busy)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        let parts = writing.review.parts
                        if let active, let index = parts.firstIndex(where: { $0.id == active && $0.changed }) {
                            preview(parts.prefix(through: index), before: writing.contextBefore)
                            detail(parts[index])
                            preview(parts.dropFirst(index + 1), after: writing.contextAfter)
                        } else {
                            preview(parts[...], before: writing.contextBefore, after: writing.contextAfter)
                        }
                    }
                }
            }
            if let error = writing.error { Text(error).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 5)
        .onChange(of: writing.step) { _, _ in active = nil; editing = false }
    }

    private func preview(_ parts: ArraySlice<WritingReview.Part>, before: String = "", after: String = "") -> some View {
        var text = AttributedString(before)
        for part in parts {
            let reverted = writing.restored.contains(part.id)
            if !part.changed {
                text += AttributedString(part.after)
                continue
            }
            let value = reverted ? part.before : part.after
            let other = reverted ? part.after : part.before
            let prefix = zip(value, other).prefix { String($0.0).utf8.elementsEqual(String($0.1).utf8) }.count
            let suffix = zip(value.dropFirst(prefix).reversed(), other.dropFirst(prefix).reversed())
                .prefix { String($0.0).utf8.elementsEqual(String($0.1).utf8) }.count
            let delta = value.dropFirst(prefix).dropLast(suffix)
            text += AttributedString(String(value.prefix(prefix)))
            var change = AttributedString(delta.isEmpty ? (reverted ? "恢复建议" : "查看删减") : String(delta))
            change.link = URL(string: "inkpost-review://\(part.id)")
            change.foregroundColor = reverted ? .secondary : Color(red: 0.19, green: 0.44, blue: 0.30)
            if !reverted { change.backgroundColor = Color.green.opacity(0.13) }
            text += change
            text += AttributedString(String(value.suffix(suffix)))
        }
        text += AttributedString(after)
        return Text(text).frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "inkpost-review", let id = url.host.flatMap(Int.init) else { return .discarded }
                active = active == id ? nil : id
                return .handled
            })
    }

    private func detail(_ part: WritingReview.Part) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !part.before.isEmpty { Text(part.before).foregroundStyle(.secondary) }
            ForEach(writing.evidence(for: part)) { source in
                DisclosureGroup(source.title) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(source.read ? "已读取原文" : "搜索摘要").foregroundStyle(.secondary)
                        Text(source.excerpt)
                        Link("打开来源", destination: source.id)
                    }
                }
            }
            HStack {
                Spacer()
                if writing.restored.contains(part.id) {
                    Button("恢复建议") { writing.restore(part.id, enabled: false); active = nil }
                } else {
                    Button("还原原文") { writing.restore(part.id, enabled: true); active = nil }
                    Button("保留改动") { active = nil }.buttonStyle(.borderedProminent)
                }
            }
        }
        .font(.caption)
        .padding(9)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
    }
}

struct WritingReviewActions: View {
    let writing: WritingController
    let adopt: () -> Void
    let cancel: () -> Void

    var body: some View {
        Button("取消", action: cancel).keyboardShortcut(.cancelAction)
        Spacer()
        if writing.busy {
            ProgressView().controlSize(.small).accessibilityLabel("正在润色")
        } else {
            if writing.step == .polished { Button("返回扩写稿", action: writing.back) }
            Button(writing.whole ? "替换全文" : "替换选区", action: adopt)
                .disabled(writing.reviewedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if writing.step == .expanded {
                Button("继续润色", action: writing.polish).buttonStyle(.borderedProminent)
                    .disabled(writing.reviewedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
