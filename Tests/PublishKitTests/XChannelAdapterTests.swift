import Foundation
import AppKit
import Testing
@testable import PublishKit

@MainActor
struct XChannelAdapterTests {
    @Test func plainTextCompositionDoesNotMutateRequest() {
        let request = ChannelRequest(title: " Title ", body: " Body\n\n   #AI\t##工具\n #中文  ", html: " <p>unused</p> ")
        let original = request
        #expect(XChannelAdapter().expectedBody(for: request) == " Title \n Body\n\n   #AI\t##工具\n #中文  ")
        #expect(request == original)
    }

    @Test func compositionAndLimitsPreserveInput() throws {
        let adapter = XChannelAdapter()

        #expect(adapter.expectedBody(for: .init(title: " 标题 ", body: " 正文\n\n  尾 ")) == " 标题 \n 正文\n\n  尾 ")
        #expect(adapter.expectedBody(for: .init(title: "", body: "正文")) == "正文")
        try adapter.validate(.init(title: "", body: String(repeating: "中", count: 1899), assets: ["1","2","3","4"]))
        #expect(throws: ChannelFailure.self) { try adapter.validate(.init(title: "题", body: String(repeating: "中", count: 1898))) }
        #expect(throws: ChannelFailure.self) { try adapter.validate(.init(title: "", body: "正文", assets: ["1","2","3","4","5"])) }
        #expect(throws: ChannelFailure.self) { try adapter.validate(.init(title: "题", body: " \n")) }
        try adapter.validate(.init(title: "", body: String(repeating: "🖋️", count: 1899)))
    }

