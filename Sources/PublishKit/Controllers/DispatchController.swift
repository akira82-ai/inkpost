import Foundation
import Observation

@MainActor
@Observable
public final class DispatchController {
    public let state: DispatchModel
    @ObservationIgnored public let historyStore: DispatchHistoryStore?
    public private(set) var historyError: String?
    public private(set) var historyRevision = 0
    @ObservationIgnored private var runningTask: Task<Void, Never>?
    @ObservationIgnored private let service: any DispatchServicing
    @ObservationIgnored private let settings: DispatchSettings
    @ObservationIgnored private let assets = AssetService()
    @ObservationIgnored private let notifier = CompletionNotifier()
    @ObservationIgnored private let onCompletion: @MainActor (DispatchCompletion) -> Void
    @ObservationIgnored private var notificationWorkspaceID: Int?
    @ObservationIgnored private var openingNotificationSpaces: Set<Int> = []
    @ObservationIgnored private var draftRequest: ChannelRequest?
    @ObservationIgnored private var writingDraftID = UUID()
    @ObservationIgnored private var writingBaseline: String?
    @ObservationIgnored private var undoWritingBaseline: String?

    public func recordWritingReplacement(_ body: String) {
        undoWritingBaseline = writingBaseline
        writingBaseline = body
    }

    public func undoWritingReplacement() {
        writingBaseline = undoWritingBaseline
        undoWritingBaseline = nil
    }

    public func clearWritingDraft() {
        writingDraftID = UUID()
        writingBaseline = nil
        undoWritingBaseline = nil
    }

    @ObservationIgnored private var attempts: [PlatformID: UUID] = [:]
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var queuedChannel: PlatformID?

    public init(service: any DispatchServicing, settings: DispatchSettings, state: DispatchModel? = nil, saveHistory: Bool = false, onCompletion: @escaping @MainActor (DispatchCompletion) -> Void = { _ in }) {
        if saveHistory {
            do { historyStore = try DispatchHistoryStore() }
            catch {
                historyStore = nil
                historyError = error.localizedDescription
            }
        } else {
            historyStore = nil
        }
        self.onCompletion = onCompletion
        self.state = state ?? DispatchModel()
        self.service = service
        self.settings = settings
        self.state.selectedPlatforms = settings.selectedPlatforms()
    }

    public var canDispatch: Bool {
        state.overallPhase == .pending && !state.isHandingOff && PlatformRules.canStart(body: state.markdown, selectedPlatforms: state.selectedPlatforms)
    }

    func log(_ line: String) {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        state.eventLog.append("[\(df.string(from: Date()))] \(line)")
        if state.eventLog.count > 300 { state.eventLog.removeFirst(state.eventLog.count - 300) }
    }

    public func addAssets(_ paths: [String]) {
        guard state.overallPhase == .pending else { return }
        var added = 0, duplicate = 0, overflow = 0
        var errors: [String] = []
        for path in paths {
            do {
                if let imported = try assets.importFile(path, existing: state.assetPaths) {
                    let preview = try assets.previewData(imported)
                    state.assetPaths.append(imported); state.assetData[imported] = preview; added += 1
                } else { duplicate += 1 }
            } catch AssetImportError.limitReached { overflow += 1 }
            catch { errors.append("\(URL(fileURLWithPath: path).lastPathComponent)：\(error.localizedDescription)") }
        }
        var messages: [String] = []
        if added > 0 { messages.append("已添加 \(added) 张图片") }
        if duplicate > 0 { messages.append(duplicate == 1 ? "该图片已经添加" : "\(duplicate) 张图片已经添加") }
        if overflow > 0 { messages.append("最多 6 张，\(overflow) 张未添加") }
        messages.append(contentsOf: errors)
        if !messages.isEmpty { state.notice = messages.joined(separator: "；") }
    }

