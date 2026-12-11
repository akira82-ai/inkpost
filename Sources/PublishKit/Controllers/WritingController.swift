import Foundation
import Observation

@MainActor @Observable public final class WritingController {
    public enum Step { case directions, materials, expanded, polished }
    public enum Operation: Equatable {
        case directions, search, read(URL), expand, polish

        public var progress: String {
            switch self {
            case .directions: "正在整理检索方向…"
            case .search: "正在检索…"
            case .read: "正在读取原文…"
            case .expand: "正在扩写…"
            case .polish: "正在润色…"
            }
        }
    }

    public private(set) var operation: Operation?
    public private(set) var failedOperation: Operation?

    public func retry(_ operation: Operation) {
        guard !busy else { return }
        switch operation {
        case .directions: generateDirections()
        case .search: search()
        case .read(let url): read(url)
        case .expand: expand()
        case .polish: polish()
        }
    }

    public private(set) var step: Step = .directions
    public private(set) var busy = false
    public private(set) var error: String?
    public private(set) var target = ""
    public private(set) var whole = true
    public private(set) var directions = Array(repeating: "", count: 3)
    public var enabledDirections: Set<Int> = [0, 1, 2]
    public func editDirection(_ index: Int, text: String) { directions[index] = text }
    public var queries: [String] {
        directions.indices.filter { enabledDirections.contains($0) }
            .map { directions[$0].trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
    public static let maximumBodyLength = 1000
    public var resultLength: Int { result(with: reviewedText).count }
    public var budget: Int { Self.maximumBodyLength - result(with: "").count }
    public var canAdopt: Bool {
        !reviewedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            resultLength <= Self.maximumBodyLength
    }
    private var editedExpansion = false
    private var editedPolish = false

    public func wouldReplaceEdits(_ operation: Operation) -> Bool {
        switch operation {
        case .directions, .search, .expand: editedExpansion || editedPolish
        case .polish: editedPolish
        case .read: false
        }
    }

    private func clearPolish() {
        polished = ""; restoredPolish = []; editedPolish = false
    }

    private func clearExpansion() {
        expanded = ""; restoredExpansion = []; editedExpansion = false
        clearPolish()
    }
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
            editedPolish = true
            if enabled { restoredPolish.insert(id) } else { restoredPolish.remove(id) }
        } else {
            editedExpansion = true
            if enabled { restoredExpansion.insert(id) } else { restoredExpansion.remove(id) }
        }
    }

    public func editReview(_ text: String) {
        if step == .polished { polished = text; restoredPolish = []; editedPolish = true }
        else { expanded = text; restoredExpansion = []; editedExpansion = true }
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
        clearExpansion()
        directions = Array(repeating: "", count: 3); enabledDirections = [0, 1, 2]
        hits = []; selected = []; target = ""
        original = body
        selection = range.length > 0 ? Range(range, in: body) : nil
        if range.length > 0 && selection == nil { error = "选区已变化，请重新选择。"; return }
        whole = selection.map { $0 == body.startIndex..<body.endIndex } ?? true
        target = selection.map { String(body[$0]) } ?? body
        generateDirections()
    }

    private func generateDirections() {
        guard !busy, !target.isEmpty else { return }
        do { service = try loadService() }
        catch { self.error = error.localizedDescription; failedOperation = .directions; return }
        guard service != nil else { error = "请先配置 AI 辅助。"; failedOperation = .directions; return }
        run(.directions) { service in
            let result = try await service.generate("directions", input: self.input())
            try Task.checkCancellation()
            let rows = Array(result.split(whereSeparator: \.isNewline).prefix(3).map(String.init))
            guard !rows.isEmpty else { throw AIError.invalidResponse }
            self.directions = rows + Array(repeating: "", count: 3 - rows.count)
            self.enabledDirections = [0, 1, 2]
            self.hits = []; self.selected = []
            self.clearExpansion()
            self.step = .directions
        }
    }

    public func search() {
        guard let service else { return }
        guard (try? service.configuration.baseURL().host) == "api.deepseek.com" else {
            error = "联网检索需要在 AI 辅助设置中配置 DeepSeek 官方接口。"; failedOperation = .search; return
        }
        let queries = queries
        guard !queries.isEmpty else { return }
        run(.search) { service in
            let hits = try await service.search(queries)
            try Task.checkCancellation()
            if hits.isEmpty && (!self.hits.isEmpty || !self.expanded.isEmpty) {
                self.error = "未找到新材料，已保留上次结果。"
                self.failedOperation = .search
                return
            }
            self.clearExpansion()
            self.hits = hits
            self.selected.formIntersection(hits.map(\.id))
            self.step = .materials
        }
    }

    public func read(_ url: URL) {
        run(.read(url)) { service in
            let text = try await service.fetch(url)
            try Task.checkCancellation()
            if let index = self.hits.firstIndex(where: { $0.id == url }) { self.hits[index].original = text }
        }
    }

    public func expand() {
        guard budget > 0 else { return }
        let materials = hits.filter { selected.contains($0.id) }.map {
            "\($0.title)\n\($0.url.absoluteString)\n\($0.original == nil ? "搜索摘要（未读取原文，不可直接引用）" : "已获取原文节选")\n\($0.excerpt)"
        }.joined(separator: "\n\n")
        let input = input().merging(["用户选定的材料": materials]) { _, new in new }
        let preferences = WritingLearning.shared.promptPreferences.map(\.instruction)
        run(.expand) { service in
            let text = try await service.generate("expand", input: input, preferences: preferences)
            try Task.checkCancellation()
            self.clearExpansion(); self.expanded = text; self.step = .expanded
        }
    }

    public func polish() {
        guard budget > 0 else { return }
        let expansion = WritingReview(original: target, proposed: expanded).text(restoring: restoredExpansion)
        let input = input().merging(["当前扩写稿": expansion]) { _, new in new }
        let preferences = WritingLearning.shared.promptPreferences.map(\.instruction)
        run(.polish) { service in
            let text = try await service.generate("polish", input: input, preferences: preferences)
            try Task.checkCancellation()
            self.clearPolish(); self.polished = text; self.step = .polished
        }
    }

    public func back() {
        guard !busy else { return }
        error = nil; failedOperation = nil
        if step == .materials { step = .directions }
        if step == .expanded { step = .materials }
        else if step == .polished { step = .expanded }
    }

    public func adopt(into body: String) -> String? {
        guard body.utf8.elementsEqual(original.utf8) else { error = "原稿已变化，请重新发起。"; return nil }
        guard canAdopt else { return nil }
        let result = result(with: reviewedText)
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

    public func cancel() { task?.cancel(); task = nil; busy = false; error = nil; operation = nil; failedOperation = nil; service = nil }

    private func result(with text: String) -> String {
        selection.map { original.replacingCharacters(in: $0, with: text) } ?? text
    }

    private func input() -> [String: String] {
        ["目标文字": target, "全文上下文": original, "处理范围": whole ? "整篇" : "选区",
         "目标文字上限（字符，含标点空格和换行）": String(max(0, budget))]
    }

    private func run(_ operation: Operation, _ action: @escaping (WritingService) async throws -> Void) {
        guard !busy, let service else { return }
        busy = true; error = nil; failedOperation = nil; self.operation = operation
        task = Task {
            do { try await action(service) }
            catch { if !Task.isCancelled { self.error = error.localizedDescription; self.failedOperation = operation } }
            if !Task.isCancelled { self.busy = false; self.operation = nil; self.task = nil }
        }
    }
}
