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
}
