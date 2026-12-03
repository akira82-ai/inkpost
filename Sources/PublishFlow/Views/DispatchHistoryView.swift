import SwiftUI
import PublishKit

struct DispatchHistoryView: View {
    let controller: DispatchController
    @State private var groups: [Group] = []
    @State private var readError: String?
    @State private var hoveredGroup: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Group: Identifiable {
        let name: String
        let start: Date
        let end: Date
        let count: Int
        var entries: [DispatchHistoryEntry] = []
        var expanded = false
        var id: String { name }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            if let error = readError ?? controller.historyError {
                Text("发布历史暂不可用").help(error).foregroundStyle(InkStyle.muted)
            } else if groups.isEmpty {
                Text("还没有发布记录").foregroundStyle(InkStyle.muted)
                    .frame(maxWidth: .infinity, minHeight: 210)
            }
            ForEach(groups) { group in
                Button {
                    guard let index = groups.firstIndex(where: { $0.id == group.id }) else { return }
                    if !groups[index].expanded && groups[index].entries.isEmpty { load(index) }
                    groups[index].expanded.toggle()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .rotationEffect(.degrees(group.expanded ? 90 : 0))
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: group.expanded)
                            .frame(width: 12)
                        Text(group.name).font(InkStyle.font(12, weight: .medium))
                        Spacer()
                        Text(group.count, format: .number).monospacedDigit()
                            .font(InkStyle.font(11)).foregroundStyle(InkStyle.muted)
                    }
                    .padding(8)
                    .background(hoveredGroup == group.id ? InkStyle.selected.opacity(0.55) : .clear,
                                in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hoveredGroup = $0 ? group.id : nil }
                .accessibilityLabel("\(group.name)，\(group.count) 条")
                .accessibilityValue(group.expanded ? "已展开" : "已收起")

                if group.expanded {
                    ForEach(group.entries, id: \.id) { HistoryRow(entry: $0) }
                    if group.entries.count < group.count {
                        Button("加载更多 · 剩余 \(group.count - group.entries.count) 条") {
                            if let index = groups.firstIndex(where: { $0.id == group.id }) { load(index) }
                        }.padding(.leading, 23)
                    }
                }
            }
        }
        .task(id: controller.historyRevision) { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func refresh() {
        guard let store = controller.historyStore else { return }
        var calendar = Calendar.autoupdatingCurrent
        calendar.firstWeekday = 2
        let now = Date()
        let today = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
              let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
              let week = calendar.dateInterval(of: .weekOfYear, for: today)?.start,
              let month = calendar.dateInterval(of: .month, for: today)?.start,
              let lastMonth = calendar.date(byAdding: .month, value: -1, to: month),
              let year = calendar.dateInterval(of: .year, for: today)?.start else { return }

        do {
            var rebuilt: [Group] = []
            var end = tomorrow
            func append(_ name: String, from start: Date) throws {
                guard start < end else { return }
                let count = try store.count(from: start, to: end)
                if count > 0 {
                    let previous = groups.first { $0.name == name && $0.start == start && $0.end == end }
                    let expanded = previous?.expanded ?? (name == "今天")
                    let limit = max(50, previous?.entries.count ?? 0)
                    let entries = expanded || previous?.entries.isEmpty == false
                        ? try store.entries(from: start, to: end, offset: 0, limit: limit) : []
                    rebuilt.append(Group(name: name, start: start, end: end, count: count, entries: entries, expanded: expanded))
                }
                end = start
            }
            for (name, start) in [("今天", today), ("昨天", yesterday), ("本周", week),
                                  ("本月", month), ("上月", lastMonth), ("本年", year)] {
                try append(name, from: start)
            }
            if let earliest = try store.earliestDate() {
                while earliest < end,
                      let previousDay = calendar.date(byAdding: .day, value: -1, to: end),
                      let start = calendar.dateInterval(of: .year, for: previousDay)?.start {
                    try append("\(calendar.component(.year, from: start))年", from: start)
                }
            }
            groups = rebuilt
            readError = nil
        } catch {
            readError = error.localizedDescription
        }
    }

    private func load(_ index: Int) {
        guard let store = controller.historyStore else { return }
        let group = groups[index]
        do {
            groups[index].entries += try store.entries(from: group.start, to: group.end,
                                                        offset: group.entries.count, limit: 50)
            readError = nil
        } catch {
            readError = error.localizedDescription
        }
    }
}

private struct HistoryRow: View {
    let entry: DispatchHistoryEntry
    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var previewHeight: CGFloat = 0

    private var previewBody: String {
        entry.body.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private var canExpand: Bool {
        previewBody != entry.body || fullHeight > previewHeight + 1
    }

    private static let timestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy 年 MM 月 dd 日 HH:mm"
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Self.timestamp.string(from: entry.startedAt)).monospacedDigit()
                Spacer()
                Text(entry.channels.map(\.title).joined(separator: "  "))
                    .multilineTextAlignment(.trailing)
            }.font(InkStyle.font(11)).foregroundStyle(InkStyle.muted)

            HStack(alignment: .top, spacing: 8) {
                Text(expanded ? entry.body : previewBody)
                    .font(InkStyle.font(12))
                    .foregroundStyle(Color(hex: 0x70766A))
                    .lineLimit(expanded ? nil : 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if canExpand { expanded.toggle() }
                    }
                    .background {
                        VStack(spacing: 0) {
                            measurement(lineLimit: nil) { fullHeight = $0 }
                            measurement(lineLimit: 2) { previewHeight = $0 }
                        }.hidden().accessibilityHidden(true)
                    }
                if canExpand {
                    Button {
                        expanded.toggle()
                    } label: {
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .frame(width: 18, height: 20).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .foregroundStyle(InkStyle.muted)
                        .accessibilityLabel(expanded ? "收起正文" : "展开正文")
                }
            }
        }
        .padding(.leading, 17)
        .padding(.vertical, 4)
        .overlay(alignment: .topLeading) {
            Circle().fill(InkStyle.muted).frame(width: 5, height: 5).offset(x: -2, y: 9)
                .accessibilityHidden(true)
        }
        .background(alignment: .leading) {
            Rectangle().fill(InkStyle.muted.opacity(0.2)).frame(width: 1)
                .padding(.vertical, -5).accessibilityHidden(true)
        }
        .padding(.leading, 13)
    }

    private func measurement(lineLimit: Int?, update: @escaping (CGFloat) -> Void) -> some View {
        Text(lineLimit == nil ? entry.body : previewBody)
            .font(InkStyle.font(12))
            .lineLimit(lineLimit)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                GeometryReader { geometry in
                    Color.clear.onChange(of: geometry.size.height, initial: true) { _, height in update(height) }
                }
            }
    }
}
