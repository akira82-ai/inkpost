import Foundation
import Testing
@testable import PublishKit

struct MomentsImageExportTests {
    @Test func replacesBatchAndRemovesSurplusWithoutTouchingOtherFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source.png")
        let unrelated = root.appendingPathComponent("待发朋友圈-7.png")
        try Data([0]).write(to: unrelated)
        try Data([1]).write(to: source)
        let exporter = try MomentsImageExport(directory: root)
        try exporter.replace(with: Array(repeating: source, count: 6)) {}
        try Data([2]).write(to: source)
        try exporter.replace(with: [source, source]) {}
        for url in exporter.imageURLs(count: 2) { #expect(try Data(contentsOf: url) == Data([2])) }
        for url in exporter.imageURLs(count: 6).dropFirst(2) {
            #expect(!FileManager.default.fileExists(atPath: url.path))
        }

        #expect(throws: CocoaError.self) {
            try exporter.replace(with: [source]) { throw CocoaError(.fileWriteUnknown) }
        }
        for url in exporter.imageURLs(count: 2) { #expect(try Data(contentsOf: url) == Data([2])) }
        try exporter.replace(with: []) {}
        for url in exporter.imageURLs(count: 2) { #expect(!FileManager.default.fileExists(atPath: url.path)) }
        #expect(try Data(contentsOf: unrelated) == Data([0]))
    }
}
