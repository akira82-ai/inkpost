import AppKit
import OSLog

enum WorkspaceNavigationError: LocalizedError {
    case automationDenied
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .automationDenied:
            return "请在系统设置 → 隐私与安全性 → 自动化中，允许墨驿读取 ego lite 当前窗口，然后重试。"
        case .failed(let detail): return detail
        }
    }
}

/// Native application activation is independent of browser task/Space ownership.
enum EgoWorkspaceNavigator {
    @MainActor static func activate() async throws {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: "com.citrolabs.ego.lite") else {
            throw WorkspaceNavigationError.failed("未找到 ego lite 应用")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.addsToRecentItems = false
        let app = try await workspace.openApplication(at: url, configuration: configuration)
        // LaunchServices completion acknowledges the open request, not completed activation.
        let logger = Logger(subsystem: "com.publishflow.app", category: "ego-navigation")
        logger.notice("Activation requested, targetPID=\(app.processIdentifier)")
        do {
            try await waitForActivation {
                guard !app.isTerminated else {
                    throw WorkspaceNavigationError.failed("ego 已退出，内容已保留")
                }
                return app.isActive && workspace.frontmostApplication?.processIdentifier == app.processIdentifier
            }
            logger.notice("Activation confirmed, targetPID=\(app.processIdentifier)")
        } catch {
            logger.error("Activation failed, targetPID=\(app.processIdentifier), frontPID=\(workspace.frontmostApplication?.processIdentifier ?? -1): \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Observe one activation request; never repeatedly steal focus or report unconfirmed success.
    @MainActor static func waitForActivation(
        attempts: Int = 40,
        isActive: () throws -> Bool,
        pause: () async throws -> Void = { try await Task.sleep(for: .milliseconds(50)) }
    ) async throws {
        for observation in 0..<attempts {
            try Task.checkCancellation()
            if try isActive() { return }
            if observation + 1 < attempts { try await pause() }
        }
        throw WorkspaceNavigationError.failed("ego 未成为前台应用，内容已保留")
    }

    /// Observe without activating ego or changing its selected Space/tab.
    @MainActor static func currentWindow() async throws -> (id: Int, title: String) {
        let source = """
        with timeout of 10 seconds
            tell application id "com.citrolabs.ego.lite"
                return {id of front window, title of active tab of front window}
            end tell
        end timeout
        """
        guard let script = NSAppleScript(source: source) else {
            throw WorkspaceNavigationError.failed("无法读取 ego 当前窗口")
        }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            if (error[NSAppleScript.errorNumber] as? Int) == -1743 {
                throw WorkspaceNavigationError.automationDenied
            }
            throw WorkspaceNavigationError.failed("无法读取 ego 当前窗口：\(error)")
        }
        guard let idText = result.atIndex(1)?.stringValue, let id = Int(idText), id > 0,
              let title = result.atIndex(2)?.stringValue else {
            throw WorkspaceNavigationError.failed("请先在 ego 中打开要使用的空间")
        }
        return (id, title)
    }

    static func openChannelEntriesScript(
        windowID: Int, title: String, entries: [[String: String]]
    ) throws -> String {
        let encoded = String(decoding: try JSONSerialization.data(withJSONObject: entries), as: UTF8.self)
        return try currentSpaceScript(windowID: windowID, title: title, operation: """
        const opened = [];
        const pages = await Promise.all(\(encoded).map(async entry => {
            try { return {entry, page: await task.newPage()}; }
            catch { return {entry, page: null}; }
        }));
        const ready = await Promise.all(pages.map(async ({entry, page}) => {
            if (!page) return null;
            try {
                await page.goto(entry.url, {waitUntil:"commit", timeout:15000});
                return {entry, page};
            } catch { return null; }
        }));
        for (const item of ready) {
            if (item) opened.push(item.entry.id);
        }
        const first = ready.find(Boolean);
        if (first) await first.page.cdp("Page.bringToFront");
        output = {ok:true, opened};
        """, releaseAfterOperation: true)
    }

    /// Titles only narrow candidates; an exact native/CDP window-ID match authorizes writes.
    static func claimCurrentSpaceScript(windowID: Int, title: String) throws -> String {
        try currentSpaceScript(windowID: windowID, title: title,
                               operation: "output = {ok:true, spaceID:task.spaceId};")
    }

    private static func currentSpaceScript(
        windowID: Int, title: String, operation: String, releaseAfterOperation: Bool = false
    ) throws -> String {
        guard windowID > 0, windowID <= Int(Int32.max) else {
            throw WorkspaceNavigationError.failed("无效的 ego 窗口标识")
        }
        let encoded = String(data: try JSONSerialization.data(withJSONObject: [title]), encoding: .utf8)!
        return """
        const spaces = await listTaskSpaces();
        const candidates = spaces.length === 1 ? spaces : spaces.filter(space => space.recentTabTitles?.includes(\(encoded)[0]));
        if (candidates.length !== 1) throw new Error("无法唯一确认 ego 当前空间，请在 ego 中选中一个页面后重试");
        const info = candidates[0];
        if (info.ownership !== "user" && info.taskId) throw new Error("ego 当前空间仍有任务，请先结束该任务后重试");
        const task = await (info.ownership === "user" ? claimTaskSpace : takeOverTaskSpace)(info.id);
        let confirmed = false;
        let output;
        try {
            const active = (await task.tabs()).find(tab => tab.active);
            if (!active) throw new Error("ego 当前空间没有活动页面");
            const {windowId} = await task.cdp("Browser.getWindowForTarget", {targetId:active.targetId});
            if (windowId !== \(windowID)) throw new Error("ego 当前空间已变化，请重新开始");
            confirmed = true;
            \(operation)
        } finally {
            if (!confirmed || \(releaseAfterOperation)) await task.finish({keep:"all"});
        }
        cliLog(JSON.stringify(output));
        """
    }
}
