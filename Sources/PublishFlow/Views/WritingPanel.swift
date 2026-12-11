import PublishKit
import SwiftUI

struct WritingPanel: View {
    @Bindable var writing: WritingController
    @Environment(\.dismiss) private var dismiss

    private var heading: String {
        switch writing.step {
        case .directions: "检索方向"
        case .materials: "选择材料"
        case .expanded: "扩写稿"
        case .polished: "润色稿"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(heading).font(.headline)
                Spacer()
                Text(writing.whole ? "整篇正文" : "选区").foregroundStyle(.secondary)
            }
            DisclosureGroup("查看原文") {
                ScrollView { Text(writing.target).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                    .frame(maxHeight: 100)
            }
            Group {
                switch writing.step {
                case .directions:
                    TextEditor(text: $writing.directions).accessibilityLabel("检索方向")
                case .materials:
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(writing.sources) { source in
                                VStack(alignment: .leading, spacing: 5) {
                                    Toggle(source.title, isOn: Binding(
                                        get: { writing.selected.contains(source.id) },
                                        set: { if $0 { writing.selected.insert(source.id) } else { writing.selected.remove(source.id) } }
                                    ))
                                    Text(source.excerpt).font(.callout)
                                    HStack {
                                        Link(source.id.host ?? source.title, destination: source.id)
                                        Spacer()
                                        if source.read { Text("已读取原文").foregroundStyle(.secondary) }
                                        else {
                                            Text("搜索摘要").foregroundStyle(.secondary)
                                            Button("读取原文") { writing.read(source.id) }
                                        }
                                    }.font(.caption)
                                }
                                Divider()
                            }
                        }
                    }
                case .expanded: EmptyView()
                case .polished: EmptyView()
                }
            }.frame(minHeight: 220).disabled(writing.busy)
            if let error = writing.error { Text(error).foregroundStyle(.secondary) }
            HStack {
                Button("取消") { writing.cancel(); dismiss() }.keyboardShortcut(.cancelAction)
                if writing.busy { ProgressView().controlSize(.small).accessibilityLabel("处理中") }
                Spacer()
                actions.disabled(writing.busy)
            }
        }.padding(18).frame(width: 520)
    }

    @ViewBuilder private var actions: some View {
        switch writing.step {
        case .directions: Button("开始搜索", action: writing.search).buttonStyle(.borderedProminent)
        case .materials:
            Button("返回", action: writing.back)
            Button("生成扩写稿", action: writing.expand).buttonStyle(.borderedProminent)
                .disabled(writing.selected.isEmpty)
        case .expanded, .polished: EmptyView()
        }
    }
}
