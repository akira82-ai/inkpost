import AppKit

/// Own the marked clipboard write; the operation must focus and send Meta+V only.
@MainActor
public enum ClipboardPasteService {
    static func copyTextForHandoff(_ text: String) throws {
        try Task.checkCancellation()
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        guard clipboard.setString(text, forType: .string) else {
            throw ChannelFailure(code: .executionFailed, stage: .fillingContent,
                detail: "未能复制朋友圈正文到剪贴板", recovery: .retryAllowed)
        }
    }

    public static func withTextPaste<T>(_ text: String, _ operation: () async throws -> T) async throws -> T {
        try await withTextPaste(text, clipboard: .general, operation)
    }

    static func withTextPaste<T>(_ text: String, clipboard: NSPasteboard,
                                _ operation: () async throws -> T) async throws -> T {
        let lease = try ImageClipboardSession.acquire(clipboard: clipboard)
        defer { lease.restore() }
        try lease.writeText(text)
        return try await operation()
    }
}
