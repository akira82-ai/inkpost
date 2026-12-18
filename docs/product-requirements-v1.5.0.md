# Inkpost 产品需求与验收细节

| 版本 | 日期 | 本次变更 |
|---|---|---|
| v1.0.0 | 2026-12-08 | 纳入项目文档版本管理，沿用现有内容。 |
| v1.1.0 | 2026-12-11 | 增加空稿直达渠道（#84）。 |
| v1.2.0 | 2026-12-11 | 增加已确认的 AI 扩写与润色流程（#85）。 |
| v1.3.0 | 2026-12-11 | 增加 #85 写作偏好学习的触发时机和规则。 |
| v1.4.0 | 2026-12-11 | 增加 #85 已确认的原位审稿设计。 |
| v1.4.1 | 2026-12-11 | 记录写作偏好学习的实现与待验收项。 |
| v1.5.0 | 2026-12-18 | 增加微信朋友圈素材手动交接（#87）。 |

本文集中记录产品行为及其实现验收要求，不作为项目协作规范。用户确认的新需求更新本文；历史实现或旧文档不能限制新需求。

## 状态说明

- 本次确认的窗口需求：常驻菜单栏、Dock 不显示图标、点击菜单栏在当前桌面唤醒同一发布窗口且不切换桌面；唤醒时置前，切换其他 App 后正常排序。
- #45 已完成代码适配：打包声明 `LSUIElement`，启动使用 `.accessory`；各入口统一唤醒场景主窗口，使用 `.moveToActiveSpace` 和普通窗口层级。构建、自动测试与原生现场验证分别记录在开发参考中，不以配置值代替跨桌面验收。
- 下文其余条目从原 AGENTS.md 迁入，保留已有需求与验收细节；迁移不表示本轮重新验证了实现。

## AI 扩写与润色正文（#85）

状态：主流程和原位审稿设计已确认。基础流程和原位审稿已接入正式应用，原生交互与真实检索待现场验收。

1. 在正文中主动点击「AI 扩写」。有选区时只处理所选文字，全文仅供理解上下文；没有选区时处理整篇。
2. 先确认检索方向，再搜索并选择材料。材料显示来源及可核对程度；只使用用户选定的材料，不编造作者经历、实测或引用。
3. 生成可编辑的扩写稿。用户可直接采用，也可用当前编辑后的扩写稿继续润色。润色保留原意、立场与语气。
4. 润色稿可编辑，可对照原文或返回扩写稿。确认采用后才更新正文；采用选区结果时保留选区外的文字。
5. 取消或失败保留原正文；润色失败可返回扩写稿。原稿已变化时阻止旧结果覆盖，采用后可撤销。

### 原位审稿

状态：已确认。以[原位审稿原型](../prototypes/inkpost-writing-inline-review-v1.0.0.html)为界面参考。

1. 检索方向与选材保留在紧凑面板。扩写或润色完成后，在正文原位显示试稿，新增文字用淡墨绿标记；未改动的文字保持原样。
2. 点击一处改动可对照原文、保留改动或还原原文。互相依赖的改动合并审阅；还原一处不影响无关改动。
3. 只有使用外部材料的改动提供依据入口；明确区分搜索摘要和已读取原文。
4. 点击「替换全文」或「替换选区」才统一写回。取消保留原稿，替换后可撤销。

### 从最终提交稿学习写作偏好

状态：自动分析、按独立稿件累计、查看、撤回和停用已接入。显式指定偏好及真实服务端到端验收待完成。

1. 用户采用 AI 结果并替换全文时，保存实际写入正文的版本作为对比基线。
2. 用户点击「开始填写」且校验通过时，用本次分发的正文快照和基线进行差异分析。分析与填写并行，失败不阻塞填写；无需等正式发布或用户额外确认。
3. 在最近 5～10 篇独立稿件中找共性，同类改法至少出现于 3 篇才自动加入个人偏好。同一稿重试或发多个渠道只算一次。跳过事实修正、错别字和渠道限字等改动；用户明确指定的偏好可以立即记录。
4. 保持基础提示词不变，个人偏好可查看、删除或撤回，更新仅用于后续新发起的扩写和润色，不改动本轮正文。

