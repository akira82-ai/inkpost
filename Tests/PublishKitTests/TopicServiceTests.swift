import Foundation
import Testing
@testable import PublishKit

struct TopicServiceTests {
    @Test func preservesRankWhileDeduplicatingAndApplyingPlatformLimit() throws {
        let tags = try TopicService.tags(from: #"["WORKBUDDY","AI办公","AI办公","软件开发","SwiftUI"]"#,
                                        excluding: "正文\n\n＃WorkBuddy", limit: 2)
        #expect(tags == ["AI办公", "软件开发"])
    }

    @Test func rejectsMalformedResultsAndAcceptsEmptySuggestions() throws {
        for response in ["[\"#SwiftUI\"]", #"["AI 办公"]"#, #"{"topic":"SwiftUI"}"#] {
            #expect(throws: AIError.self) { try TopicService.tags(from: response, excluding: "", limit: 5) }
        }
        #expect(try TopicService.tags(from: "[]", excluding: "", limit: 5).isEmpty)
    }

    @Test func shipsPromptWithExamples() throws {
        let url = try Resources.url("topics", ext: "txt", sub: "Prompts")
        let prompt = try String(contentsOf: url, encoding: .utf8)
        #expect(prompt.contains("示例 5"))
        #expect(prompt.contains("合法的 JSON 字符串数组"))
    }
}
