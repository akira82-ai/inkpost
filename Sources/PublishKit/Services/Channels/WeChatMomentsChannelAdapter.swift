import AppKit
import Darwin

final class WeChatMomentsChannelAdapter: LocalHandoffChannelAdapter {
    let platform: PlatformID = .wechatMoments
    let capabilities = ChannelCapabilities(usesTitle: false, maximumImages: 6)

    @MainActor
    func handoff(request: ChannelRequest, preparedAssets: [PreparedAsset]) throws -> ChannelOutcome {
        guard preparedAssets.map(\.sourcePath) == request.assets else {
            throw ChannelFailure(code: .invalidCommand, stage: .validatingRequest,
                detail: "朋友圈图片与本次稿件不一致", recovery: .notRecoverable)
        }
        do {
            let exporter = try MomentsImageExport()
            try exporter.replace(with: preparedAssets.map { URL(fileURLWithPath: $0.pngPath) }) {
                try ClipboardPasteService.copyTextForHandoff(request.originalBody ?? request.body)
            }
            let count = preparedAssets.count
            return .readyForReview(message: count == 0 ? "朋友圈正文已复制" : "朋友圈正文已复制，\(count) 张图片已保存到「下载」")
        } catch is CancellationError {
            throw CancellationError()
        } catch let failure as ChannelFailure {
            throw failure
        } catch {
            throw ChannelFailure(code: .uploadFailed, stage: .uploadingAssets,
                detail: "朋友圈图片准备失败：\(error.localizedDescription)", recovery: .retryAllowed)
        }
    }
}

/// Only files explicitly marked by this exporter can be replaced or retired.
struct MomentsImageExport {
    private static let marker = "com.inkpost.wechat-moments-export"
    let directory: URL
    private let files = FileManager.default

    init(directory: URL? = nil) throws {
        self.directory = try directory ?? FileManager.default.url(
            for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    }

    func imageURLs(count: Int) -> [URL] {
        (0..<count).map { directory.appendingPathComponent("待发朋友圈-\($0 + 1).png") }
    }

    func replace(with sources: [URL], commit: () throws -> Void) throws {
        let targets = imageURLs(count: sources.count)
        let owned = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).filter {
            let name = $0.lastPathComponent
            guard name.hasPrefix("待发朋友圈-"), name.hasSuffix(".png"),
                  let index = Int(name.dropFirst("待发朋友圈-".count).dropLast(4)), index > 0 else { return false }
            return try isOwned($0)
        }
        let work = directory.appendingPathComponent(".inkpost-moments-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: work, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        var removeWork = true
        defer { if removeWork { try? files.removeItem(at: work) } }

        let staged = try sources.enumerated().map { index, source in
            try Task.checkCancellation()
            let file = work.appendingPathComponent("new-\(index)")
            try files.copyItem(at: source, to: file)
            var value: UInt8 = 1
            guard setxattr(file.path, Self.marker, &value, 1, 0, XATTR_NOFOLLOW) == 0 else { throw posixFailure() }
            return file
        }
        try Task.checkCancellation()

        var moved: [(original: URL, backup: URL)] = []
        var installed: [URL] = []
        do {
            for (index, original) in owned.enumerated() {
                guard try isOwned(original) else { throw CocoaError(.fileWriteFileExists) }
                let backup = work.appendingPathComponent("old-\(index)")
                try files.moveItem(at: original, to: backup)
                moved.append((original, backup))
            }
            for (file, target) in zip(staged, targets) {
                // moveItem refuses existing files, including unowned files with the same name.
                do { try files.moveItem(at: file, to: target) }
                catch let error as CocoaError where error.code == .fileWriteFileExists {
                    throw ChannelFailure(code: .uploadFailed, stage: .uploadingAssets,
                        detail: "「下载」里已有同名文件「\(target.lastPathComponent)」，请移走后重试", recovery: .retryAllowed)
                }
                installed.append(target)
            }
            try commit()
        } catch {
            var rollbackFailed = false
            for file in installed {
                do {
                    guard try isOwned(file) else { throw CocoaError(.fileWriteFileExists) }
                    try files.removeItem(at: file)
                } catch { rollbackFailed = true }
            }
            for (original, backup) in moved.reversed() {
                do { try files.moveItem(at: backup, to: original) }
                catch { rollbackFailed = true }
            }
            if rollbackFailed {
                removeWork = false
                throw ChannelFailure(code: .uploadFailed, stage: .uploadingAssets,
                    detail: "朋友圈图片未能完全恢复，备份保留在「下载」的隐藏文件夹 \(work.lastPathComponent)",
                    recovery: .inspectionRequired)
            }
            throw error
        }
    }

    private func isOwned(_ url: URL) throws -> Bool {
        let attrs = try files.attributesOfItem(atPath: url.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular else { return false }
        var value: UInt8 = 0
        let count = getxattr(url.path, Self.marker, &value, 1, 0, XATTR_NOFOLLOW)
        if count < 0, errno != ENOATTR { throw posixFailure() }
        return count == 1 && value == 1
    }

    private func posixFailure() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
}
