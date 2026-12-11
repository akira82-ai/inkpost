import Testing
@testable import PublishKit

@MainActor
struct ProofreadingControllerTests {
    @Test func resolvesOnlyTheRequestedOccurrenceAndSkipsOverlaps() throws {
        let draft = ProofreadingController.Draft(title: "检查", body: "😀以为引，以为引。")
        let response = """
        [
          {"field":"body","original":"以为引","replacement":"因为","occurrence":2,"reason":"说明原因"},
          {"field":"body","original":"以为引","replacement":"因为","occurrence":2,"reason":"重复建议"},
          {"field":"title","original":"不存在","replacement":"新词","occurrence":1,"reason":"无匹配"}
        ]
        """
        let suggestions = try ProofreadingController.resolve(response, in: draft)
        #expect(suggestions.count == 1)
        #expect(suggestions.first?.range.location == "😀以为引，".utf16.count)
        #expect(suggestions.first?.replacement == "因为")
        #expect(try ProofreadingController.resolve("[]", in: draft).isEmpty)
    }
}
