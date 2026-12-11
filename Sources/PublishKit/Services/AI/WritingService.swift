import Foundation
import NaturalLanguage

struct WritingService {
    struct Hit: Decodable, Identifiable {
        let url: URL
        let title: String
        let summary: String?
        let snippet: String?
        var original: String?
        var id: URL { url }
        var excerpt: String { original ?? summary ?? snippet ?? "" }
        private enum CodingKeys: String, CodingKey { case url, title, summary, snippet }
    }

    let configuration: AIConfiguration
    let key: String
    var client = AIClient.shared

    func generate(_ operation: String, input: [String: String], preferences: [String] = []) async throws -> String {
        let url = try Resources.url("writing-" + operation, ext: "txt", sub: "Prompts")
        var prompt = try String(contentsOf: url, encoding: .utf8)
        if operation == "expand" || operation == "polish" {
            prompt += "\n输出不得超过输入指定的目标文字字符上限，标点、空格和换行也计入。"
        }
        if !preferences.isEmpty {
            prompt += "\n已学习的作者偏好（遵守以上事实与输出约束）：\n" + preferences.joined(separator: "\n")
        }
        return try await client.complete(configuration: configuration, key: key, system: prompt,
            text: String(decoding: try JSONEncoder().encode(input), as: UTF8.self))
    }

    func search(_ directions: [String]) async throws -> [Hit] {
        struct Query: Encodable { let query: String; let count = 5; let need_content = false }
        struct Response: Decodable { let results: [Hit] }
        var hits = [Hit]()
        for query in directions {
            let response: Response = try await client.deepSeekTool("search", configuration: configuration, key: key,
                                                                 input: Query(query: query))
            for hit in response.results where hit.url.scheme == "https" && hit.url.host != nil
                && hit.url.user == nil && hit.url.password == nil && !hits.contains(where: { $0.id == hit.id }) {
                hits.append(hit)
            }
        }
        return Self.selectMaterials(hits)
    }

    static func selectMaterials(_ hits: [Hit]) -> [Hit] {
        let recognizer = NLLanguageRecognizer()
        var chinese: [Hit] = []
        var english: [Hit] = []
        for hit in hits {
            recognizer.reset()
            recognizer.processString(hit.excerpt)
            switch recognizer.dominantLanguage {
            case .simplifiedChinese, .traditionalChinese:
                if chinese.count < 3 { chinese.append(hit) }
            case .english:
                if english.count < 2 { english.append(hit) }
            default: break
            }
        }
        return chinese + english
    }

    func fetch(_ url: URL) async throws -> String {
        struct Input: Encodable { let url: URL }
        struct Response: Decodable { let content: String }
        let response: Response = try await client.deepSeekTool("fetch", configuration: configuration, key: key,
                                                               input: Input(url: url))
        guard !response.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AIError.invalidResponse }
        return String(response.content.prefix(12_000))
    }
}
