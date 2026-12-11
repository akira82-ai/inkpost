import Foundation
import Observation

@MainActor @Observable public final class WritingController {
    public enum Step { case directions, materials, expanded, polished }
    public private(set) var step: Step = .directions
    public private(set) var busy = false
    public private(set) var error: String?
    public private(set) var target = ""
    public private(set) var whole = true
    public var directions = ""
    public var expanded = ""
    public var polished = ""
    public var reviewing: Bool { step == .expanded || step == .polished }
    public var review: WritingReview { WritingReview(original: target, proposed: step == .polished ? polished : expanded) }
    private var restoredExpansion = Set<Int>()
    private var restoredPolish = Set<Int>()
    public var restored: Set<Int> { step == .polished ? restoredPolish : restoredExpansion }
    public var reviewedText: String { review.text(restoring: restored) }
    public var contextBefore: String { selection.map { String(original[..<$0.lowerBound]) } ?? "" }
    public var contextAfter: String { selection.map { String(original[$0.upperBound...]) } ?? "" }

    public func restore(_ id: Int, enabled: Bool) {
        if step == .polished {
            if enabled { restoredPolish.insert(id) } else { restoredPolish.remove(id) }
        } else {
            if enabled { restoredExpansion.insert(id) } else { restoredExpansion.remove(id) }
        }
    }

    public func editReview(_ text: String) {
        if step == .polished { polished = text; restoredPolish = [] }
        else { expanded = text; restoredExpansion = [] }
    }

    public func evidence(for part: WritingReview.Part) -> [Source] {
        sources.filter { selected.contains($0.id) && part.after.contains($0.id.absoluteString) }
    }

    public var selected = Set<URL>()
    var hits: [WritingService.Hit] = []
    public var sources: [Source] {
        hits.map { Source(id: $0.id, title: $0.title, excerpt: String($0.excerpt.prefix(500)), read: $0.original != nil) }
    }
    public struct Source: Identifiable {
        public let id: URL
        public let title: String
        public let excerpt: String
        public let read: Bool
    }
    private var original = ""
    private var selection: Range<String.Index>?
    private var service: WritingService?
    private var task: Task<Void, Never>?
    public private(set) var lastAdoptionWasWhole = false
    private var undoPair: (before: String, after: String)?

    private let loadService: () throws -> WritingService?

    public convenience init() {
        self.init(loadService: { WritingService(configuration: AISettings().load(), key: try AISettings.readKey()) })
    }

    init(loadService: @escaping () throws -> WritingService?) { self.loadService = loadService }

    public func start(body: String, range: NSRange) {
        cancel()
        step = .directions
        restoredExpansion = []; restoredPolish = []
        directions = ""; hits = []; selected = []; expanded = ""; polished = ""; target = ""
        original = body
        selection = range.length > 0 ? Range(range, in: body) : nil
        if range.length > 0 && selection == nil { error = "选区已变化，请重新选择。"; return }
        whole = selection.map { $0 == body.startIndex..<body.endIndex } ?? true
        target = selection.map { String(body[$0]) } ?? body
        do { service = try loadService() }
        catch { self.error = error.localizedDescription; return }
        run { service in
            let result = try await service.generate("directions", input: self.input())
            try Task.checkCancellation()
            self.directions = result
        }
    }

    public func search() {
        guard let service else { return }
        guard (try? service.configuration.baseURL().host) == "api.deepseek.com" else {
            error = "联网检索需要在 AI 辅助设置中配置 DeepSeek 官方接口。"; return
        }
        let queries = directions.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard (1...3).contains(queries.count) else { error = "请输入 1～3 条检索方向，每行一条。"; return }
        run { service in
            let hits = try await service.search(queries)
            try Task.checkCancellation()
            self.hits = hits; self.selected = []; self.step = .materials
            if hits.isEmpty { self.error = "没有找到材料，可以返回修改检索方向。" }
        }
    }

    public func read(_ url: URL) {
        run { service in
            let text = try await service.fetch(url)
            try Task.checkCancellation()
            if let index = self.hits.firstIndex(where: { $0.id == url }) { self.hits[index].original = text }
        }
    }

    public func expand() {
        guard !selected.isEmpty else { return }
        let materials = hits.filter { selected.contains($0.id) }.map {
            "\($0.title)\n\($0.url.absoluteString)\n\($0.original == nil ? "搜索摘要（未读取原文，不可直接引用）" : "已获取原文节选")\n\($0.excerpt)"
        }.joined(separator: "\n\n")
        let input = input().merging(["用户选定的材料": materials]) { _, new in new }
        let preferences = WritingLearning.shared.promptPreferences.map(\.instruction)
        run { service in
            let text = try await service.generate("expand", input: input, preferences: preferences)
            try Task.checkCancellation()
            self.expanded = text; self.step = .expanded
        }
    }

    public func polish() {
        let input = input().merging(["当前扩写稿": reviewedText]) { _, new in new }
        let preferences = WritingLearning.shared.promptPreferences.map(\.instruction)
        run { service in
            let text = try await service.generate("polish", input: input, preferences: preferences)
            try Task.checkCancellation()
            self.polished = text; self.restoredPolish = []; self.step = .polished
        }
    }

    public func back() {
        guard !busy else { return }
        error = nil
        if step == .materials { step = .directions }
        if step == .polished { step = .expanded }
    }

    public func adopt(into body: String) -> String? {
        guard body.utf8.elementsEqual(original.utf8) else { error = "原稿已变化，请重新发起。"; return nil }
        let text = reviewedText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let result = selection.map { original.replacingCharacters(in: $0, with: text) } ?? text
        undoPair = (before: body, after: result)
        lastAdoptionWasWhole = whole
        return result
    }

    public func canUndo(_ body: String) -> Bool { undoPair.map { $0.after.utf8.elementsEqual(body.utf8) } ?? false }
    public func undo(_ body: String) -> String? {
        guard canUndo(body) else { return nil }
        defer { undoPair = nil }
        return undoPair?.before
    }

    public func cancel() { task?.cancel(); task = nil; busy = false; error = nil; service = nil }

    private func input() -> [String: String] {
        ["目标文字": target, "全文上下文": original, "处理范围": whole ? "整篇" : "选区"]
    }

    private func run(_ action: @escaping (WritingService) async throws -> Void) {
        guard !busy, let service else { return }
        busy = true; error = nil
        task = Task {
            do { try await action(service) }
            catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            if !Task.isCancelled { self.busy = false; self.task = nil }
        }
    }
}