## 空稿直达渠道（#84）

- 标题和正文仅含空白且没有图片时，主按钮显示「直达渠道」。未选渠道时提示先选择渠道。
- 在当前 ego Space 为每个所选渠道打开发布入口，聚焦第一个成功打开的页面，并把控制权交还用户。渠道打开失败时报告对应渠道，已打开的页面可以继续使用。
- 直达不填写、不发布、不创建填写任务或历史。只填标题或只加图片时仍显示「开始填写」，沿用正文必填校验。

## 内容、执行与数据要求

### 发布窗口（#64）

- 窗口默认宽 465 pt，原生标题栏显示「InkPost 墨驿」，与内容外壳共用系统窗口底色。窗口外缘由 macOS 绘制，内面板圆角 17 pt、外间距 8 pt。标题栏下方无分隔线。
- 「投递到」左侧标签高 24 pt，按可用宽度换行，右上角固定 30 × 30 pt 的「＋」。浮层宽 210 pt、右对齐、距按钮下缘 5 pt，每项高 30 pt。全部已注册渠道均可连续勾选或取消，标签即时同步。点外部或按 Esc 收起。
- 单行主题高 30 pt。无边框正文高 217 pt，字号 13 pt、行高 23 pt，打开窗口时默认聚焦正文。六张 29 × 28 pt 缩略图与 11 pt 字数底边对齐，图片通过粘贴或拖入添加。
- 底栏依次为正文编辑、内容生成、清空三组。辅助图标 15 pt，按钮 25 × 26 pt，悬停或聚焦立即显示提示。清空前确认。右侧主按钮高 28 pt，按填写状态展示操作。
- 渠道执行中保留名称与状态。可重试的渠道标签常显重试箭头，点击标签重试。重试中显示进度图标，成功后显示勾，需登录等可处理状态可前往对应页面。

### 正文编辑框自动换行（#54）

- 正文按编辑框实际可用宽度视觉折行，中文、英文、长链接及无空格连续文本不横向溢出；布局宽度变化后重新折行。
- 视觉折行不插入换行符，不改变原文、复制结果或适配器输入；用户手工换行和空行保持原样。本项不改变主窗口不可调整大小的既有约定。

### 全局快捷键显示／隐藏（#37）

- 默认 `⌘＋'`（单引号），在设置的「全局快捷键」中录入其他组合键，清除即停用；修改和停用跨启动保存。仅应用运行时有效，不另行增加常驻辅助进程。
- 快捷键切换同一主窗口的显示／隐藏：窗口在当前桌面且处于前台时收起；窗口隐藏、最小化、被其他应用遮挡或位于其他桌面时唤醒到当前桌面。沿用普通窗口层级，不清空内容、不新建窗口或任务。执行中、等待登录和结束时保持对应状态。菜单栏与其他显式唤醒入口仍按各自既有规则工作。
- 编辑状态从后台唤醒后正文获得焦点；窗口已在前台时保持当前编辑焦点和光标位置，非编辑状态不强制聚焦正文。
- 系统占用或注册失败明确提示，保留所选组合键并允许更换或重试；不能将保存成功当作注册成功，也不承诺识别所有占用快捷键的应用。录入期间临时解绑，结束录入后恢复注册。
- 只注册指定组合键，不要求辅助功能或输入监控权限；正式签名原生验证及未覆盖场景记录在开发参考中。

### 在线更新（#49）

- 默认每天自动检查一次，仅显示标题栏轻量提醒，不主动下载或激活窗口。设置提供自动检查开关、当前版本及手动检查入口。
- 标题栏仅保留更新提示，按原型使用绿色圆点、文字和细边框圆角；下载中显示百分比，无提示时不保留额外占位。设置入口移至菜单栏图标右键菜单（#67）。
- 用户查看版本说明后点击「下载并更新」才下载；展示真实下载与准备进度，下载可取消，收起面板不取消下载。
- 校验与准备完成后等待「重启并使用新版」。由独立辅助进程在旧进程退出后安装并启动新版；不能把下载完成显示为更新成功。
- 点击重启时先关闭软件更新模态面板，确认关闭后才向更新框架交接；交接前再次检查任务和稿件。等待旧进程退出时提供明确说明和可用的重试退出入口，不将不可执行的按钮显示为可操作（#66）。
- 正在填写、待登录、交还浏览器、未交接结果或非空标题／正文／图片均阻止更新启动与安装重启。下载后新增内容也必须阻止重启；安装等待期间的退出同样受保护，不清空稿件或配置。
- 使用签名更新清单和签名更新包，验证通过才进入安装。检查、下载或验证失败须明确反馈，不伪报成功；版本比较、辅助安装及重启复用 Sparkle。
- 本地实现与隔离升级验收已完成；正式线上入口须发布含匹配 appcast.xml、签名 ZIP 的 Release 后生效。当前 Inkpost 签名为本地自签名，尚不具备 Apple Developer ID 公证分发资质。

