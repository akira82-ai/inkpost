import Foundation
import Testing
@testable import PublishKit

@MainActor
struct DispatchControllerTests {
    private func makeController(_ service: FakeDispatchService, onCompletion: @escaping @MainActor (DispatchCompletion) -> Void = { _ in }) -> DispatchController {
        let defaults = UserDefaults(suiteName: "inkpost-tests-\(UUID().uuidString)")!
        let controller = DispatchController(service: service, settings: DispatchSettings(defaults: defaults), onCompletion: onCompletion)
        controller.state.selectedPlatforms = [.zhihu, .jike, .x]
        controller.state.title = "Test title"
        controller.state.markdown = "Test **body**"
        return controller
    }

    private func waitForDispatch(_ controller: DispatchController) async throws {
        let deadline = Date().addingTimeInterval(3)
        while controller.state.overallPhase == .preparing && Date() < deadline {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        #expect(controller.state.overallPhase != .preparing, "Dispatch timed out")
    }

    @Test func momentsWaitsForWebLoginAndPreservesOriginalText() async throws {
        let service = FakeDispatchService()
        service.statuses[.x] = "needLogin"
        let controller = makeController(service)
        controller.state.selectedPlatforms = [.wechatMoments, .x]
        controller.state.markdown = "  正文\n第二段\n"
        controller.dispatch()
        try await waitForDispatch(controller)
        #expect(service.platforms == [.x])
        #expect(controller.state.platformPhase[.wechatMoments] == .pending)

        service.statuses[.x] = "draftReady"
        controller.resumeWaitingLogins()
        try await waitForDispatch(controller)
        #expect(service.platforms == [.x, .x, .wechatMoments])
        #expect(service.requests.last?.originalBody == "  正文\n第二段\n")
        #expect(controller.state.platformPhase[.wechatMoments] == .awaitingConfirm)
    }

    @Test func retryOnlyFailedChannelUsesOriginalSnapshotAndPreventsDoubleClick() async throws {
        let service = FakeDispatchService()
        service.statuses[.x] = "failed"
        let controller = makeController(service)
        controller.dispatch()
        try await waitForDispatch(controller)
        #expect(controller.canRetry(.x))
        #expect(!controller.canRetry(.zhihu))
        controller.state.markdown = "edited after submission"
        service.statuses[.x] = "draftReady"
        controller.retry(.x)
        controller.retry(.x)
        controller.reset()
        try await waitForDispatch(controller)
        #expect(service.retries == [.x])
        #expect(service.platforms == [.zhihu, .jike, .x, .x])
        #expect(service.requests.last?.body == "Test **body**")
        #expect(controller.state.overallPhase == .awaitingConfirm)
        #expect(service.completionCount == 2)
    }

    @Test func retryPreparationFailureDoesNotRerunAnyChannel() async throws {
        let service = FakeDispatchService()
        service.statuses[.x] = "failed"
        let controller = makeController(service)
        controller.dispatch()
        try await waitForDispatch(controller)
        service.retryFails = true
        controller.retry(.x)
        try await waitForDispatch(controller)
        #expect(service.platforms == [.zhihu, .jike, .x])
        #expect(controller.state.platformPhase[.zhihu] == .awaitingConfirm)
        #expect(!controller.canRetry(.x))
        #expect(service.completionCount == 2)
    }

    @Test(arguments: [
        ("A", "C", ["B", "A", "C"]),
        ("C", "A", ["C", "A", "B"]),
        ("A", "B", ["A", "B", "C"]),
        ("B", "A", ["B", "A", "C"]),
        ("B", "C", ["A", "B", "C"]),
        ("C", "B", ["A", "C", "B"]),
        ("A", "A", ["A", "B", "C"]),
        ("B", "B", ["A", "B", "C"]),
        ("C", "C", ["A", "B", "C"])
    ])
    func imageDropInsertsBeforeTarget(source: String, target: String, expected: [String]) {
        let controller = makeController(FakeDispatchService())
        controller.state.assetPaths = ["A", "B", "C"]
        let previews = ["A": Data([1]), "B": Data([2]), "C": Data([3])]
        controller.state.assetData = previews
        controller.moveAsset(source, before: target)
        #expect(controller.state.assetPaths == expected)
        #expect(controller.state.assetData == previews)
    }

    @Test func invalidOrDisabledImageDropsPreserveDraft() {
        let controller = makeController(FakeDispatchService())
        let paths = ["A", "B", "C"]
        controller.state.assetPaths = paths
        controller.moveAsset("missing", before: "A")
        controller.moveAsset("A", before: "missing")
        #expect(controller.state.assetPaths == paths)
        for phase in [TargetPhase.preparing, .awaitingConfirm, .failed, .cancelled] {
            controller.state.overallPhase = phase
            controller.moveAsset("C", before: "A")
            #expect(controller.state.assetPaths == paths)
        }
        #expect(controller.state.title == "Test title")
        #expect(controller.state.markdown == "Test **body**")
    }

    @Test func repeatedImageDropsDeliverCompleteOrderedSnapshotToEveryChannel() async throws {
        let service = FakeDispatchService()
        let controller = makeController(service)
        controller.state.selectedPlatforms = [.zhihu, .jike, .x, .weibo, .juejin, .xiaohongshu]
        controller.state.assetPaths = ["A", "B", "C", "D", "E", "F"]
        controller.moveAsset("A", before: "C")
        controller.moveAsset("F", before: "B")
        controller.moveAsset("C", before: "A")
        let expected = ["F", "B", "C", "A", "D", "E"]
        #expect(controller.state.assetPaths == expected)
        controller.dispatch()
        controller.moveAsset("E", before: "F")
        try await waitForDispatch(controller)
        #expect(service.platforms == controller.state.selectedPlatforms)
        #expect(service.requests.count == 6)
        #expect(service.requests.allSatisfy { $0.assets == expected })
        #expect(controller.state.assetPaths == expected)
    }

    @Test func completionSnapshotPreservesOriginalTaskAndFailureForPresentation() async throws {
        let service = FakeDispatchService()
        service.statuses = [.jike: "failed"]
        var notices: [DispatchCompletion] = []
        let controller = makeController(service, onCompletion: { notices.append($0) })
        controller.dispatch()
        let taskID = controller.state.taskID
        try await waitForDispatch(controller)
        let notice = try #require(notices.first)
        #expect(notices.count == 1)
        #expect(notice.taskID == taskID)
        #expect(notice.workspaceID == 42)
        #expect(notice.phases[.zhihu] == .awaitingConfirm)
        #expect(notice.phases[.jike] == .failed)
        #expect(notice.failures[.jike]?.detail == "failed")
        controller.reset()
        #expect(notice.taskID == taskID)
        #expect(notice.workspaceID == 42)
        #expect(notice.failures[.jike]?.detail == "failed")
    }

    @Test func notificationOpensItsOriginalSpaceWithoutResettingCurrentDraft() async {
        let service = FakeDispatchService()
        let controller = makeController(service)
        let oldTask = UUID()
        controller.state.taskID = UUID()
        controller.state.overallPhase = .preparing
        await controller.openNotificationWorkspace(taskID: oldTask, workspaceID: 17)
        #expect(service.notificationSpaces == [17])
        #expect(controller.state.overallPhase == .preparing)
        #expect(controller.state.markdown == "Test **body**")
        #expect(controller.state.history.isEmpty)
        await controller.openNotificationWorkspace(taskID: controller.state.taskID!, workspaceID: 42)
        #expect(service.notificationSpaces == [17])
        service.handoffFails = true
        await controller.openNotificationWorkspace(taskID: oldTask, workspaceID: 18)
        #expect(controller.state.notice?.contains("内容已保留") == true)
        #expect(controller.state.markdown == "Test **body**")
        await controller.openNotificationWorkspace(taskID: oldTask, workspaceID: -1)
        #expect(service.notificationSpaces == [17, 18])
    }

    @Test func notificationCarriesImmutableTaskAndSpaceIdentity() {
        let taskID = UUID()
        let content = CompletionNotifier.content(message: "即刻需要登录", title: "2 个渠道已填好，1 个待处理",
                                                taskID: taskID, workspaceID: 17)
        #expect(content.title == "2 个渠道已填好，1 个待处理")
        #expect(content.userInfo[CompletionNotifier.workspaceIDKey] as? Int == 17)
        #expect(content.userInfo[CompletionNotifier.taskIDKey] as? String == taskID.uuidString)
        let withoutSpace = CompletionNotifier.content(message: "失败", title: "需要处理", taskID: taskID, workspaceID: nil)
        #expect(withoutSpace.userInfo[CompletionNotifier.workspaceIDKey] == nil)
    }

    @Test func testSerialDispatchPreservesRequestAndMapsResults() async throws {
        let service = FakeDispatchService()
        service.statuses = [.zhihu: "draftReady", .jike: "needLogin", .x: "failed"]
        let controller = makeController(service)
        controller.dispatch()
        #expect(!controller.canDispatch)
        try await waitForDispatch(controller)
        #expect(service.platforms == [.zhihu, .jike, .x])
        #expect(controller.state.platformPhase[.zhihu] == .awaitingConfirm)
        #expect(controller.state.platformPhase[.jike] == .needLogin)
        #expect(controller.state.platformPhase[.x] == .failed)
        #expect(service.requests[0].body == "Test **body**")
        #expect(service.requests[1] == service.requests[0])
        #expect(service.requests[2] == service.requests[0])
    }

    @Test func testRetryOnlyResumesFailedChannelAndKeepsSnapshot() async throws {
        let service = FakeDispatchService()
        service.statuses[.x] = "needLogin"
        let controller = makeController(service)
        controller.dispatch()
        try await waitForDispatch(controller)
        #expect(controller.state.overallPhase == .needLogin)
        let original = service.requests.last
        let originalBody = service.bodies.last
        let originalAssets = service.assetSnapshots.last
        controller.state.markdown = "Changed during pause"
        controller.state.assetPaths = ["/tmp/changed.png"]
        service.statuses[.x] = "draftReady"
        controller.resume(.x)
        try await waitForDispatch(controller)
        #expect(service.platforms == [.zhihu, .jike, .x, .x])
        #expect(service.requests.last == original)
        #expect(service.bodies.last == originalBody)
        #expect(service.assetSnapshots.last == originalAssets)
        #expect(controller.state.overallPhase == .awaitingConfirm)
    }

    @Test func productInputMatrixDoesNotApplyChannelTitlePolicy() async throws {
        for title in ["", "标题"] {
            for assets in [[], ["/tmp/optional.png"]] {
                let service = FakeDispatchService()
                let controller = makeController(service)
                controller.state.selectedPlatforms = [.simFixture, .jike]
                controller.state.title = title
                controller.state.assetPaths = assets
                #expect(controller.canDispatch)
                controller.dispatch()
                try await waitForDispatch(controller)
                #expect(service.requests.count == 2)
                #expect(service.requests.allSatisfy { $0.title == title && $0.assets == assets })
            }
        }
        let controller = makeController(FakeDispatchService())
        controller.state.selectedPlatforms = []
        #expect(!controller.canDispatch)
        controller.state.selectedPlatforms = [.jike]
        controller.state.markdown = ""
        controller.state.assetPaths = ["/tmp/image.png"]
        #expect(!controller.canDispatch)
    }

    @Test func testZhihuOptionalTitleCanDispatch() {
        let controller = makeController(FakeDispatchService())
        controller.state.selectedPlatforms = [.zhihu]
        controller.state.title = ""
        #expect(controller.canDispatch)
        controller.state.title = "想法标题"
        #expect(controller.canDispatch)
        controller.state.selectedPlatforms = [.zhihu, .x]
        #expect(controller.canDispatch)
    }

    @Test func testZhihuRejectsArticleNavigationBeforeBrowserExecution() async throws {
        let bridge = try EgoBridge(spaceName: "unused", engine: EgoLiteEngine(binaryPath: "/usr/bin/false"))
        for url in ["https://zhuanlan.zhihu.com/write", "https://www.zhihu.com/creator", "https://www.zhihu.com/?redirect=article"] {
            do {
                _ = try await ZhihuChannelAdapter.navigate(bridge: bridge, url: url)
                Issue.record("Unexpected navigation: \(url)")
            } catch {
                #expect(error.localizedDescription.contains("知乎想法仅允许打开首页"))
            }
        }
    }

    @Test func testZhihuUsesThoughtComposerInsteadOfArticle() {
        #expect(PlatformID.zhihu.entryURL == "https://www.zhihu.com/")
        #expect(!PlatformID.zhihu.isArticle)
        #expect(PlatformID.simFixture.isArticle)
        #expect(ZhihuChannelAdapter().capabilities.usesTitle == true)
    }

    @Test func testDispatchTrimsEdgesAndPreservesInternalWhitespaceAndMarkdown() async throws {
        let service = FakeDispatchService()
        let controller = makeController(service)
        controller.state.selectedPlatforms = [.zhihu, .jike, .x, .weibo, .juejin, .bilibili, .xiaohongshu, .simFixture]
        let expectedTitle = "标题  🖋️\t副标题"
        let expectedBody = "**正文**\n\n  尾部  \n  #AI\t##工具\n #中文"
        let originalTitle = " \t\r\n" + expectedTitle + "\r\n\t "
        let original = " \t\r\n" + expectedBody + "\r\n\t "
        controller.state.title = originalTitle
        controller.state.markdown = original
        controller.dispatch()
        try await waitForDispatch(controller)
        #expect(service.platforms == controller.state.selectedPlatforms)
        #expect(service.requests.allSatisfy { $0.title == expectedTitle && $0.body == expectedBody })
        #expect(service.requests.count == controller.state.selectedPlatforms.count)
        #expect(controller.state.title == originalTitle)
        #expect(controller.state.markdown == original)
    }


    @Test func testTrimmedInputSnapshotSurvivesDispatchAndResume() async throws {
        let service = FakeDispatchService()
        service.statuses[.x] = "needLogin"
        let controller = makeController(service)
        let title = "  标题 🖋️  "
        let body = "  **正文**\n\n\n  ```swift\n  let x = 1\n  ```\n尾部  \n  #AI\t##工具\n #中文  "
        let paths = ["/tmp/second.png", "/tmp/first.png"]
        controller.state.title = title
        controller.state.markdown = body
        controller.state.assetPaths = paths
        controller.dispatch()
        try await waitForDispatch(controller)
        #expect(controller.state.title == title)
        #expect(controller.state.markdown == body)
        controller.state.title = "changed"
        controller.state.markdown = "changed"
        controller.state.assetPaths = []
        service.statuses[.x] = "draftReady"
        controller.resume(.x)
        try await waitForDispatch(controller)
        #expect(service.requests.count == 4)
        for request in service.requests {
            #expect(request.title == "标题 🖋️")
            #expect(request.body == "**正文**\n\n\n  ```swift\n  let x = 1\n  ```\n尾部  \n  #AI\t##工具\n #中文")
            #expect(request.html.isEmpty)
            #expect(request.assets == paths)
        }
    }

    @Test(arguments: ["", " \t\r\n "])
    func testEmptyOptionalFieldsRemainEmpty(title: String) async throws {
        let service = FakeDispatchService()
        let controller = makeController(service)
        controller.state.title = title
        controller.state.assetPaths = []
        controller.dispatch()
        try await waitForDispatch(controller)
        #expect(service.requests.count == 3)
        #expect(service.requests.allSatisfy { $0.title.isEmpty && $0.html.isEmpty && $0.assets.isEmpty })
        #expect(controller.state.title == title)
    }

    @Test func testWhitespaceOnlyBodyIsRejectedWithoutMutation() {
        let service = FakeDispatchService()
        let controller = makeController(service)
        controller.state.markdown = " \n\t "
        controller.dispatch()
        #expect(service.requests.isEmpty)
        #expect(controller.state.markdown == " \n\t ")
        #expect(controller.state.overallPhase == .pending)
        #expect(controller.state.taskID == nil)
    }

    @Test func testVerificationFailureIsNotReportedAsFilled() async throws {
        let service = FakeDispatchService()
        service.verificationFailure = .zhihu
        let controller = makeController(service)
        controller.dispatch()
        controller.dispatch()
        try await waitForDispatch(controller)
        #expect(service.platforms.count == 3)
        #expect(controller.state.overallPhase == .failed)
        #expect(controller.state.platformPhase[.zhihu] == .failed)
        #expect(controller.state.platformMessages[.zhihu]?.contains("verification") == true)
    }

    @Test func testEditingUnfinishedChannelsPreservesContentAndExcludesCompleted() async throws {
        let service = FakeDispatchService(); service.statuses[.x] = "failed"
        let controller = makeController(service)
        controller.dispatch(); try await waitForDispatch(controller)
        controller.editUnfinishedChannels()
        #expect(controller.state.overallPhase == .pending)
        #expect(controller.state.selectedPlatforms == [.x])
        #expect(controller.state.markdown == "Test **body**")
    }

    @Test func testSavedChannelSelectionIncludesEmptySelection() {
        let defaults = UserDefaults(suiteName: "inkpost-channels-\(UUID().uuidString)")!
        let settings = DispatchSettings(defaults: defaults)
        settings.savePlatforms([.zhihu, .x])
        #expect(settings.selectedPlatforms() == [.zhihu, .x])
        settings.savePlatforms([])
        #expect(settings.selectedPlatforms().isEmpty)
    }

    @Test func testServiceFailureDoesNotPreventNextPlatform() async throws {
        let service = FakeDispatchService()
        service.throwPlatform = .zhihu
        let controller = makeController(service)
        controller.dispatch()
        try await waitForDispatch(controller)
        #expect(controller.state.platformPhase[.zhihu] == .failed)
        #expect(controller.state.platformPhase[.x] == .awaitingConfirm)
        #expect(service.platforms.count == 3)
    }

    @Test func testEmptyContentDoesNotInvokeService() {
        let service = FakeDispatchService()
        let controller = makeController(service)
        controller.state.markdown = ""
        controller.dispatch()
        #expect(controller.state.overallPhase == .pending)
        #expect(service.platforms.isEmpty)
    }

    @Test func testResetClearsContractState() async throws {
        let controller = makeController(FakeDispatchService())
        controller.dispatch(); try await waitForDispatch(controller)
        #expect(!controller.state.platformOutcomes.isEmpty)
        controller.reset()
        #expect(controller.state.platformOutcomes.isEmpty)
        #expect(controller.state.platformEvents.isEmpty)
        #expect(controller.state.overallPhase == .pending)
    }

    private func waitForNavigation(_ controller: DispatchController) async throws {
        let deadline = Date().addingTimeInterval(3)
        while controller.state.isHandingOff && Date() < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(!controller.state.isHandingOff)
    }

    @Test func channelIconOpensRequestedChannelWithoutChangingResults() async throws {
        let service = FakeDispatchService()
        service.statuses = [.jike: "needLogin", .x: "failed"]
        let controller = makeController(service)
        controller.dispatch(); try await waitForDispatch(controller)
        let requestCount = service.requests.count
        controller.openChannel(.jike); controller.openChannel(.jike)
        try await waitForNavigation(controller)
        #expect(service.channelOpens == [.jike])
        #expect(controller.state.attentionPlatforms == [.jike, .x])
        #expect(controller.state.platformPhase[.zhihu] == .awaitingConfirm)
        #expect(controller.state.platformPhase[.jike] == .needLogin)
        #expect(controller.state.markdown == "Test **body**")
        #expect(controller.state.history.isEmpty)
        #expect(service.requests.count == requestCount)
    }

    @Test func missingPageReportsErrorAndFinalActionRetriesWorkspace() async throws {
        let service = FakeDispatchService(); service.statuses[.x] = "failed"; service.missingPage = true
        let controller = makeController(service)
        controller.dispatch(); try await waitForDispatch(controller)
        controller.openChannel(.x); try await waitForNavigation(controller)
        #expect(controller.state.navigationMessage?.contains("X页面不可用") == true)
        #expect(service.notificationSpaces.isEmpty)
        service.handoffFails = true
        controller.openTaskDestination(); try await waitForNavigation(controller)
        #expect(controller.state.navigationMessage?.contains("未能激活 ego") == true)
        service.handoffFails = false
        controller.openTaskDestination(); try await waitForNavigation(controller)
        #expect(service.channelOpens == [.x])
        #expect(service.notificationSpaces == [42, 42])
        #expect(controller.state.overallPhase == .pending)
        #expect(controller.state.markdown.isEmpty)
        #expect(controller.state.history.count == 1)
        controller.reset()
        #expect(controller.state.navigationMessage == nil)
    }

    @Test(arguments: ["awaitingConfirm", "failed", "cancelled"])
    func acknowledgingWorkspaceErrorClearsDraftWithoutBrowserOperations(_ rawPhase: String) async throws {
        let phase = try #require(TargetPhase(rawValue: rawPhase))
        let service = FakeDispatchService()
        let controller = makeController(service)
        controller.dispatch(); try await waitForDispatch(controller)
        controller.state.overallPhase = phase
        controller.state.assetPaths = ["original.png"]
        controller.state.assetData = ["original.png": Data([1])]
        let selection = controller.state.selectedPlatforms
        service.handoffFails = true
        controller.openTaskDestination(); try await waitForNavigation(controller)
        #expect(controller.state.canIgnoreWorkspaceError)
        #expect(!controller.state.markdown.isEmpty)
        let browserOpens = service.notificationSpaces
        let requestCount = service.requests.count
        controller.ignoreWorkspaceError(); controller.ignoreWorkspaceError()
        #expect(controller.state.overallPhase == .pending)
        #expect(controller.state.title.isEmpty && controller.state.markdown.isEmpty)
        #expect(controller.state.assetPaths.isEmpty && controller.state.assetData.isEmpty)
        #expect(controller.state.selectedPlatforms == selection)
        #expect(controller.state.taskID == nil && controller.state.taskPlatforms.isEmpty)
        #expect(controller.state.platformPhase.values.allSatisfy { $0 == .pending })
        #expect(controller.state.navigationMessage == nil && !controller.state.canIgnoreWorkspaceError)
        #expect(controller.state.eventLog.isEmpty)
        #expect(service.notificationSpaces == browserOpens)
        #expect(service.requests.count == requestCount)
        #expect(controller.canDispatch == false)
        controller.state.markdown = "New draft"
        #expect(controller.canDispatch)
    }

    @Test func workspaceAcknowledgementCannotClearActiveOrWaitingTask() {
        let controller = makeController(FakeDispatchService())
        for phase in [TargetPhase.pending, .preparing, .needLogin] {
            controller.state.overallPhase = phase
            controller.state.canIgnoreWorkspaceError = true
            controller.ignoreWorkspaceError()
            #expect(controller.state.markdown == "Test **body**")
        }
        controller.state.overallPhase = .awaitingConfirm
        controller.state.isHandingOff = true
        controller.ignoreWorkspaceError()
        #expect(!controller.state.markdown.isEmpty)
        controller.state.isHandingOff = false
        controller.state.isSettling = true
        controller.ignoreWorkspaceError()
        #expect(!controller.state.markdown.isEmpty)
        controller.state.isSettling = false
        controller.state.canIgnoreWorkspaceError = false
        controller.ignoreWorkspaceError()
        #expect(!controller.state.markdown.isEmpty)
    }

    @Test func navigationBlocksResumeEditAndResetUntilItFinishes() async throws {
        let service = FakeDispatchService(); service.statuses[.x] = "needLogin"
        let controller = makeController(service)
        controller.dispatch(); try await waitForDispatch(controller)
        let task = controller.state.taskID
        service.pauseNavigation = true
        controller.openChannel(.x)
        controller.resume(.x); controller.editUnfinishedChannels(); controller.reset()
        #expect(controller.state.taskID == task)
        #expect(controller.state.overallPhase == .needLogin)
        #expect(controller.state.isHandingOff)
        service.pauseNavigation = false
        try await waitForNavigation(controller)
        #expect(service.requests.count == 3)
        #expect(service.channelOpens == [.x])
    }

    @Test func navigationErrorDoesNotPretendPageIsMissingOrExposeRawError() async throws {
        let service = FakeDispatchService(); service.statuses[.x] = "failed"; service.navigationFailure = true
        let controller = makeController(service)
        controller.dispatch(); try await waitForDispatch(controller)
        controller.openChannel(.x); try await waitForNavigation(controller)
        #expect(controller.state.navigationMessage == "未能打开渠道页面，内容已保留，请重试。")
        #expect(controller.state.overallPhase == .failed)
    }

    @Test func testSuccessfulHandoffArchivesAndClearsOnlyCompletedDraft() async throws {
        let service = FakeDispatchService()
        let controller = makeController(service)
        controller.dispatch(); try await waitForDispatch(controller)
        let selection = controller.state.selectedPlatforms
        controller.openWorkspace(); controller.openWorkspace()
        while controller.state.isHandingOff { try await Task.sleep(for: .milliseconds(1)) }
        #expect(service.handoffCount == 1)
        #expect(controller.state.overallPhase == .pending)
        #expect(controller.state.title.isEmpty && controller.state.markdown.isEmpty)
        #expect(controller.state.history.count == 1)
        #expect(controller.state.history.first?.markdown == "Test **body**")
        #expect(controller.state.history.first?.workspaceID == 42)
        #expect(controller.state.selectedPlatforms == selection)
        controller.state.title = "Next"; controller.state.markdown = "Next body"
        controller.dispatch(); try await waitForDispatch(controller)
        #expect(controller.state.history.count == 1)
    }

    @Test func failedNavigationKeepsContentAndSuccessfulNavigationResetsPartialTask() async throws {
        let service = FakeDispatchService()
        let controller = makeController(service)
        controller.dispatch(); try await waitForDispatch(controller)
        service.handoffFails = true
        controller.openWorkspace()
        while controller.state.isHandingOff { try await Task.sleep(for: .milliseconds(1)) }
        #expect(controller.state.overallPhase == .awaitingConfirm)
        #expect(controller.state.markdown == "Test **body**")
        #expect(controller.state.history.isEmpty)
        controller.state.overallPhase = .failed
        service.handoffFails = false
        controller.openWorkspace()
        while controller.state.isHandingOff { try await Task.sleep(for: .milliseconds(1)) }
        #expect(controller.state.overallPhase == .pending)
        #expect(controller.state.markdown.isEmpty)
        #expect(controller.state.history.count == 1)
    }

    @Test func defaultSpaceZeroSupportsCompletionNotificationAndFinalActivation() async throws {
        let service = FakeDispatchService()
        service.workspaceID = 0
        let controller = makeController(service)
        controller.dispatch(); try await waitForDispatch(controller)
        let content = CompletionNotifier.content(message: "Done", title: "Inkpost", taskID: controller.state.taskID, workspaceID: 0)
        #expect(content.userInfo[CompletionNotifier.workspaceIDKey] as? Int == 0)
        controller.openWorkspace(); try await waitForNavigation(controller)
        #expect(service.notificationSpaces == [0])
        #expect(controller.state.overallPhase == .pending)
    }

    @Test func finalNavigationWaitsForConfirmedBrowserActivation() async throws {
        let service = FakeDispatchService()
        let controller = makeController(service)
        controller.dispatch(); try await waitForDispatch(controller)
        service.pauseWorkspaceNavigation = true
        controller.openWorkspace()
        try await Task.sleep(for: .milliseconds(10))
        #expect(controller.state.isHandingOff)
        #expect(controller.state.markdown == "Test **body**")
        #expect(controller.state.history.isEmpty)
        service.pauseWorkspaceNavigation = false
        try await waitForNavigation(controller)
        #expect(controller.state.overallPhase == .pending)
        #expect(controller.state.history.count == 1)
    }

    @Test func failedBrowserActivationPreservesDraftAndAllowsRetry() async throws {
        let service = FakeDispatchService()
        let controller = makeController(service)
        controller.dispatch(); try await waitForDispatch(controller)
        service.workspaceError = WorkspaceNavigationError.failed("ego activation failed")
        controller.openWorkspace(); try await waitForNavigation(controller)
        #expect(controller.state.title == "Test title")
        #expect(controller.state.markdown == "Test **body**")
        #expect(controller.state.history.isEmpty)
        #expect(controller.state.canIgnoreWorkspaceError)
        #expect(controller.state.navigationMessage?.contains("内容已保留") == true)
        service.workspaceError = nil
        controller.openWorkspace(); try await waitForNavigation(controller)
        #expect(controller.state.overallPhase == .pending)
    }

    @Test func finalActivationDoesNotRequireCapturedSpace() async throws {
        let service = FakeDispatchService()
        let controller = makeController(service)
        controller.dispatch(); try await waitForDispatch(controller)
        service.workspaceID = nil
        controller.openWorkspace(); try await waitForNavigation(controller)
        #expect(controller.state.markdown.isEmpty)
        #expect(controller.state.history.count == 1)
        #expect(controller.state.history.first?.workspaceID == nil)
        #expect(service.notificationSpaces == [0])
    }


    @Test func testCancellationStopsLaterChannelsAndPreservesDraft() async throws {
        let service = FakeDispatchService(); service.pause = true
        let controller = makeController(service)
        controller.dispatch()
        while service.platforms.isEmpty { try await Task.sleep(for: .milliseconds(1)) }
        controller.cancel(); try await waitForDispatch(controller)
        #expect(controller.state.overallPhase == .cancelled)
        #expect(service.platforms == [.zhihu])
        #expect(controller.state.platformPhase[.x] == .cancelled)
        #expect(controller.state.markdown == "Test **body**")
        controller.editUnfinishedChannels()
        #expect(controller.state.overallPhase == .pending)
    }

    @Test func testOldTaskAndWrongAttemptEventsAreIgnored() async throws {
        let service = FakeDispatchService()
        let controller = makeController(service)
        controller.dispatch(); try await waitForDispatch(controller)
        let previous = try #require(service.callbacks.first)
        let oldID = try #require(service.executions.first)
        controller.reset(); service.pause = true
        controller.dispatch()
        while service.platforms.count == 3 { try await Task.sleep(for: .milliseconds(1)) }
        let callback = try #require(service.callbacks.last)
        let current = try #require(service.executions.last)
        previous(.init(execution: oldID, payload: .diagnostic("old task")))
        callback(.init(execution: .init(taskID: current.taskID, platform: current.platform), payload: .diagnostic("wrong attempt")))
        #expect(!controller.state.eventLog.contains { $0.contains("old task") || $0.contains("wrong attempt") })
        callback(.init(execution: current, payload: .stage(.uploadingAssets)))
        #expect(controller.state.platformEvents[current.platform]?.payload == .stage(.uploadingAssets))
        controller.cancel(); try await waitForDispatch(controller)
        callback(.init(execution: current, payload: .diagnostic("after finish")))
        #expect(!controller.state.eventLog.contains { $0.contains("after finish") })
    }

    @Test func loginWaitIsNotCompletionAndBatchResumePreservesFinishedChannels() async throws {
        let service = FakeDispatchService()
        service.statuses = [.jike: "needLogin", .x: "needLogin"]
        var notices: [DispatchCompletion] = []
        let controller = makeController(service, onCompletion: { notices.append($0) })
        controller.dispatch(); try await waitForDispatch(controller)
        #expect(controller.state.overallPhase == .needLogin)
        #expect(service.completionCount == 0)
        #expect(notices.isEmpty)
        service.statuses[.jike] = "draftReady"
        controller.resumeWaitingLogins(); controller.resumeWaitingLogins()
        try await waitForDispatch(controller)
        #expect(controller.state.waitingLoginPlatforms == [.x])
        #expect(service.platforms == [.zhihu, .jike, .x, .jike, .x])
        #expect(service.completionCount == 0)
        service.statuses[.x] = "draftReady"
        controller.resumeWaitingLogins(); try await waitForDispatch(controller)
        #expect(service.platforms == [.zhihu, .jike, .x, .jike, .x, .x])
        #expect(service.completionCount == 1)
        #expect(notices.count == 1)
        #expect(service.requests.allSatisfy { $0 == service.requests.first })
    }

    @Test func skipRemainingLoginsFinishesAndFinalActionResetsFailedDraft() async throws {
        let service = FakeDispatchService(); service.statuses = [.jike: "needLogin", .x: "failed"]
        let controller = makeController(service)
        controller.dispatch(); try await waitForDispatch(controller)
        controller.skipWaitingLogins(); try await waitForDispatch(controller)
        #expect(controller.state.overallPhase == .failed)
        #expect(service.completionCount == 1)
        controller.openTaskDestination(); try await waitForNavigation(controller)
        #expect(service.channelOpens.isEmpty)
        #expect(service.notificationSpaces == [42])
        #expect(controller.state.markdown.isEmpty)
        #expect(controller.state.history.count == 1)
    }

    @Test func queuedChannelNavigationWaitsForRemainingAutomaticWork() async throws {
        let service = FakeDispatchService(); service.statuses[.jike] = "needLogin"; service.pausePlatform = .x
        let controller = makeController(service)
        controller.dispatch()
        while service.platforms.count < 3 { try await Task.sleep(for: .milliseconds(1)) }
        controller.openChannel(.jike)
        #expect(service.channelOpens.isEmpty)
        #expect(controller.state.navigationMessage?.contains("其余渠道") == true)
        service.pausePlatform = nil
        try await waitForDispatch(controller); try await waitForNavigation(controller)
        #expect(service.channelOpens == [.jike])
        #expect(controller.state.overallPhase == .needLogin)
        #expect(controller.state.markdown == "Test **body**")
    }

    @Test func settlementBlocksEditingAndRetainsErrorsWithoutHidingResults() async throws {
        let service = FakeDispatchService(); service.pauseCompletion = true; service.completionFails = true
        let controller = makeController(service)
        controller.dispatch()
        while !controller.state.isSettling { try await Task.sleep(for: .milliseconds(1)) }
        let task = controller.state.taskID
        controller.reset(); controller.openWorkspace(); controller.resumeWaitingLogins()
        #expect(controller.state.taskID == task)
        #expect(service.notificationSpaces.isEmpty)
        service.pauseCompletion = false
        try await waitForDispatch(controller)
        #expect(controller.state.overallPhase == .awaitingConfirm)
        #expect(controller.state.navigationMessage?.contains("未能交还") == true)
        #expect(!controller.state.markdown.isEmpty)
    }

    @Test func testImageBatchReportsAddedDuplicatesAndAllOverflow() throws {
        let controller = makeController(FakeDispatchService())
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==")!
        var paths: [String] = []
        for index in UInt8(0)..<8 {
            let file = root.appendingPathComponent("\(index).png")
            var data = png; data.append(index)
            try data.write(to: file); paths.append(file.path)
        }
        // A duplicate encountered after reaching the limit must remain a duplicate.
        controller.addAssets(paths + [paths[0]])
        #expect(controller.state.assetPaths.count == 6)
        #expect(controller.state.assetData.count == 6)
        #expect(controller.state.notice == "已添加 6 张图片；该图片已经添加；最多 6 张，2 张未添加")
    }

    @Test func testInvalidImageDoesNotDiscardRestOfBatch() throws {
        let controller = makeController(FakeDispatchService())
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let invalid = root.appendingPathComponent("broken.png")
        try Data("invalid image".utf8).write(to: invalid)
        let valid = root.appendingPathComponent("valid.png")
        try Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==")!.write(to: valid)
        controller.addAssets([invalid.path, valid.path])
        #expect(controller.state.assetPaths.count == 1)
        #expect(controller.state.notice?.contains("已添加 1 张图片") == true)
        #expect(controller.state.notice?.contains("broken.png：无法读取这张图片") == true)
    }
}

@MainActor
private final class FakeDispatchService: DispatchServicing {
    var workspaceID: Int? = 42
    var notificationSpaces: [Int] = []
    var pauseWorkspaceNavigation = false
    var workspaceError: Error?
    func openWorkspace(id: Int) async throws {
        notificationSpaces.append(id)
        while pauseWorkspaceNavigation { try await Task.sleep(for: .milliseconds(1)) }
        if let workspaceError { throw workspaceError }
        try await handOff()
    }
    var channelOpens: [PlatformID] = []
    var missingPage = false
    var pauseNavigation = false
    var navigationFailure = false
    func openChannel(_ platform: PlatformID) async throws {
        channelOpens.append(platform)
        while pauseNavigation { try await Task.sleep(for: .milliseconds(1)) }
        if missingPage { throw ChannelNavigationError.pageUnavailable }
        if navigationFailure { throw NSError(domain: "test-navigation", code: 1) }
    }
    var retries: [PlatformID] = []
    var retryFails = false
    func prepareRetry(_ platform: PlatformID) async throws {
        retries.append(platform)
        if retryFails { throw ChannelNavigationError.pageUnavailable }
    }
    var completionCount = 0
    var pauseCompletion = false
    var completionFails = false
    func completeTask() async throws {
        completionCount += 1
        while pauseCompletion { try await Task.sleep(for: .milliseconds(1)) }
        if completionFails { throw NSError(domain: "test-completion", code: 1) }
    }
    var handoffCount = 0
    var handoffFails = false
    func handOff() async throws {
        handoffCount += 1
        if handoffFails { throw NSError(domain: "test-handoff", code: 1) }
    }
    var statuses: [PlatformID: String] = [:]
    var throwPlatform: PlatformID?
    var verificationFailure: PlatformID?
    var platforms: [PlatformID] = []
    var pause = false
    var pausePlatform: PlatformID?
    var callbacks: [@MainActor @Sendable (ChannelEvent) -> Void] = []
    var executions: [ChannelExecutionID] = []
    var requests: [ChannelRequest] = []
    var bodies: [String] = []
    var assetSnapshots: [[String]] = []
    func beginTask(id: UUID) async throws {}
    func resumeControl() async throws {}
    func capabilities(for platform: PlatformID) -> ChannelCapabilities? { ChannelRegistry.standard.adapter(for: platform)?.capabilities }
    func execute(request: ChannelRequest, execution: ChannelExecutionID, command: ChannelCommand,
                 onEvent: @escaping @MainActor @Sendable (ChannelEvent) -> Void) async throws -> ChannelOutcome {
        let platform = execution.platform
        platforms.append(platform); requests.append(request)
        callbacks.append(onEvent); executions.append(execution)
        if pause { try await Task.sleep(for: .seconds(10)) }
        while pausePlatform == platform { try await Task.sleep(for: .milliseconds(1)) }
        bodies.append(request.body); assetSnapshots.append(request.assets)
        if platform == throwPlatform { throw NSError(domain: "test", code: 1) }
        if platform == verificationFailure {
            return .failed(.init(code: .verificationFailed, stage: .verifyingContent, detail: "verification failed", recovery: .inspectionRequired))
        }
        switch statuses[platform] ?? "draftReady" {
        case "draftReady": return .readyForReview(message: "test")
        case "needLogin": return .waitingForUser(.init(code: .loginRequired, stage: .checkingLogin, detail: "login", recovery: .loginRequired))
        default: return .failed(.init(code: .executionFailed, stage: .openingEditor, detail: "failed", recovery: .retryAllowed))
        }
    }
}
