import PublishKit
import SwiftUI

struct WritingPanel: View {
    @Bindable var writing: WritingController
    @Environment(\.dismiss) private var dismiss
    @State private var inspectedURL: URL?
    @State private var progress = "正在整理检索方向…"

    private var choosingMaterials: Bool { writing.step == .materials }
    private var directionRows: [String] {
        let lines = writing.directions.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        return lines + Array(repeating: "", count: max(0, 3 - lines.count))
    }
    private var inspected: WritingController.Source? {
        writing.sources.first { $0.id == inspectedURL } ?? writing.sources.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(choosingMaterials ? "选择材料" : "检索方向").font(.headline)
                Spacer()
                Text(writing.whole ? "整篇正文" : "选区").foregroundStyle(.secondary)
            }
            Divider()
            Group {
                if writing.busy {
                    VStack(spacing: 10) {
                        ProgressView().controlSize(.small).accessibilityHidden(true)
                        Text(progress).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    switch writing.step {
                    case .directions: directions
                    case .materials: materials
                    case .expanded, .polished: Color.clear
                    }
                }
            }.frame(height: 252)
            if let error = writing.error { Text(error).font(.caption).foregroundStyle(.secondary) }
            Divider()
            HStack {
                Button("取消") { writing.cancel(); dismiss() }
                    .buttonStyle(.borderless).keyboardShortcut(.cancelAction)
                Spacer()
                if !writing.busy { actions }
            }
        }.padding(18).frame(width: 520)
    }

    private var directions: some View {
        VStack(alignment: .leading, spacing: 8) {
            DisclosureGroup("查看原文") {
                ScrollView {
                    Text(writing.target).frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }.frame(maxHeight: 75)
            }.font(.callout)
            ForEach(directionRows.indices, id: \.self) { index in
                HStack(spacing: 8) {
                    Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    TextField("检索方向 \(index + 1)", text: Binding(
                        get: { directionRows[index] },
                        set: { value in
                            var rows = directionRows
                            rows[index] = value
                            writing.directions = rows.joined(separator: "\n")
                        }
                    )).textFieldStyle(.roundedBorder)
                        .accessibilityLabel("检索方向 \(index + 1)")
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var materials: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                VStack(spacing: 2) {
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
                        }.padding(.horizontal, 8).padding(.vertical, 5)
                            .background(inspected?.id == source.id ? Color.accentColor.opacity(0.09) : .clear,
                                        in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            if let source = inspected {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(source.read ? "已读取原文" : "搜索摘要").foregroundStyle(.secondary)
                        Spacer()
                        Link("打开来源", destination: source.id)
                        if !source.read {
                            Button("读取原文") {
                                progress = "正在读取原文…"
                                writing.read(source.id)
                            }.buttonStyle(.borderless)
                        }
                    }.font(.caption)
                    ScrollView {
                        Text(source.excerpt).font(.callout).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(height: 57)
                }.padding(9).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    @ViewBuilder private var actions: some View {
        switch writing.step {
        case .directions:
            Button("开始搜索") {
                inspectedURL = nil
                progress = "正在检索…"
                writing.search()
            }.buttonStyle(.borderedProminent)
                .disabled(directionRows.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        case .materials:
            Button("返回", action: writing.back).buttonStyle(.borderless)
            Button("生成扩写稿") {
                progress = "正在扩写…"
                writing.expand()
            }.buttonStyle(.borderedProminent).disabled(writing.selected.isEmpty)
        case .expanded, .polished: EmptyView()
        }
    }
}