    @Test(arguments: ["retry", "retryLogin", "resetFailed", "valid", "login", "conflict", "rejected", "cancel", "navigationTimeout", "editorTimeout", "verification"])
    func realAdapterUsesNativePasteAndChecksResult(_ mode: String) async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let binary = dir.appendingPathComponent("x-stub")
        let log = dir.appendingPathComponent("log")
        let request = ChannelRequest(title: "标题", body: " 正文\n\n尾 ")
        let expected = XChannelAdapter().expectedBody(for: request)
        let source = """
        #!/usr/bin/python3
        import json,sys,pathlib
        root=pathlib.Path(__file__).parent
        script=sys.stdin.read()
        with (root/'log').open('a') as f:f.write(script+'\\n')
        path=root/'state'
        mode=\(String(reflecting: mode))
        state=json.loads(path.read_text()) if path.exists() else {'body':'old draft' if mode in ['retry','retryLogin','resetFailed'] else '','opens':0}
        result={'ok':True,'elapsedMs':1}
        if 'x:open-editor' in script:
            state['opens']+=1
        if 'x:open-compose' in script:
            result['loginRequired']=mode in ['login','retryLogin'] and state['opens']==1
        if 'x:open-editor' in script and mode=='navigationTimeout':result={'ok':False,'error':'navigation timed out'}
        if 'x:open-compose' in script and mode=='editorTimeout':result={'ok':False,'error':'readiness timed out'}
        if 'x:open-compose' in script and mode=='verification':result['verificationRequired']=True
        if 'x:clear-editor' in script and mode!='resetFailed':state['body']=''
        if 'x:paste-body' in script:state['body']=\(String(reflecting: expected))
        if 'x:read-page' in script:result['value']={'body':'other' if mode=='conflict' else state['body'],'images':[],'busy':False,'rejected':mode=='rejected','accepted':True}
        path.write_text(json.dumps(state))
        print(json.dumps(result))
        """
        try source.write(to: binary, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary.path)
        let bridge = try EgoBridge(spaceName: "x-stub", engine: EgoLiteEngine(binaryPath: binary.path))
        let adapter = XChannelAdapter()
        func execute(_ command: ChannelCommand) async throws -> ChannelOutcome {
            let context = ChannelExecutionContext(execution: .init(taskID: UUID(), platform: .x), command: command,
                bridge: bridge, onEvent: { _ in })
            return try await adapter.execute(request: request, context: context)
        }
        if mode == "cancel" {
            let task = Task { try await execute(.prepare) }; task.cancel()
            do { _ = try await task.value; Issue.record("Cancellation swallowed") } catch { #expect(error is CancellationError) }
            return
        }
        if ["navigationTimeout", "editorTimeout"].contains(mode) {
            do { _ = try await execute(.prepare); Issue.record("Timeout accepted") }
            catch {
                let failure = try #require(error as? ChannelFailure)
                #expect(failure.recovery == .retryAllowed)
                #expect(failure.detail.contains(mode == "navigationTimeout" ? "页面未能打开" : "编辑器尚未就绪"))
            }
            #expect(!(try String(contentsOf: log)).contains("x:paste-body"))
            return
        }
        if mode == "verification" {
            let outcome = try await execute(.prepare)
            #expect(outcome.failure?.recovery == .inspectionRequired)
            #expect(!(try String(contentsOf: log)).contains("x:paste-body"))
            return
        }
        if mode == "resetFailed" {
            do { _ = try await execute(.retry); Issue.record("Pasted before clearing") }
            catch { #expect((error as? ChannelFailure)?.recovery == .inspectionRequired) }
            #expect(!(try String(contentsOf: log)).contains("x:paste-body"))
            return
        }
        if ["conflict", "rejected"].contains(mode) {
            do { _ = try await execute(.prepare); Issue.record("Invalid content accepted") } catch { #expect(error is ChannelFailure) }
            #expect(!(try String(contentsOf: log)).contains("x:paste-body"))
        } else {
            var outcome = try await execute(mode.hasPrefix("retry") ? .retry : .prepare)
            if ["login", "retryLogin"].contains(mode) { #expect(outcome.failure?.code == .loginRequired); outcome = try await execute(.resumeAfterUser) }
            #expect(outcome.failure == nil)
            _ = try await execute(.resumeAfterUser)
            let scripts = try String(contentsOf: log)
            #expect(scripts.contains("waitUntil:'commit', timeout:30000"))
            #expect(!scripts.contains("有什么新鲜事？"))
            #expect(scripts.contains("blocks.map(block => block.textContent)"))
            #expect(!scripts.contains("editor.value"))
            #expect(!scripts.contains("a[href=\"/compose/post\"]"))
            #expect(!scripts.contains("点击 X 正文编辑区域"))
            #expect(scripts.contains("timeout:3000"))
            let executions = mode == "closedPanel" ? 1 : 2
            #expect(scripts.components(separatedBy: "x:clear-editor").count - 1 == (mode.hasPrefix("retry") ? 2 : 1))
            #expect(scripts.components(separatedBy: "x:paste-body").count - 1 == executions)
            for paste in scripts.components(separatedBy: "// x:paste-body").dropFirst() {
                let operation = paste.components(separatedBy: "cliLog")[0]
                #expect(!operation.contains("await page.click"))
                #expect(operation.contains("document.activeElement"))
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["INKPOST_X_LIVE"] == "1"))
    func liveXEditorContractWithoutWriting() async throws {
        let bridge = try EgoBridge(spaceName: try #require(ProcessInfo.processInfo.environment["INKPOST_X_LIVE_SPACE"]), engine: EgoLiteEngine(), pageLabel: try #require(ProcessInfo.processInfo.environment["INKPOST_X_LIVE_PAGE"]))
        let raw = try await bridge.run("""
            const value = await page.evaluate(() => {
                const editors = document.querySelectorAll('[role="dialog"] [data-testid="tweetTextarea_0"][contenteditable="true"]');
                const root = editors[0]?.closest('[role="dialog"]');
                return {uniqueEditor:editors.length === 1 && editors[0].checkVisibility(),
                    uniqueSubmit:root && [...root.querySelectorAll('[data-testid="tweetButton"]')].filter(button =>
                        button.checkVisibility() && /^(发帖|Post)$/.test(button.textContent.trim())).length === 1};
            });
            cliLog(JSON.stringify({ok:true,value}));
            """)
        struct Result: Decodable {
            struct Contract: Decodable { let uniqueEditor: Bool; let uniqueSubmit: Bool }
            let value: Contract
        }
        let contract = try JSONDecoder().decode(Result.self, from: Data(raw.utf8)).value
        #expect(contract.uniqueEditor)
        #expect(contract.uniqueSubmit)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["INKPOST_X_FULL_SMOKE"] == "1"))
    func liveCompleteAdapterStopsBeforePublication() async throws {
        let spaceID: Int = try #require(Int(ProcessInfo.processInfo.environment["INKPOST_X_VERIFY_SPACE"] ?? ""))
        let bridge = try EgoBridge(spaceName: "", engine: EgoLiteEngine(),
            pageLabel: try #require(ProcessInfo.processInfo.environment["INKPOST_X_VERIFY_PAGE"]), spaceID: spaceID)
        var assets: [String] = []
        for index in 0..<2 {
            let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            for y in 0..<16 { for x in 0..<16 {
                bitmap.setColor(NSColor(deviceRed: CGFloat(index), green: 0.4, blue: 0.8, alpha: 1), atX: x, y: y)
            } }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("x-full-smoke-\(UUID().uuidString).png")
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
            assets.append(url.path)
        }
        if let path = ProcessInfo.processInfo.environment["INKPOST_X_SMOKE_ASSET"] { assets = [path] }
        let request = ChannelRequest(title: "X 完整流程测试", body: "  保留空格\n\n仅填写，不发布。", assets: assets)
        let batch = try AssetService.preparePNGAssets(assets)
        let context = ChannelExecutionContext(execution: .init(taskID: UUID(), platform: .x), command: .prepare,
            bridge: bridge, preparedAssets: batch.assets, onEvent: { event in print("X smoke event: \(event.payload)") })
        let adapter = XChannelAdapter()
        do {
            let result = try await adapter.execute(request: request, context: context)
            #expect(result.failure == nil)
        } catch {
            Issue.record("X full flow failed at \(context.stage): \(error.localizedDescription)")
            throw error
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["INKPOST_X_VERIFY_LIVE"] == "1"))
    func liveFilledComposerReadbackWithoutWriting() async throws {
        let spaceID: Int = try #require(Int(ProcessInfo.processInfo.environment["INKPOST_X_VERIFY_SPACE"] ?? ""))
        let bridge = try EgoBridge(spaceName: "", engine: EgoLiteEngine(),
            pageLabel: try #require(ProcessInfo.processInfo.environment["INKPOST_X_VERIFY_PAGE"]), spaceID: spaceID)
        let state = try await XChannelAdapter().read(bridge)
        #expect(state.body == "test")
        #expect(state.images.count == 1)
        #expect(state.images.allSatisfy { $0.ready })
        #expect(!state.busy)
        #expect(!state.rejected)
        #expect(state.accepted)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["INKPOST_X_DOM_FIXTURE"] == "1"))
    func realDOMReadbackDistinguishesUploadsFromCharacterCounter() async throws {
        let spaceID: Int = try #require(Int(ProcessInfo.processInfo.environment["INKPOST_X_VERIFY_SPACE"] ?? ""))
        let bridge = try EgoBridge(spaceName: "", engine: EgoLiteEngine(),
            pageLabel: try #require(ProcessInfo.processInfo.environment["INKPOST_X_VERIFY_PAGE"]), spaceID: spaceID)
        let image = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg=="
        let cases: [(name: String, count: Int, progress: String, busy: Bool, disabled: Bool, rejected: Bool)] = [
            ("readyOne", 1, "", false, false, false),
            ("readyFour", 4, "", false, false, false),
            ("pendingImage", 1, "", false, true, false),
            ("pendingRemove", 1, "", false, true, false),
            ("disabledPost", 1, "", false, true, false),
            ("uploading", 1, "linear", true, true, false),
            ("attachmentSpinner", 1, "attachment", true, true, false),
            ("uploadComplete", 2, "complete", false, false, false),
            ("rejected", 1, "", false, true, true)
        ]
        for item in cases {
            let cards = (0..<item.count).map { index in
                let preview = item.name == "pendingImage" ? "" : "<img src='\(image)#\(index)'>"
                let remove = item.name == "pendingRemove" ? "" : "<button aria-label='移除媒体'>×</button>"
                return "<div role='group' aria-label='媒体'>\(preview)\(remove)</div>"
            }.joined()
            let width = item.progress == "linear" ? 35 : item.progress == "complete" ? 100 : 0
            let html = """
            <div role="dialog">
              <div data-testid="tweetTextarea_0" contenteditable="true"><div data-block="true">  test </div><div data-block="true"></div><div data-block="true">尾 </div></div>
              <div data-testid="attachments">\(cards)\(item.progress == "attachment" ? "<div role='progressbar'>Uploading</div>" : "")</div>
              <div role="progressbar" aria-valuenow="\(width)"><div data-testid="progressBar-bar" style="width:\(width)%;height:2px"></div></div>
              <div role="progressbar" aria-valuenow="1"><svg width="20" height="20"><circle r="8" cx="10" cy="10"></circle></svg></div>
              \(item.rejected ? "<div role='alert'>Upload failed</div>" : "")
              <button data-testid="tweetButton" \(item.disabled ? "disabled" : "")>发帖</button>
            </div>
            """
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("x-dom-\(UUID().uuidString).html")
            try html.write(to: url, atomically: true, encoding: .utf8)
            let raw = try await bridge.run("""
                await page.goto(\(bridge.jsStr(url.absoluteString)));
                await page.waitForFunction(() => [...document.images].every(img => img.complete && img.naturalWidth > 0), undefined, {timeout:5000});
                const value = await page.evaluate(() => {
                    // Only the fixture URL differs; run the production DOM reader unchanged.
                    const location = {origin:'https://x.com', pathname:'/compose/post'};
                    \(XChannelAdapter.readSource)
                });
                cliLog(JSON.stringify({ok:true,value}));
                """)
            struct Result: Decodable { let value: XChannelAdapter.State }
            let state = try JSONDecoder().decode(Result.self, from: Data(raw.utf8)).value
            #expect(state.body == "  test \n\n尾 ", Comment(rawValue: item.name))
            #expect(state.images.count == item.count, Comment(rawValue: item.name))
            #expect(state.images.allSatisfy { $0.ready } == !item.name.hasPrefix("pending"), Comment(rawValue: item.name))
            #expect(state.busy == item.busy, Comment(rawValue: item.name))
            #expect(state.accepted == !item.disabled, Comment(rawValue: item.name))
            #expect(state.rejected == item.rejected, Comment(rawValue: item.name))
            #expect(Set(state.images.map(\.identity)).count == item.count)
        }
    }

}

@MainActor
struct XImageTests {
    @Test(arguments: ["valid", "unknown", "timeout", "reordered", "deleted", "replaced"])
    func uploadCheckpointsPreventDuplicates(_ mode: String) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let binary = directory.appendingPathComponent("image-stub")
        let original = directory.appendingPathComponent("source.tiff")
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let sourceBytes = try #require(bitmap.tiffRepresentation)
        try sourceBytes.write(to: original)
        let source = """
        #!/usr/bin/python3
        import json,sys,pathlib
        root=pathlib.Path(__file__).parent
        script=sys.stdin.read()
        with (root/'log').open('a') as f:f.write(script+'\\n')
        path=root/'state'
        state=json.loads(path.read_text()) if path.exists() else {'body':'','images':[],'uploads':0,'reverse':False}
        mode=\(String(reflecting: mode))
        result={'ok':True,'elapsedMs':1}
        if 'x:open-editor' in script:result['loginRequired']=False
        if 'x:check-quick-publish' in script:result['present']=True
        if 'x:clear-editor' in script:state['body']='';state['images']=[];state['reverse']=False
        if 'x:paste-body' in script:state['body']='unused\\nBody'
        if 'x:paste-image' in script:
            state['uploads']+=1
            if mode=='unknown':result={'ok':False,'error':'write result unknown'}
            else:state['images'].append({'identity':str(state['uploads']), 'ready':True})
        if 'x:wait-images' in script:
            if mode=='timeout':result={'ok':False,'error':'upload timeout'}
        if 'x:read-page' in script:result['value']={'body':state['body'],'images':list(reversed(state['images'])) if state['reverse'] else state['images'],'accepted':True,'rejected':False,'busy':False}
        path.write_text(json.dumps(state))
        print(json.dumps(result))
        """
        try source.write(to: binary, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary.path)
        let bridge = try EgoBridge(spaceName: "image-stub", engine: EgoLiteEngine(binaryPath: binary.path))
        let adapter = XChannelAdapter()
        let request = ChannelRequest(title: "unused", body: "Body", html: "unused", assets: [original.path, original.path])
        let prepared = try AssetService.preparePNGAssets(request.assets)
        func run(_ command: ChannelCommand) async throws -> ChannelOutcome {
            try await adapter.execute(request: request, context: .init(execution: .init(taskID: UUID(), platform: .x), command: command, bridge: bridge, preparedAssets: prepared.assets, onEvent: { _ in }))
        }
        if ["valid", "reordered", "deleted", "replaced"].contains(mode) {
            #expect(try await run(.prepare).failure == nil)
            if ["reordered", "deleted", "replaced"].contains(mode) {
                let path = directory.appendingPathComponent("state")
                var state = try JSONSerialization.jsonObject(with: Data(contentsOf: path)) as! [String: Any]
                if mode == "reordered" { state["reverse"] = true }
                if mode == "deleted" { state["images"] = [] }
                if mode == "replaced" { state["images"] = [["identity": "replacement", "ready": true], ["identity": "2", "ready": true]] }
                try JSONSerialization.data(withJSONObject: state).write(to: path)
                #expect(try await run(.resumeAfterUser).failure == nil)
            } else { #expect(try await run(.resumeAfterUser).failure == nil) }
        } else {
            do { _ = try await run(.prepare); Issue.record("Upload failure swallowed") }
            catch { #expect(!(error is CancellationError)) }
            do { _ = try await run(.resumeAfterUser); Issue.record("Uncertain upload replayed") }
            catch {
                #expect(error is EgoBridge.BridgeError)
            }
        }
        let log = try String(contentsOf: directory.appendingPathComponent("log"))
        #expect(log.components(separatedBy: "x:paste-image").count - 1 == (["valid","reordered","deleted","replaced"].contains(mode) ? 4 : 2))
        #expect(!log.contains("page.reload"))
        #expect(try Data(contentsOf: original) == sourceBytes)
        #expect(prepared.assets.allSatisfy { $0.pngPath.hasSuffix(".png") && $0.pngPath != original.path })
    }
}
