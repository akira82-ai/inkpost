import Testing
@testable import PublishKit

struct LayoutServiceTests {
    @Test func acceptsWholeSentenceReorderingButRejectsEditingOrDroppingSentences() throws {
        let original = "先查日志。发现入口未加载。连续五次发送成功。"
        let response = #""连续五次发送成功。\n\n先查日志。发现入口未加载。""#
        #expect(try LayoutService.validatedBody(from: response, original: original)
                == "连续五次发送成功。\n\n先查日志。发现入口未加载。")
        for invalid in [#""连续五次发送成功。先查日志。""#, #""连续五次发送成功。先查日志。先查日志。""#,
                        #""连续六次发送成功。先查日志。发现入口未加载。""#] {
            #expect(throws: LayoutService.ResponseError.self) {
                try LayoutService.validatedBody(from: invalid, original: original)
            }
        }
    }

    @Test func regroupsExistingParagraphsWithoutJoiningWords() throws {
        let original = "先说做法。\n\n再说明理由。\n接着说其他产品。"
        let result = try LayoutService.validatedBody(
            from: #""先说做法。再说明理由。\n\n接着说其他产品。""#, original: original)
        #expect(result == "先说做法。再说明理由。\n\n接着说其他产品。")
        #expect(try LayoutService.validatedBody(from: #""Codex CLI""#, original: "Codex\nCLI") == "Codex CLI")
        #expect(throws: LayoutService.ResponseError.self) {
            try LayoutService.validatedBody(from: #""CodexCLI""#, original: "Codex\nCLI")
        }
    }

    @Test func repairsLiteralParagraphMarkersInProse() throws {
        let original = #"工具够用就是好产品。 \n\nhy3 再拉跨，日常也够用。\n\n另外，正文继续。"#
        let normalized = LayoutService.normalizeParagraphEscapes(original)
        let result = try LayoutService.validatedBody(
            from: #""工具够用就是好产品。\n\nhy3 再拉跨，日常也够用。\n\n另外，正文继续。""#,
            original: normalized)
        #expect(result == "工具够用就是好产品。\n\nhy3 再拉跨，日常也够用。\n\n另外，正文继续。")
    }

    @Test func repairsDoubleEscapedModelParagraphs() throws {
        let result = try LayoutService.validatedBody(from: #""背景。 \\n\\n结果。""#, original: "背景。结果。")
        #expect(result == "背景。\n\n结果。")
    }

    @Test func leavesEscapesInCodeAndURLsAlone() {
        for original in [#"代码：`print("。\n\n")`"#, #"链接：https://example.com/a.\n\nb"#] {
            #expect(LayoutService.normalizeParagraphEscapes(original) == original)
        }
    }

    @Test func decodesRealLineBreaksAndPreservesText() throws {
        let result = try LayoutService.validatedBody(
            from: #""背景。\n\n做法。\n结果。""#, original: "背景。做法。 结果。")
        #expect(result == "背景。\n\n做法。\n结果。")
    }

    @Test func rejectsChangedTextAndBrokenTokens() {
        for (response, original) in [
            (#""结果。""#, "背景。"),
            (#""地址：https://example.\ncom""#, "地址：https://example.com"),
            (##""#标签\n名称""##, "#标签名称")
        ] {
            #expect(throws: LayoutService.ResponseError.self) { try LayoutService.validatedBody(from: response, original: original) }
        }
    }

    @Test func keepsCodeWhitespace() throws {
        let original = "命令：\n\n```sh\n  cp a b\n```"
        let result = try LayoutService.validatedBody(from: #""命令：\n\n```sh\ncp a b\n```""#, original: original)
        #expect(result == original)
    }
}
