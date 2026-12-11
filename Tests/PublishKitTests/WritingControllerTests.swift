import Foundation
import Testing
@testable import PublishKit

struct WritingControllerTests {
    @MainActor @Test func replacesOnlyUTF16SelectionAndCanUndo() {
        let writing = WritingController(loadService: { nil })
        let body = "前文🙂中间后文"
        writing.start(body: body, range: (body as NSString).range(of: "🙂中间"))
        #expect(writing.target == "🙂中间")
        #expect(!writing.whole)
        writing.expanded = "新内容"
        #expect(writing.adopt(into: body + "改动") == nil)
        #expect(writing.adopt(into: body) == "前文新内容后文")
        #expect(writing.undo("前文新内容后文") == body)
    }

    @MainActor @Test func adoptionCountsWholeResultIncludingTextOutsideSelection() {
        let writing = WritingController(loadService: { nil })
        let prefix = String(repeating: "🙂", count: 998)
        let body = prefix + "旧"
        writing.start(body: body, range: NSRange(location: (prefix as NSString).length, length: 1))
        #expect(writing.budget == 2)
        writing.editReview("字")
        #expect(writing.resultLength == 999)
        writing.editReview("字 ")
        #expect(writing.adopt(into: body) == prefix + "字 ")
        writing.editReview("字 \n")
        #expect(writing.resultLength == 1001)
        #expect(writing.adopt(into: body) == nil)
        #expect(writing.reviewedText == "字 \n")
    }

    @MainActor @Test func sendsOnlyCheckedNonemptyDirectionsAndProtectsHandEdits() {
        let writing = WritingController(loadService: { nil })
        writing.start(body: "原稿", range: NSRange(location: 0, length: 0))
        writing.editDirection(0, text: " 中文 ")
        writing.editDirection(1, text: "unchecked")
        writing.editDirection(2, text: " ")
        writing.enabledDirections.remove(1)
        #expect(writing.queries == ["中文"])
        #expect(!writing.wouldReplaceEdits(.expand))
        writing.editReview("手改试稿")
        #expect(writing.wouldReplaceEdits(.expand))
        #expect(writing.wouldReplaceEdits(.search))
        #expect(!writing.wouldReplaceEdits(.polish))
    }

    @Test func materialsRespectLanguageOrderAndQuotaWithoutCrossFilling() {
        let chinese = "这是一份有关城市交通的研究，调查了居民使用公共交通工具的习惯和原因。"
        let english = "The research examines how city residents use public transportation in daily life."
        func hit(_ id: String, _ excerpt: String) -> WritingService.Hit {
            .init(url: URL(string: "https://example.com/" + id)!, title: "title", summary: excerpt, snippet: nil)
        }
        let englishHits = (1...3).map { hit("en\($0)", english) }
        let chineseHits = (1...4).map { hit("zh\($0)", chinese) }
        #expect(WritingService.selectMaterials(englishHits + chineseHits).map(\.id)
            == (Array(chineseHits.prefix(3)) + Array(englishHits.prefix(2))).map(\.id))
        #expect(WritingService.selectMaterials(englishHits).map(\.id) == Array(englishHits.prefix(2)).map(\.id))
    }
}