    public func pasteImage(_ data: Data) {
        guard state.overallPhase == .pending else { return }
        do {
            if let path = try assets.importData(data, existing: state.assetPaths) { state.assetPaths.append(path); state.assetData[path] = try assets.previewData(path); state.notice = "图片已添加" }
            else { state.notice = "该图片已经添加" }
        } catch { state.notice = error.localizedDescription }
    }
    public func select(_ platform: PlatformID) {
        guard state.overallPhase == .pending else { return }
        if state.selectedPlatforms.contains(platform) { state.selectedPlatforms.removeAll { $0 == platform } }
        else { state.selectedPlatforms.append(platform) }
        settings.savePlatforms(state.selectedPlatforms)
    }
    public func removeAsset(_ path: String) {
        guard state.overallPhase == .pending else { return }
        state.assetPaths.removeAll { $0 == path }
        state.assetData[path] = nil
    }
    public func moveAsset(_ path: String, before target: String) {
        guard state.overallPhase == .pending, path != target,
              let from = state.assetPaths.firstIndex(of: path),
              let to = state.assetPaths.firstIndex(of: target) else { return }
        state.assetPaths.remove(at: from)
        // Removing an earlier source shifts the target one slot to the left.
        state.assetPaths.insert(path, at: from < to ? to - 1 : to)
    }
    /// Final actions open the task Space. Channel icons navigate without clearing the draft.
    public func openSelectedChannelEntries() {
        guard state.overallPhase == .pending, state.isDraftEmpty,
              !state.isHandingOff, !state.isSettling else { return }
        let platforms = state.selectedPlatforms.filter(\.usesBrowser)
        guard !platforms.isEmpty else {
            state.notice = state.selectedPlatforms.isEmpty ? "请先选择渠道" : "请先填写朋友圈正文"
            return
        }

        state.isHandingOff = true
        state.navigationMessage = nil
        Task {
            defer { state.isHandingOff = false }
            do {
                let failed = try await service.openChannelEntries(platforms)
                if !failed.isEmpty {
                    state.navigationMessage = "未能打开：" + failed.map(\.title).joined(separator: "、")
                }
            } catch {
                state.navigationMessage = "未能打开所选渠道，请检查 ego 后重试。"
                log(error.localizedDescription)
            }
        }
    }

    public func openTaskDestination() {
        if state.taskPlatforms.contains(where: \.usesBrowser) { openWorkspace() }
        else if state.overallPhase == .awaitingConfirm { newDraft() }
        else { reset() }
    }

    public func revealMomentsImages() -> [URL] {
        guard state.platformPhase[.wechatMoments] == .awaitingConfirm,
              let count = draftRequest?.assets.count, let exporter = try? MomentsImageExport() else { return [] }
        return exporter.imageURLs(count: count)
    }

    public func openChannel(_ platform: PlatformID) {
        guard platform.usesBrowser, state.taskPlatforms.contains(platform), !state.isHandingOff, !state.isSettling,
              [.needLogin, .failed, .cancelled].contains(state.platformPhase[platform]) else { return }
        if state.overallPhase == .preparing {
            queuedChannel = platform
            state.navigationMessage = "其余渠道填写结束后，将打开\(platform.title)页面。"
            return
        }
        state.isHandingOff = true
        state.navigationMessage = nil
        let token = generation
        Task {
            defer { if generation == token { state.isHandingOff = false } }
            do { try await service.openChannel(platform) }
            catch {
                guard generation == token else { return }
                state.navigationMessage = error is ChannelNavigationError
                    ? "\(platform.title)页面不可用，请在本次任务工作区中检查。"
                    : "未能打开渠道页面，内容已保留，请重试。"
                log(error.localizedDescription)
            }
        }
    }

    public func openWorkspace() {
        guard state.hasEnded, !state.isHandingOff, !state.isSettling else { return }
        state.isHandingOff = true
        state.canIgnoreWorkspaceError = false
        let completed = state.hasEnded
        let token = generation
        state.navigationMessage = nil
        Task {
            defer { if generation == token { state.isHandingOff = false } }
            do {
                // Final acknowledgement only activates ego, even if setup failed before a Space was captured.
                try await service.openWorkspace(id: service.workspaceID ?? 0)
                guard generation == token else { return }
                if completed {
                    state.history.insert(DispatchRecord(title: state.title, markdown: state.markdown,
                        platforms: state.taskPlatforms, assetPaths: state.assetPaths,
                        assetData: state.assetData, workspaceID: service.workspaceID), at: 0)
                    state.isHandingOff = false
                    clearCompletedDraft()
                    state.eventLog = []
                    state.platformPhase = [:]
                    state.notice = "上一份已交接，可以开始新一份内容"
                }
            } catch {
                guard generation == token else { return }
                state.navigationMessage = "未能激活 ego，内容已保留，请重试。"
                state.canIgnoreWorkspaceError = true
                log(error.localizedDescription)
            }
        }
    }
    /// Explicit acknowledgement ends the local task without accessing the browser again.
    public func ignoreWorkspaceError() {
        guard state.canIgnoreWorkspaceError, state.hasEnded,
              !state.isHandingOff, !state.isSettling else { return }
        clearCompletedDraft()
        state.eventLog = []
        state.notice = nil
    }
    /// Notification navigation does not archive/reset content or alter another task's state.
    public func openNotificationWorkspace(taskID: UUID, workspaceID: Int) async {
        guard workspaceID >= 0 else { state.notice = "通知中的工作区无效"; return }
        guard taskID != state.taskID || state.overallPhase != .preparing else {
            state.notice = "此任务仍在填写中，请完成后再打开工作区"
            return
        }
        guard openingNotificationSpaces.insert(workspaceID).inserted else { return }
        defer { openingNotificationSpaces.remove(workspaceID) }
        do { try await service.openWorkspace(id: workspaceID) }
        catch {
            state.notice = "未能激活 ego，内容已保留，请重试"
            log("通知工作区 \(workspaceID)：\(error.localizedDescription)")
        }
    }
    public func canRetry(_ platform: PlatformID) -> Bool {
        state.taskPlatforms.contains(platform) && state.platformPhase[platform] == .failed
            && state.platformOutcomes[platform]?.failure?.recovery == .retryAllowed
    }

