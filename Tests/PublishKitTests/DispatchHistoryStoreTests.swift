import Foundation
import Testing
@testable import PublishKit

@MainActor
struct DispatchHistoryStoreTests {
    @Test func reopensHistoryAndPagesWithoutOverlapping() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("History.sqlite")
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let end = start.addingTimeInterval(100)
        let body = "正文 😃\n\n保留段落与 #话题"
        do {
            let store = try DispatchHistoryStore(url: url)
            for second in 0...100 {
                try store.save(.init(id: UUID(), startedAt: start.addingTimeInterval(Double(second)),
                                     body: body, channels: [.zhihu, .x]))
            }
        }
        let reopened = try DispatchHistoryStore(url: url)
        let first = try reopened.entries(from: start, to: end, offset: 0, limit: 50)
        let second = try reopened.entries(from: start, to: end, offset: 50, limit: 50)
        #expect(try reopened.count(from: start, to: end) == 100)
        #expect(first.count == 50)
        #expect(second.count == 50)
        #expect(Set((first + second).map(\.id)).count == 100)
        #expect(first.first?.startedAt == end.addingTimeInterval(-1))
        #expect(second.last?.startedAt == start)
        #expect(first.first?.body == body)
        #expect(first.first?.channels == [.zhihu, .x])
    }
}
