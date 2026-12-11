import Foundation
import Testing
@testable import PublishKit

struct TitleServiceTests {
    @Test func acceptsJSONTitleAndEnforcesCharacterLimits() throws {
        #expect(try TitleService.title(from: #""我用AI找出PPT里两处数据缺口""#) == "我用AI找出PPT里两处数据缺口")
        #expect(try TitleService.title(from: #""""#).isEmpty)
        #expect(throws: AIError.self) {
            try TitleService.title(from: #""用AI整理周报""#, maxLength: 5)
        }
        #expect(throws: AIError.self) {
            try TitleService.title(from: "\"" + String(repeating: "字", count: 21) + "\"")
        }
    }

    @Test func rejectsMalformedAndMultilineResponses() {
        for response in ["裸标题", #""标题\n正文""#, ##""#话题""##] {
            #expect(throws: AIError.self) { try TitleService.title(from: response) }
        }
    }
}