    public func retry(_ platform: PlatformID) {
        guard canRetry(platform), state.hasEnded, !state.isHandingOff, !state.isSettling,
              draftRequest != nil else { return }
        state.overallPhase = .preparing
        state.platformPhase[platform] = .preparing
        state.currentPlatform = platform
        state.platformEvents[platform] = nil
        state.navigationMessage = nil
        let token = generation
        runningTask = Task {
            do {
                try await service.prepareRetry(platform)
                try Task.checkCancellation()
                guard generation == token else { return }
                try await runOnePlatform(platform, command: .retry)
            } catch {
                guard generation == token else { return }
                if error is CancellationError || Task.isCancelled {
                    state.platformPhase[platform] = .cancelled
                } else {
                    apply(.failed((error as? ChannelFailure) ?? .init(code: .executionFailed, stage: .openingEditor,
                        detail: error.localizedDescription, recovery: .inspectionRequired)), to: platform)
                }
            }
            guard generation == token else { return }
            await finishTask()
        }
    }

    public func resumeWaitingLogins() { resumePlatforms(state.waitingLoginPlatforms) }

    public func resume(_ platform: PlatformID) { resumePlatforms([platform]) }

    private func resumePlatforms(_ platforms: [PlatformID]) {
        guard state.overallPhase == .needLogin, !state.isHandingOff, !state.isSettling,
              draftRequest != nil, !platforms.isEmpty,
              platforms.allSatisfy({ state.waitingLoginPlatforms.contains($0) }) else { return }
        state.overallPhase = .preparing
        state.navigationMessage = nil
        let token = generation
        runningTask = Task {
            do {
                try await service.resumeControl()
                for platform in platforms {
                    try Task.checkCancellation()
                    guard generation == token else { return }
                    do { try await runOnePlatform(platform, command: .resumeAfterUser) }
                    catch {
                        if error is CancellationError || Task.isCancelled { throw CancellationError() }
                        apply(.failed(.init(code: .executionFailed, stage: .openingEditor,
                            detail: error.localizedDescription, recovery: .inspectionRequired)), to: platform)
                    }
                }
            } catch {
                guard generation == token else { return }
                if error is CancellationError || Task.isCancelled {
                    for platform in state.taskPlatforms where [.needLogin, .pending, .preparing].contains(state.platformPhase[platform]) {
                        state.platformPhase[platform] = .cancelled
                    }
                } else {
                    state.navigationMessage = "未能恢复浏览器控制权，内容已保留，请重试。"
                    log(error.localizedDescription)
                }
            }
            guard generation == token else { return }
            await finishTask()
        }
    }

    public func skipWaitingLogins() {
        guard state.overallPhase == .needLogin, !state.isHandingOff, !state.isSettling else { return }
        for platform in state.waitingLoginPlatforms {
            apply(.failed(.init(code: .executionFailed, stage: .checkingLogin,
                detail: "已跳过登录，请手工处理", recovery: .inspectionRequired)), to: platform)
        }
        state.overallPhase = .preparing
        runningTask = Task { await finishTask() }
    }

