import Testing
@testable import PublishKit

struct WritingReviewTests {
    @Test func restoresOneChangeWithoutDiscardingOtherEdits() throws {
        let original = "开头\r\n旧句🙂\r\n中间\r\n删除我\r\n结尾\r\n"
        let proposed = "开头\r\n新句🙂\r\n中间\r\n结尾\r\n新增"
        let review = WritingReview(original: original, proposed: proposed)
        let changes = review.parts.filter(\.changed)
        let first = try #require(changes.first)
        #expect(changes.count == 3)
        #expect(review.text(restoring: []) == proposed)
        #expect(review.text(restoring: Set(changes.map(\.id))) == original)
        #expect(review.text(restoring: [first.id]) == "开头\r\n旧句🙂\r\n中间\r\n结尾\r\n新增")
    }
}
