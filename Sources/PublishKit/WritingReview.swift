import Foundation

public struct WritingReview {
    public struct Part: Identifiable {
        public let id: Int
        public let before: String
        public let after: String
        public var changed: Bool { !before.utf8.elementsEqual(after.utf8) }
    }

    public let parts: [Part]

    public init(original: String, proposed: String) {
        func lines(_ text: String) -> [String] {
            var result: [String] = []
            var start = text.startIndex
            for index in text.indices where text[index].isNewline {
                let end = text.index(after: index)
                result.append(String(text[start..<end]))
                start = end
            }
            if start != text.endIndex { result.append(String(text[start...])) }
            return result
        }
        let old = lines(original), new = lines(proposed)
        // Bound the cost of a diff on unusually large drafts.
        guard old.count + new.count <= 1000 else {
            parts = [Part(id: 0, before: original, after: proposed)]
            return
        }
        let changes = new.difference(from: old, by: { $0.utf8.elementsEqual($1.utf8) })
        let removed = Set(changes.removals.map { change -> Int in
            if case let .remove(offset, _, _) = change { return offset }
            preconditionFailure("Expected removal")
        })
        let inserted = Set(changes.insertions.map { change -> Int in
            if case let .insert(offset, _, _) = change { return offset }
            preconditionFailure("Expected insertion")
        })
        var i = 0, j = 0
        var result: [Part] = []
        while i < old.count || j < new.count {
            var before = "", after = ""
            while removed.contains(i) { before += old[i]; i += 1 }
            while inserted.contains(j) { after += new[j]; j += 1 }
            if before.isEmpty && after.isEmpty {
                before = old[i]; after = new[j]; i += 1; j += 1
            }
            result.append(Part(id: result.count, before: before, after: after))
        }
        parts = result
    }

    public func text(restoring ids: Set<Int>) -> String {
        parts.map { ids.contains($0.id) ? $0.before : $0.after }.joined()
    }
}