    private func finishTask() async {
        let token = generation
        state.currentPlatform = nil
        if !Task.isCancelled, state.waitingLoginPlatforms.isEmpty {
            for platform in state.taskPlatforms where !platform.usesBrowser && state.platformPhase[platform] == .pending {
                do { try await runOnePlatform(platform) }
                catch {
                    if error is CancellationError || Task.isCancelled { state.platformPhase[platform] = .cancelled }
                    else { apply(.failed(.init(code: .executionFailed, stage: .uploadingAssets,
                        detail: error.localizedDescription, recovery: .retryAllowed)), to: platform) }
                }
            }
        }
        guard generation == token else { return }
        state.currentPlatform = nil
        if Task.isCancelled {
            for platform in state.taskPlatforms where state.platformPhase[platform] == .pending {
                state.platformPhase[platform] = .cancelled
            }
        }
        let cancelled = state.taskPlatforms.contains { state.platformPhase[$0] == .cancelled }
        if cancelled {
            for platform in state.waitingLoginPlatforms { state.platformPhase[platform] = .cancelled }
        }
        let phase: TargetPhase = cancelled ? .cancelled : !state.waitingLoginPlatforms.isEmpty ? .needLogin
            : state.taskPlatforms.allSatisfy { state.platformPhase[$0] == .awaitingConfirm } ? .awaitingConfirm : .failed
        state.isSettling = true
        // Cancellation stops editor operations, but must not cancel returning browser control.
        let settlement = Task { @MainActor in
            do {
                if phase == .needLogin { try await service.handOff() }
                else { try await service.completeTask() }
            } catch {
                guard generation == token else { return }
                state.navigationMessage = "未能交还浏览器控制权，内容已保留；可点击渠道图标或前往按钮重试。"
                log("浏览器收尾失败：\(error.localizedDescription)")
            }
        }
        await settlement.value
        guard generation == token else { return }
        state.isSettling = false
        state.overallPhase = phase
        if phase == .needLogin {
            state.notice = "请点击渠道旁的登录图标，登录后继续填写"
        } else {
            state.notice = state.taskPlatforms.contains(.wechatMoments) ? state.platformMessages[.wechatMoments]
                : (phase == .awaitingConfirm ? "全部已填好，请检查并发布" : "填写已结束，请前往浏览器检查")
            onCompletion(DispatchCompletion(taskID: state.taskID, workspaceID: notificationWorkspaceID,
                phase: phase, platforms: state.taskPlatforms, phases: state.platformPhase,
                failures: state.platformOutcomes.compactMapValues(\.failure)))
        }
        if let platform = queuedChannel {
            queuedChannel = nil
            openChannel(platform)
        }
    }
    // MARK: - 分发

    public func dispatch() {
        guard canDispatch else { return }
        state.overallPhase = .preparing
        notificationWorkspaceID = nil
        state.errorMessage = nil
        state.eventLog = []
        state.platformOutcomes = [:]; state.platformEvents = [:]; state.platformMessages = [:]; attempts = [:]
        for p in state.selectedPlatforms { state.platformPhase[p] = .pending }

        let platforms = state.selectedPlatforms
        state.taskPlatforms = platforms
        generation = UUID()
        let token = generation
        state.taskID = token
        if let historyStore {
            do {
                try historyStore.save(DispatchHistoryEntry(id: token, startedAt: Date(),
                                                          body: state.markdown, channels: platforms))
                historyRevision += 1
                historyError = nil
            } catch {
                historyError = error.localizedDescription
                log("发布历史保存失败：\(error.localizedDescription)")
            }
        }
        draftRequest = ChannelRequest(title: state.title.trimmingCharacters(in: .whitespacesAndNewlines),
                                      body: state.markdown.trimmingCharacters(in: .whitespacesAndNewlines),
                                      assets: state.assetPaths, originalBody: platforms.contains(.wechatMoments) ? state.markdown : nil)
        if let writingBaseline, let submitted = draftRequest?.body {
            WritingLearning.shared.analyze(id: writingDraftID, baseline: writingBaseline, submitted: submitted)
        }
        runningTask = Task {
            await notifier.prepare()
            let browserPlatforms = platforms.filter(\.usesBrowser)
            do {
                try await service.beginTask(id: token, requiresBrowser: !browserPlatforms.isEmpty)
                guard generation == token else { return }
                notificationWorkspaceID = service.workspaceID
            } catch {
                guard generation == token else { return }
                let cancelled = error is CancellationError || Task.isCancelled
                if !cancelled { state.errorMessage = error.localizedDescription }
                for p in (cancelled ? platforms : browserPlatforms.isEmpty ? platforms : browserPlatforms) {
                    state.platformPhase[p] = cancelled ? .cancelled : .failed
                    state.platformMessages[p] = cancelled ? "已取消" : error.localizedDescription
                }
                await finishTask(); return
            }
            for p in browserPlatforms {
                guard token == generation else { return }
                if Task.isCancelled {
                    for pending in platforms where state.platformPhase[pending] == .pending { state.platformPhase[pending] = .cancelled }
                    break
                }
                do {
                    try await runOnePlatform(p)
                } catch {
                    guard generation == token else { return }
                    if error is CancellationError || Task.isCancelled {
                        state.platformPhase[p] = .cancelled
                        for pending in platforms where state.platformPhase[pending] == .pending { state.platformPhase[pending] = .cancelled }
                        break
                    }
                    apply(.failed(.init(code: .executionFailed, stage: .openingEditor, detail: error.localizedDescription, recovery: .retryAllowed)), to: p)
                }
            }
            guard generation == token else { return }
            await finishTask()
            if !browserPlatforms.isEmpty, browserPlatforms.allSatisfy({ state.platformPhase[$0] == .awaitingConfirm || state.platformPhase[$0] == .needLogin }) {
                log("请在 ego 浏览器检查网页渠道草稿并手工发布。")
            }
        }
    }

