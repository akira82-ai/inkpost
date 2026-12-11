import Foundation
import Testing
@testable import PublishKit

struct WritingLearningTests {
    @MainActor @Test func requiresThreeDistinctDraftsAndKeepsWithdrawalAcrossReload() {
        let suite = "WritingLearningTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let learning = WritingLearning(defaults: defaults)
        let first = UUID()
        for _ in 0..<4 { learning.record(id: first, signals: [.authorJudgment]) }
        learning.record(id: UUID(), signals: [.authorJudgment])
        #expect(learning.preferences.isEmpty)
        learning.record(id: UUID(), signals: [.authorJudgment])
        #expect(learning.promptPreferences == [.authorJudgment])
        learning.setEnabled(false)
        #expect(learning.promptPreferences.isEmpty)
        learning.remove(.authorJudgment)
        let restored = WritingLearning(defaults: defaults)
        restored.setEnabled(true)
        restored.record(id: UUID(), signals: [.authorJudgment])
        #expect(restored.promptPreferences.isEmpty)
    }
}
