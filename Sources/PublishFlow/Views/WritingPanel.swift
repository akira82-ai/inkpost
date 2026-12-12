import PublishKit
import SwiftUI

struct WritingPanel: View {
    @Bindable var writing: WritingController
    let contentHeight: CGFloat
    let adopt: () -> Void
    let cancel: () -> Void
    @State private var inspectedURL: URL?
    @State private var pendingReplacement: WritingController.Operation?

    private var stepTitle: String {
        switch writing.step {
        case .directions: "检索方向"
        case .materials: "选择材料"
        case .expanded: "扩写稿"
        case .polished: "润色稿"
        }
    }

    private var retryOperation: WritingController.Operation {
        if let failed = writing.failedOperation { return failed }
        switch writing.step {
        case .directions: return .directions
        case .materials: return .search
        case .expanded: return .expand
        case .polished: return .polish
        }
    }

    private var inspected: WritingController.Source? {
        writing.sources.first { $0.id == inspectedURL } ?? writing.sources.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(stepTitle).font(.headline)
                Spacer()
                if writing.busy {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                    Text(writing.operation?.progress ?? "处理中…").font(.caption)
                }
                Text(writing.whole ? "整篇正文" : "选区").foregroundStyle(.secondary)
            }
            Group {
                switch writing.step {
                case .directions: directions
                case .materials: materials.frame(maxHeight: .infinity, alignment: .top)
                case .expanded, .polished: WritingInlineReview(writing: writing)
                }
            }.frame(height: contentHeight).disabled(writing.busy)
            if let error = writing.error { Text(error).font(.caption).foregroundStyle(.secondary) }
            if writing.budget <= 0 {
                Text("选区外正文已用完 1000 字额度，请缩短正文或改用全文扩写。").font(.caption)
            }
            Divider()
            HStack {
                Button("取消", action: cancel)
                    .buttonStyle(.borderless).keyboardShortcut(.cancelAction)
                Spacer()
                if let operation = pendingReplacement {
                    Text("替换手改试稿？").font(.caption)
                    Button("保留") { pendingReplacement = nil }.buttonStyle(.borderless)
                    Button("确认") { pendingReplacement = nil; writing.retry(operation) }
                        .buttonStyle(.borderedProminent)
                } else if !writing.busy {
                    if writing.step != .directions {
                        Button("返回", action: writing.back).buttonStyle(.borderless)
                    }
                    Button("重试") { request(retryOperation) }
                        .buttonStyle(.borderless)
                        .disabled(writing.target.isEmpty || (retryOperation == .search && writing.queries.isEmpty))
                    actions
                }
            }
        }.padding(12)
    }

    private func request(_ operation: WritingController.Operation) {
        if writing.wouldReplaceEdits(operation) { pendingReplacement = operation }
        else { writing.retry(operation) }
    }

    private var directions: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(writing.directions.indices, id: \.self) { index in
                    HStack(spacing: 8) {
                        Toggle("搜索方向 \(index + 1)", isOn: Binding(
                            get: { writing.enabledDirections.contains(index) },
                            set: {
                                if $0 { writing.enabledDirections.insert(index) }
                                else { writing.enabledDirections.remove(index) }
                            }
                        )).toggleStyle(.checkbox).labelsHidden()
                        TextField("检索方向 \(index + 1)", text: Binding(
                            get: { writing.directions[index] },
                            set: { writing.editDirection(index, text: $0) }
                        )).textFieldStyle(.roundedBorder)
                    }
                }
            }
        }
    }

    private var materials: some View {
        VStack(alignment: .leading, spacing: 6) {
            if writing.sources.isEmpty {
                Text("没有找到合适的材料").foregroundStyle(.secondary)
            } else {
                materialList
            }
            if let source = inspected {
                materialPreview(source)
            }
        }
    }

    private let materialRowHeight: CGFloat = 34
    private let materialRowSpacing: CGFloat = 2

    private var materialList: some View {
        let rows = min(3, writing.sources.count)
        let idealHeight = CGFloat(rows) * materialRowHeight + CGFloat(max(0, rows - 1)) * materialRowSpacing
        return ScrollView {
            VStack(spacing: materialRowSpacing) {
                ForEach(writing.sources) { source in
                    HStack(spacing: 9) {
                        Toggle(isOn: Binding(
                            get: { writing.selected.contains(source.id) },
                            set: {
                                if $0 { writing.selected.insert(source.id) }
                                else { writing.selected.remove(source.id) }
                            }
                        )) { Text("采用材料：\(source.title)") }
                            .toggleStyle(.checkbox).labelsHidden()
                            .accessibilityLabel("采用材料：\(source.title)")
                        Button { inspectedURL = source.id } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(source.title).lineLimit(1)
                                Text(source.id.host ?? source.title).font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityAddTraits(inspected?.id == source.id ? .isSelected : [])
                    }.padding(.horizontal, 8).frame(height: materialRowHeight)
                        .background(inspected?.id == source.id ? Color.accentColor.opacity(0.09) : .clear,
                                    in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }.frame(height: min(idealHeight, max(materialRowHeight, contentHeight - 80)))
    }

    private func materialPreview(_ source: WritingController.Source) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(source.read ? "已读取原文" : "搜索摘要").foregroundStyle(.secondary)
                Spacer()
                Link("打开来源", destination: source.id)
                if !source.read {
                    Button("读取原文") {
                        writing.read(source.id)
                    }.buttonStyle(.borderless)
                }
            }.font(.caption).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(source.excerpt).font(.system(size: 12)).lineSpacing(2).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(minHeight: 0, maxHeight: 92)
        }.padding(9).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder private var actions: some View {
        switch writing.step {
        case .directions:
            Button("开始搜索") { request(.search) }
                .buttonStyle(.borderedProminent).disabled(writing.queries.isEmpty)
        case .materials:
            Button(writing.selected.isEmpty ? "不使用材料，直接扩写" : "生成扩写稿") { request(.expand) }
                .buttonStyle(.borderedProminent).disabled(writing.budget <= 0)
        case .expanded, .polished:
            let label = writing.whole ? "替换全文" : "替换选区"
            if writing.step == .polished {
                Button(label, action: adopt).buttonStyle(.borderedProminent).disabled(!writing.canAdopt)
            } else {
                Button(label, action: adopt).buttonStyle(.bordered).disabled(!writing.canAdopt)
                Button("继续润色") { request(.polish) }.buttonStyle(.borderedProminent)
                    .disabled(writing.reviewedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