    func runOnePlatform(_ platform: PlatformID, command: ChannelCommand = .prepare) async throws {
        guard let request = draftRequest else { return }
        let execution = ChannelExecutionID(taskID: generation, platform: platform)
        attempts[platform] = execution.attemptID
        defer {
            if generation == execution.taskID { notificationWorkspaceID = service.workspaceID }
            if attempts[platform] == execution.attemptID { attempts[platform] = nil }
        }
        state.currentPlatform = platform
        state.platformPhase[platform] = .preparing
        let outcome = try await service.execute(request: request, execution: execution, command: command,
            onEvent: { [weak self] event in self?.receive(event) })
        try Task.checkCancellation()
        guard generation == execution.taskID, attempts[platform] == execution.attemptID else { return }
        attempts[platform] = nil
        apply(outcome, to: platform)
    }

    func receive(_ event: ChannelEvent) {
        guard event.execution.taskID == generation,
              attempts[event.execution.platform] == event.execution.attemptID,
              state.platformPhase[event.execution.platform] == .preparing else { return }
        state.platformEvents[event.execution.platform] = event
        if case .diagnostic(let message) = event.payload { log(message) }
    }

    private func apply(_ outcome: ChannelOutcome, to platform: PlatformID) {
        state.platformOutcomes[platform] = outcome
        switch outcome {
        case .readyForReview(let message):
            state.platformPhase[platform] = .awaitingConfirm
            state.platformMessages[platform] = message
        case .waitingForUser(let failure):
            state.platformPhase[platform] = failure.recovery == .loginRequired ? .needLogin : .failed
            state.platformMessages[platform] = failure.detail
        case .failed(let failure):
            state.platformPhase[platform] = .failed
            state.platformMessages[platform] = failure.detail
        }
        if let failure = outcome.failure { log("[\(platform.rawValue)] \(failure.code.rawValue) / \(failure.stage.rawValue) / \(failure.diagnosticID): \(failure.detail)") }
    }

    public func cancel() {
        guard state.overallPhase == .preparing, !state.isSettling else { return }
        runningTask?.cancel()
    }

    public func editUnfinishedChannels() {
        guard !state.isHandingOff, [.failed, .cancelled].contains(state.overallPhase) else { return }
        let unfinished = state.taskPlatforms.filter { state.platformPhase[$0] != .awaitingConfirm }
        reset()
        state.selectedPlatforms = unfinished
    }
    public func newDraft() {
        guard state.overallPhase == .awaitingConfirm else { return }
        clearCompletedDraft()
    }
    private func clearCompletedDraft() {
        guard state.hasEnded, !state.isHandingOff, !state.isSettling else { return }
        reset()
        clearWritingDraft()
        state.title = ""; state.markdown = ""
        state.assetPaths = []; state.assetData = [:]
    }
    public func reset() {
        guard state.overallPhase != .preparing, !state.isHandingOff, !state.isSettling else { return }
        generation = UUID()
        runningTask?.cancel()
        state.currentPlatform = nil
        state.platformMessages = [:]
        state.platformOutcomes = [:]; state.platformEvents = [:]; attempts = [:]
        state.taskPlatforms = []
        state.taskID = nil
        notificationWorkspaceID = nil
        queuedChannel = nil
        draftRequest = nil
        state.overallPhase = .pending
        state.errorMessage = nil
        state.navigationMessage = nil
        state.canIgnoreWorkspaceError = false
        for p in state.selectedPlatforms { state.platformPhase[p] = .pending }
    }
}