### 发布与素材

- Product content is plain text, supporting line breaks and emoji. When creating the shared task snapshot, trim whitespace and newlines from the outer edges of the entire title and body before passing them to channel adapters (#51). Do not trim individual lines or change internal spaces, tabs, line breaks, blank lines or characters. Preserve the editor's original draft. All channels and login recovery use the same trimmed snapshot; whitespace-only body blocks task creation, and whitespace-only title becomes empty. This supersedes the previous no-trim requirement. Do not render Markdown, generate HTML, use rich-text formatting, or add other content processing features. Local fixtures use plain-text controls as well.

- Inkpost is a menu-bar macOS application with no Dock icon. Clicking the menu-bar icon shows and activates the same publishing window on the user's current desktop without switching desktops. The publishing window uses normal window ordering: bring it forward on explicit invocation, then let other apps cover it normally. Do not use permanent floating levels or repeated activation to keep it in front.
- `Sources/PublishKit/Services/`: configuration and external execution. Reuse EgoBridge, EgoLiteEngine and PostStore. All channel workflows are deterministic; do not add model clients, API keys, model configuration or model-driven tool execution.
- Production dispatch passes a structured `ChannelRequest` to `DispatchServicing.execute`; never parse content or file paths from a goal prompt. Inject `DispatchServicing` to verify coordination without a browser or API key.
- The main dispatch flow MUST pass the complete `ChannelRequest` to every selected channel adapter: title, full body, HTML and the complete image/asset list. Preserve all supplied fields, including fields a channel does not use; never omit, clear, truncate or merge them based on the destination channel. User-omitted fields remain empty rather than being fabricated.
- Each channel adapter alone decides which supplied fields to use, ignore or transform for its platform, and owns the corresponding channel-specific verification. A channel ignoring a field does not authorize the main dispatch flow to remove it. Keep channel rules and channel-specific instructions out of the controller and main dispatch algorithm.
- 所有适配器每次执行填写（新任务、重试、继续）时，均先清空目标编辑器原有标题（如有）、正文与全部附件；确认清空成功后重置本次填写检查点，再完整填写当前任务快照。清空失败则停止，不追加、不误报成功；不清理其他页面、账号或网站的全局存储。
- `Services/Channels/` contains independent `ChannelAdapter` implementations registered through a task-scoped `ChannelRegistry`. Adapters own channel rules, input validation, platform instructions, execution steps, verification and channel recovery state. The dispatch service owns adapter invocation, task/session management, Space/Page allocation, command and snapshot validation, recovery coordination and common error conversion; it must not implement channel-specific steps.
- `ChannelContract.swift` defines fixed commands (`prepare`, `resumeAfterUser`), stage/event codes, terminal outcomes (`readyForReview`, `waitingForUser`, `failed`) and structured failures (code, stage, detail, recovery, diagnostic ID). Branch on codes/recovery only, never presentation text or model prose. UI labels belong in Views.
- Public-layer validation covers request structure, asset validity, task identity and command legality. Channel requirements belong to adapters: whether a title is mandatory, whether image-only content is accepted, supported body formats, channel image limits. The main flow may read adapter-declared capabilities to show guidance, but must not infer that `usesTitle` means a title is mandatory or impose a nonempty-body rule on every adapter; the product editor independently requires non-whitespace body and at least one channel. An adapter validates its own requirements before browser writes and returns a structured outcome when they are unmet. Do not use `PlatformRules` to centralize channel policies.
- A channel-specific validation, login or execution failure must not prevent other selected channels from being processed. Preserve the complete request and the failed channel's outcome for user action; task-wide cancellation or a shared task failure may stop the task.
- Adapters verify their complete channel-specific content transformation before returning `readyForReview`; the coordinator must not independently call a second verification API. A channel may ignore or transform a field according to its documented rules, but must not silently truncate content or discard excess images to report success.
- Every invocation carries task/platform/attempt identity. Reject stale events and results, duplicate prepare and changed-snapshot resume. Recovery reuses the original request, adapter and Page; new tasks use fresh sessions.
- Propagate `CancellationError` through adapters and the browser process executor; stop later tools/channels and retain content. A browser operation may have completed before cancellation; do not equate cancellation with rollback. Unknown write results require user inspection, never blind automatic retry.
- Native text paste and PNG paste share an exclusive clipboard lease. Inkpost writes the payload together with `org.nspasteboard.TransientType`, then ego Lite sends `Meta+V` without rewriting the clipboard. Restore saved items and representations only while Inkpost still owns the change count; preserve newer user copies. Supporting history apps (including echo) ignore the temporary payload; this marker does not prevent a user from seeing/pasting it during the temporary occupation, nor force unsupported history apps to ignore it.

## Main window implementation

### 窗口唤起动效（#53）

- #64 发布窗口采用 180 ms 入场动效，向下移动 4 pt 并从 50% 淡入至 100%。开启减少动态效果时直接显示。
- 菜单栏和快捷键复用同一个窗口定位入口。已在前台时不重新定位或播放动效，切换应用或关闭窗口时中止动效。

- 墨驿在当前用户下仅允许一个应用进程实例，涵盖正常打开、直接执行和不同路径副本。重复启动唤起已有主窗口，不清空内容、修改渠道或重新启动任务；并发启动同样互斥。异常退出后可重新启动；已有实例无法响应时明确提示，不强杀旧实例或启动第二套发布界面。短暂的启动检查不创建编辑状态、任务或菜单栏图标。
- Inkpost has one ordinary NSWindow at normal level using the former compact layout. No compact/full publishing mode or second editor. The former workspace is Settings only; do not add configuration capabilities during this migration.
- Use the native titlebar with title 墨驿, visible standard close/minimize buttons and a disabled gray zoom button; no resizing or fullscreen. Close and minimize both hide the main window without quitting, cancelling, or minimizing to Dock. The right gear opens Settings.
- Clicking the menu-bar icon shows or brings forward the same main window, including when it is covered by another app or belongs to another desktop; visibility alone must never make a click hide it. Explicit opening brings the window to the current desktop without switching desktops, activates once and focuses the body. Switching apps leaves it visible behind other apps, without raising Settings. Do not provide a Dock entry or depend on Dock reopen for access.
- Hide automatically once only after valid Start Filling begins execution. Progress, completion, failure, cancellation, login waiting, focus loss and Escape must not change visibility.
- Main window and Settings share one DispatchController/DispatchModel. Task operations share the same model; the main window shows concise results and one navigation action, without execution logs or raw errors. NativeMenuBar owns status copy and fixed-size image animation; animation ticks never write title or item length. Window lifecycle remains in Views.

- Product workflow ends at awaitingConfirm (已填好); no product UI for published or receipt tracking. On successful workspace handoff, archive the content, images and Space identity in session history, then reset the editor while retaining channel selection. Failed navigation and login-waiting tasks must retain content. Ended tasks with problems also archive/reset only after successful ego application activation. Internal fixture CLI may retain receipt checks.
- PNG encoding belongs exclusively to AssetService during task preparation, before any adapter/browser execution. DispatchService retains one complete prepared batch per task and passes its source-to-PNG mapping through ChannelExecutionContext while preserving the original ChannelRequest. Adapters upload only those PNG files; adapter-side or clipboard-side format conversion, repair, and fallback to originals are forbidden. Resume reuses the same batch; release it only after no invocation can use it. Reject unsupported animated/multiframe assets explicitly, never silently flatten them.
- Assets use AssetService for validation and byte-based SHA-256 deduplication. The editor's current six-image selection limit is a product-level constraint, independent of each channel's supported image count. Pass every selected image to each selected adapter; the adapter reports any channel-specific excess rather than silently selecting a subset. Temporary assets are not durable drafts.
- Image sorting drops insert the source immediately before the target, with an insertion marker at the target's leading edge. Dropping onto itself, cancelling or rejecting a drag preserves content and order; ending the drag clears its visual state. Sorting is disabled outside the pending editor phase. Display, model and complete channel requests use the same ordered assets; external image import is separate from internal sorting.
- DispatchService reuses the current ego Space and creates a new labeled Page per channel. It never creates, names, groups or switches Spaces. Space IDs are internal SDK context only; handoff and user-confirmed resume preserve the channel Pages.
- Inspect is read-only; evaluate remains internal for trusted channel implementations and fixture/tools. Do not claim browser writes are an enforceable no-publish sandbox.

## 渠道验收

- A channel's minimum acceptance coverage includes complete request delivery (including unused fields), channel-specific input validation, verified success, login/user-action waiting, structured failure and recovery classification, unchanged-snapshot resume, cancellation and rejection of stale events/results. Reuse common contract tests where possible; verify channel-specific behavior through the real adapter, not only a fake coordinator service. Browser smoke tests must stop before publication on real platforms.

## Implementation alignment

- The editor validates only product input (non-whitespace body and selected channels); DispatchService preserves the complete request and prepares task PNGs. Channel validation runs within each adapter before browser writes; a channel failure does not stop others.

## 渠道行为与约束

- Zhihu verifies logical Draft editor blocks joined by line breaks, preserving spaces and empty paragraphs; visual innerText adds extra newlines and must not drive content equality. Its task-scoped image checkpoints retain remote origin/path identities in order (without signed query strings); changed attachments or uncertain paste results require inspection. Title requirements are independent from article classification. Never invent platform length limits; honor exposed constraints and verify actual title acceptance.

知乎输入约束：标题可空，有则填写，少于 45 字（最多 44）；正文必填，包含换行和 emoji少于 1900 字（最多 1899）；图片可空。按 Swift String.count 的用户可见字符计数，中文一个字计一个字符；超限明确报错，不截断、不生成标题。

## X channel

- X uses a deterministic compose adapter without LLM configuration. Read [X adapter maintenance](../Sources/PublishKit/Services/Channels/XChannelAdapter.md) before changing it. Optional title is prepended to the first line; composed plain text is limited to 1899 user-visible characters by product decision, with at most four pasted images. Verify actual editor acceptance and stop before Post.
- 直接打开 X 的 `/compose/post` 撰写页，定位弹窗内的富文本编辑器。清理旧内容并确认焦点后原生粘贴，再核对文字、图片数量与顺序及发帖按钮可用状态。最终由用户手工发布。
- Dispatch passes the title and body from the shared task snapshot after the common edge trim, preserving explicit HTML and ordered source assets in ChannelRequest. Dispatch does not generate HTML. Task-prepared PNG mappings stay separate from the request.

## Deterministic channel execution

- LLM clients, tool-use loops and model configuration have been removed. Dispatch contracts carry content and execution identity only.
- Zhihu, Jike, X and the local fixture use deterministic workflows. Read `Sources/PublishKit/Services/Channels/JikeChannelAdapter.md` before changing Jike; keep its inline composer, exact text verification and ordered attachment recovery within its adapter.

## Weibo channel

- Weibo opens the Quick Publish panel from the homepage “发微博” button, waits for automatic focus, and uses panel-scoped native body/PNG paste and ordered remote attachment checkpoints. Read [Weibo adapter maintenance](../Sources/PublishKit/Services/Channels/WeiboChannelAdapter.md) before changing it. A nonempty title is prepended to the body with one newline, preserving both fields exactly; an empty title adds no newline. Explicit HTML is unused and the original request remains intact. Preserve existing page drafts; do not enter long-article mode or click Send.

## Juejin pins channel

- Read [Juejin adapter maintenance](../Sources/PublishKit/Services/Channels/JuejinChannelAdapter.md) before changing it. Ordinary pins only; title is optionally prepended with one newline, composed text at most 1000 UTF-16 units. Every execution clears old body/attachments and link cards before filling the complete task snapshot. Preserve the received task input after the common edge trim; the website itself trims edge whitespace on submission. Attachments are staged locally and uploaded only by the user’s final Publish action; verify all staged images without claiming remote upload.

## 异常结果展示与导航（#47，历史方案）

以下记录 0.15.0 的方案；渠道入口、登录恢复和最终导航以 #48 的最新规则为准。

- 主窗口任务结果区只保留一个前往按钮和静态结果说明，不展示执行日志、原始技术报错、渠道重试按钮、重复渠道卡片或修改未完成内容入口。执行中的停止填写能力保留。
- 有异常时按钮为「前往处理」，说明如「4 个已填好 · 微博需处理」；多个异常列出名称，全部需处理时汇总数量。全部已填好时保留「已完成，前往发布」，最终发布仍由用户手工操作。
- 前往处理优先定位本任务按任务顺序第一个未完成渠道的原 Page；其他渠道在同一个 ego 工作区切换。导航不重新填写、不新建渠道页面、不修改真实渠道结果，不清空未完成稿。
- 原 Page 不可用时给出短提示，同一个按钮改为「打开工作区」；打开失败保留内容和入口，不静默跳首页。执行或交还中不并发开启导航、恢复、重置或编辑未完成任务。
- 日志仍保留在内部诊断数据中，移除界面展示不等于吞掉执行错误。恢复自动填写的后续交互不在本项重新设计。

## 渠道状态与填写交接（#48）

- 采用 `prototypes/inkpost-completion-handoff.html` 已确认方案。渠道标签内用无背景线性图标显示填写中、填写成功、需登录、其他问题；图标具有文字提示与无障碍说明。编辑时标签选择渠道，任务中冻结选择，登录/问题图标独立点击打开该任务对应的原渠道 Page。
- 有待登录渠道时主按钮「我已登录，继续」。点击后只恢复登录等待渠道，复用原输入快照、任务、Space 和 Page；已填好渠道不重复执行。普通异常不自动重试，也不把超时推断为未登录。可跳过剩余待登录渠道转为手工处理。
- 等待登录是过程状态，不发最终完成通知、不完成 Space。其他渠道继续本轮填写；若执行中点击登录/问题图标，导航请求先排队，待本轮其他渠道停止自动操作后才打开目标 Page 并交还整个 Space，避免用户与 Agent 同时操作。
- 全部填好：主按钮「已填写，需要你手工发布」；存在其他问题、跳过或取消：主按钮「去查看」。自动流程结束后通过 SDK 结束自动操作并保留全部页面、交还控制权；仅表示填写结束，不表示内容已发布。控制权交还失败必须明确提示，不能伪报成功。
- 最终主按钮只激活 ego 应用，不查找或切换指定 Space，成功后归档并清空标题、正文、图片，保留渠道选择；激活失败保留内容与重试入口。用户中途切换 Space 后自行切回。渠道图标仅定位渠道页面，不重置、不改变渠道结果；通知只激活 ego，不清空其他任务。
- 自动填写已结束且最终激活 ego 失败时，在报错后同排显示轻量文字按钮「我已处理，忽略」。点击无需二次确认，不再访问 ego，直接清空标题、正文、图片及本次任务状态，保留渠道选择并恢复正文焦点；执行中、等待登录或导航进行中不可用。
- 本次填写任务完成后不可继续填写；原 Page 标签失效时，只能通过保存的唯一页面身份重新定位，无法唯一确认时明确报错，不跳其他渠道或首页。无消散动画。

## B站普通图文动态（#29）

- 入口为 `https://t.bilibili.com/`；标题选填、正文必填、图片选填。标题与正文分别先点击对应输入元素获得焦点，再粘贴并回读核对，停在发布按钮前，用户手工发布。
- 每次填写前清空 B站编辑区原有标题、正文和图片，确认清空后完整填写；继续与重试同样先清空，成功后重置图片检查点，复用原任务输入；公共分发不增加 B站专属分支。
- 平台正文须与适配器收到的任务输入一致（公共层已统一去除整段首尾空白）；若平台另行改动内容，明确要求用户检查，不静默改写或报告填写成功。具体页面规则和验收边界见 [B站适配器维护](../Sources/PublishKit/Services/Channels/BilibiliChannelAdapter.md)。

## 微信公众号贴图（#76）

- 通过公众号后台首页进入「贴图」，跟随新开的编辑器标签。标题选填，最多 20 字；正文必填，最多 1000 字。超限时提示修改。
- 使用任务准备的 PNG，通过「本地上传」选图，核对底部缩略图数量。标题和正文由用户在手工发表前检查。
- 未登录时提示用户登录后继续。已有内容、平台提示或结果不明时保留现场，交用户检查；继续时核对已有结果，避免重复写入。

## 当前空间打开渠道（#52，取代每任务新建 Space）

- 开始时锁定 ego 当前 Space，在其中为各渠道新开 Tab，不创建、命名、分组或切换 Space，不覆盖或关闭用户原有页面。执行中不跟随用户切换空间。
- Space 编号仅用于 SDK 填写、登录恢复和控制权交还，允许默认 Space 的编号 0；所有页面在结束时保留，使用 SDK 结束自动操作并交还用户，不额外管理空间名称与状态。
- 获取当前窗口使用 ego 原生脚本接口，可能需要系统自动化权限；只能唯一确认当前 Space 且窗口 ID 一致时才创建渠道 Tab，确认失败明确报错，不猜选其他空间。
- 最终按钮和通知只激活 ego，不要求指定 Space 可用。最终按钮激活成功才重置稿件；通知不清空稿件。不实现分组或消散动效。

## 单渠道重新填写（#65）

- 渠道结果只使用对勾、重试、打开手工处理三类图标；执行中转圈。具体原因通过悬停和无障碍标签解释。
- 可重试失败点击后，仅关闭本轮该渠道旧页面，再在同一 Space 新建页面，使用原任务快照从头填写。其他渠道结果和页面保持不变，一次只重试一个渠道，不自动连续重试。
- 旧页无法唯一确认、归属不明或关闭失败时停止，不创建新页；旧页已关闭但新页创建失败时保留输入并允许再次重试。重试不自动发布。
- 重试使用新的渠道适配器状态，不沿用旧图片检查点。新页面定位编辑器后先清空标题、正文及附件，回读确认清空成功，再填写原任务快照；平台自动恢复的旧草稿同样清空。清空失败、登录要求或平台限制时停止并交给用户处理。
- 登录、内容冲突、平台限制或未知写入显示打开手工处理图标。重试完成后重新汇总结果并交还控制权；最终按钮保留既有激活 ego 和重置规则。

## 菜单栏右键菜单（#67）

- 主界面移除设置入口，右键菜单依次为「打开墨驿」「设置…」「检查更新…」、分隔线、「关于墨驿」「退出墨驿」。
- 左键保持原有唤起行为；右键只展示原生菜单，不切换发布窗口。设置复用现有 Settings scene，更新复用现有面板，关于使用系统标准面板，退出走系统既有退出流程。菜单操作不重建稿件或任务。

- 右键菜单采用系统状态栏菜单托管，关闭后恢复左键原有唤起行为；更新项在打开菜单时反映实际更新阶段，忙碌时禁用重复操作，保留既定五项和分组。

## 配置界面（#70）

- 采用紧凑的侧栏设置窗口，分为「通用」「AI 辅助」「软件更新」，不单独展示渠道列表。发布编辑仍在主界面。
- 通用复用全局快捷键配置；固定窗口行为仅作简短说明。界面不出现原型说明、实现状态等开发文案。
- 侧栏底部显示 ego Lite 的真实依赖状态；未安装提供一键下载安装，未启动或连接异常提供打开并重新检测。检测不接管或修改现有浏览器 Space。
- 安装使用官方分架构 DMG，验证应用标识、发布者签名及系统评估，安装到用户 Applications，保留已有安装，不移除隔离属性、不绕过系统授权。首次引导由用户完成。
- AI 辅助支持配置 OpenAI 兼容接口基础地址、API Key 和模型，可获取模型或手动填写，并通过固定测试文字验证实际文本调用。配置使用显式保存，API Key 独立存入 macOS 钥匙串。
- 仅用户主动操作时调用 AI 服务，连接测试不发送稿件。配置变更及离开页面取消请求，旧结果不得覆盖新状态。正文「生成话题」只调用已配置的模型接口。请求期间在按钮原位置显示进度，暂时禁用按钮，结束后恢复。模型返回的标签按顺序追加到正文，可直接编辑。X 最多两个，其余最多五个。模型没有联网能力时仅建议普通话题。
- 正文非空且标题栏为空时可「生成标题」。请求期间原地显示进度。模型按 15～20 个字符为目标，最多 20 个字符。结果填入标题栏，可直接编辑。空结果、错误或等待期间编辑稿件时，保留当前输入。
- 「优化排版」用已配置的模型按内容重新分段和排列完整句段，可以把结论移到开头。解析 JSON 后写入真实换行，保留原文措辞、标点和出现次数。引文和译文保持相邻，链接、代码及话题保持完整。校验不通过或等待期间修改正文时，保留当前稿件。
- 「文字检查」按需检查标题和正文。建议显示原词、替换文字及原因，可定位、逐条替换或忽略。无待处理建议时隐藏结果区，手动修改稿件会使旧建议失效。正文工具栏可操作文字为绿色，暂不可操作时为灰色。
- 软件更新复用现有更新状态和流程；X、GitHub、飞书链接各一行，在浏览器打开。

## Bonjour 渠道（#71）

- 独立适配器实现 ChannelAdapter，通过现有注册表接入；公共分发、素材准备、剪贴板保护及窗口行为不增加渠道专属分支。
- 从 https://bonjour.bio/ 主页点击「发帖」，确认编辑器及焦点后粘贴正文和按顺序准备的 PNG。可选标题置于正文首行，非空标题后加一个换行；组合文字不超过页面的 5000 UTF-16 单位限制。
- 不自动选择分区、不点击最终发布；正文与附件回读核对后交由用户检查、选择分区并手工发布。每次执行填写（包括新任务、重试、继续）均先清空现有正文和图片，确认清空后完整填写本次任务内容；清空失败时停止。页面变化或不明确的粘贴结果报告并交由用户处理；沿用公共登录恢复、重试和取消机制。

## 发布历史（#80）

1. 设置侧栏提供「发布历史」。分发任务正式启动时记录正文、启动时间和所选渠道，重试沿用该任务记录。记录跨启动保存在本机。
2. 按本地日期依次归入今天、昨天、本周、本月、上月、本年和更早年份。周一为一周起点，组内按启动时间倒序，隐藏空组。
3. 日期左侧显示折叠箭头，分组总数靠右。今天默认展开，其余组默认收起。首次展开读取 50 条，点击「加载更多」追加 50 条，收起后保留已加载内容。
4. 条目沿圆点和细线排列。完整日期时间在左，渠道名称在右。正文默认最多两行，长正文可原位展开。首版保存并展示正文、时间和所选渠道。

### 历史正文样式（#82）

- 历史正文统一使用 12 pt 常规字重与灰色 #70766A。折叠摘要连续展示，省略号位于文字末行；展开后保留原有换行和段落。空白折叠仅用于摘要展示，保存的原文保持完整。

## X 慢网加载（#83）

- 打开 X 发帖页时导航最多等待 30 秒，页面提交后独立等待编辑器就绪最多 30 秒。按实际状态提前继续，判断不依赖界面语言。
- 页面打开失败与编辑器未就绪分别反馈，可单独重试 X；登录和其他验证页面分别引导用户处理。填写后的结果不明仍需人工检查。
- 分阶段记录耗时及写入前状态，复用现有取消和渠道恢复机制。

## 微信朋友圈素材交接（#87）

1. 选择微信朋友圈后执行任务，墨驿将正文原样复制到剪贴板，不拼接标题。混合任务在网页渠道填写和登录继续操作结束后再交接。
2. 按稿件图片顺序导出 PNG 到系统「下载」，命名为 `待发朋友圈-N.png`。覆盖墨驿导出的同名图片并自动清除旧的多余图片；无图时清除所有旧导出。未标记为墨驿导出文件的同名文件保留并提示冲突。
3. 图片准备失败不清理已有导出；交接失败时恢复上一批并提示。成功后展示复制及保存结果，可在 Finder 中查看本次图片。用户自行打开微信粘贴、选图和发布。
