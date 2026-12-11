# X adapter maintenance

## Input and execution

- Deterministic adapter; no model or API key. Open `https://x.com/compose/post` directly. Wait up to 30 seconds for navigation commit, then up to 30 seconds for a unique visible editable dialog editor and its visible Post control, using the rich editor identifier or the textarea placeholder; reuse an existing populated composer for the established reset flow. No homepage entry click.
- Receive all fields. Compose optional title + one newline + body. Preserve body whitespace, line breaks and emoji as plain text; HTML is unused.
- The user-specified product limit is 1899 Swift String.count characters for the entire composed text and at most four images. This is not a claim about universal X account limits. Honor visible rejection and require exactly one visible Post button (identified by its test ID or the button text 发帖/Post) to be enabled before success, without clicking it.
- Body is mandatory; title and images are optional. Reject excess before writing, never truncate or select an image subset.
- Read `[role="dialog"] [data-testid="tweetTextarea_0"][contenteditable="true"]` Draft blocks (`[data-block="true"]`) joined by one newline, preserving spaces and empty paragraphs. For a dialog textarea, match the exact placeholder and read its value. Never target the background home composer.
- Before native paste wait up to three seconds for natural editor focus. Only on focus timeout, focus the editor once and verify focus before Meta+V. Never click the editor or placeholder. Skip text clearing when already empty; existing text and attachments still follow the established reset flow. No DOM mutation.
- Paste app-managed PNG images one at a time using the shared clipboard lease and Meta+V. Wait for the exact attachment count, loaded previews and absence of actual upload progress; check Post availability only at final verification, independently from image upload. X uses blob preview URLs, so HTTPS-backed preview is not required. Count `[data-testid="attachments"] [role="group"]` cards inside the dialog, never profile pictures. Each card must contain one decoded img and one native remove button (`aria-label="移除媒体"` or `"Remove media"`); its ordered identity is the preview URL. Remove each old card via this native button, wait for the count to decrease, then clear the contenteditable editor and verify empty text/attachments. Variable filenames in aria-label are not selectors.
- Task-local ordered preview URL checkpoints detect removal/replacement/reordering. Set pending before dispatch; unknown outcomes require user inspection, never paste blindly again. Reuse the same page and original snapshot for resume; clear its composer before refilling, without reloading the page.
- Clipboard ownership and conditional restoration reuse ImageClipboardSession. Cancellation propagates. Never click Post or dismiss a populated composer.

## Verification

- 2026-11-07: real editor verified title/body/empty paragraph/leading spaces and two native PNG pastes. Same adapter resume verified no duplicate text/images; Post remained unclicked.
- Offline tests cover composition, limits, unicode, login/resume, conflicting content, rejection, cancellation and repeat-run text deduplication.
- Opt-in live test requires `INKPOST_X_LIVE=1`, `INKPOST_X_LIVE_SPACE` (an owned, existing Space name) and `INKPOST_X_LIVE_PAGE` (a managed Page with the composer already open). It only checks editor/button structure; it does not write or clear real-account drafts. Full native paste/reset checks require an explicitly authorized disposable draft and cleanup afterward; never publish.
- Live login expiration, network failure, four-image upload and concurrent clipboard modification still require fault-injection coverage. Blob preview + enabled Post is a UI readiness check, not server-side publication or durable draft proof.

- 2026-11-07: shared execution contracts no longer carry model configuration or a model-requirement capability. Browser steps and channel input rules are unchanged; offline regressions passed, with no live platform writes in this cleanup.

- PNG preparation contract (#30): AssetService prepares the complete ordered PNG batch before browser execution. Receive the unchanged original ChannelRequest and obtain final PNG upload paths through `context.uploadPaths(for:)`. Never convert formats, repair input, or fall back to original files in this adapter. DispatchService retains the same batch during login waits and resume. Clipboard writes copy validated PNG bytes unchanged.

- Raw input contract (#9): body is plain text, including whitespace, line breaks and emoji. Preserve every character without rendering or content processing. Explicit HTML remains an unused compatibility field. Task-prepared PNG mappings stay separate from the original request.

## Temporary clipboard writes (#55)

Text paste uses `ClipboardPasteService.withTextPaste(text)` to write plain text and `org.nspasteboard.TransientType` in one pasteboard item, followed by native `Meta+V`. Do not call `keyboard.paste(text)` here: that would rewrite the marked clipboard. PNG clipboard uploads share the same marker and lease. Restore only while the app owns the pasteboard change count; never overwrite a newer user copy. This remains native paste, not direct DOM editing. Channel-specific live compatibility after this change still requires verification.

- Every execution (prepare, retry, and resume) must clear the target title (when present), body, and all attachments before filling the complete current task snapshot. Verify empty fields and zero attachments first; only then reset paste/upload checkpoints. A failed clear stops before any new paste. Reuse the existing native clear implementation; never click final Publish.

- 2026-12-01: live compose dialog had zero textarea matches; placeholder existed both in home and dialog. Dialog-scoped associated editor click verified focus. Post is not nested in a form. Changes in this repair cover editor targeting/readback and submit observation; attachment selectors are unchanged and not revalidated.

- 2026-12-01 focus repair: direct compose navigation, natural focus wait, one conditional focus, and no empty-text fill. Browser paste verification recorded separately; no final publication.

- 2026-12-01 verification repair: the filled live composer contained one loaded image and an enabled Post button, but zero legacy `data-media-tile` nodes. The prior reader also classified the permanent zero-percent header bar and the character-count ring as busy. Attachment reset, waiting, final readback and reveal now share the observed attachment selector. Only attachment-region busy indicators and nonzero/incomplete linear upload progress count as upload activity. Page rejection ends upload waiting immediately; Post availability is checked separately at the end. Real DOM fixtures cover one/four images, idle counter, active upload, completed upload, disabled Post and rejection; real filled-composer verification is read-only.

- 2026-12-01 follow-up: opt-in `INKPOST_X_FULL_SMOKE=1` with `INKPOST_X_VERIFY_SPACE` and `INKPOST_X_VERIFY_PAGE` runs the complete real adapter against a dedicated fresh managed Page with generated two-image assets, logs stages, and stops before Post. Direct navigation, body paste, both uploads, attachment reveal and final exact readback passed. This does not identify a previous failure whose page and in-memory diagnostics are no longer available; failed/cancelled UI states currently share the generic “其他问题” presentation.

- 2026-12-01 PNG-processing race reproduced with the user's existing image preview in a disposable test Page: execute failed during uploadingAssets with `X 附件结构变化或存在非图片附件`, although the image appeared afterward. A DOM observer recorded card states `1 img/1 remove → no card → 0 img/1 remove → 1 img/1 remove`. A media card with no img yet (or a remove control not yet attached) is now explicitly not ready, so the existing upload wait can observe completion. Multiple images per card, video, or duplicate remove controls remain errors. Final verification still requires all images loaded and exactly one remove control per card; no success is inferred from a placeholder.

- #83: navigation and editor readiness have separate diagnostics and recoverable failures. Login routes request login; other /i/flow/ routes request inspection. Existing focus verification and write-result protections apply after readiness. Each bridge invocation retains its 120-second process guard.
