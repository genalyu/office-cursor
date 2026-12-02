# Changelog

## Office Cursor 0.9.1

- Recognize PowerPoint compatibility objects when matching slide layers to the saved file.
- Pause or resume prediction anywhere on the quick-panel action row and see the new state immediately.
- Use the new profile-and-heart application icon.

## Office Cursor 0.9.0

- Prepare suggestions for the current PowerPoint slide or Word page while Office is in the background. Review the suggestion when you return.
- Open the same quick panel with either mouse button on the menu bar icon.
- Install verified updates from GitHub Releases in the app.

## Office Cursor preview — build 73

- Read the Word body page containing the caret using native pagination. All paragraphs on that page can inform the next suggestion, including visible fragments of cross-page paragraphs.
- Consider relevant sourced pictures during automatic prediction, using existing visual anchors and descriptions to avoid duplication. Accepted pictures retain their source and license.

## Office Cursor preview — build 72

- Launch and reopen quietly. Office Cursor follows the foreground Word or PowerPoint document and suspends the previous session when the user switches away. A single pause preference covers both editors. Unaccepted suggestions advance after 15 seconds of visible review in either editor.
- Show each editing phase as a menu bar symbol. Open the compact panel for details, local activity counts and trends, or open the sidebar workspace and settings explicitly.

## Office Cursor preview — build 71

- Word shows a nonactivating lower-left review card. Accept with Tab, continue editing to refresh the suggestion, or leave the card for 15 seconds to request another. Start or pause from the menu bar. Word keeps keyboard focus and verifies the target again before writing.

## Office Cursor preview — build 70

- When the first Commons results yield no usable picture, Word and PowerPoint now search the public-domain and CC0 index once with the same keywords. Each candidate still needs a verified source, eligible license and decodable thumbnail. Successful searches skip this extra request.

## Office Cursor preview — build 69

- Add optional launch at login for Word and PowerPoint under More options. The switch reads macOS login-item status and offers a System Settings link when approval is needed.
- Keep Office Cursor in the menu bar on later launches, including after onboarding with no model request. Remember explicit PowerPoint pauses across restarts.

## Office Cursor preview — build 68

- Review and apply Word's native Heading 1–9 and Normal paragraph styles. The preview shows the outline-level change and the target text. Acceptance checks the document, selection, text, and current style before writing, then verifies Word's result.

## Office Cursor preview — build 67

- Opening the Word controls with an empty draft now identifies the first local DOCX in the background and displays its filename. The user can submit directly after checking the target.
- If the active Word file changes during a request or before acceptance, show document selection beside the retained draft so the user can choose the new target.

## Office Cursor preview — build 66

- A saved model connection that needs Keychain access now shows an unlock action in the control window and menu. The window follows Word and PowerPoint while idle and keeps an unfinished request when authorization fails.
- Refresh the PowerPoint walkthrough title and poster with the Office Cursor name.

## Office Cursor preview — build 65

- Download up to two PowerPoint candidate thumbnails concurrently and retain the original Commons ranking. Word and PowerPoint reuse normalized public pixels when the live search returns the same file version and an eligible license.
- Remember the last API endpoint and model when switching to Codex CLI. Returning to that API pre-fills its settings and can reuse its Keychain entry.

## Office Cursor preview — build 64

- Focus the control window on the selected editor, current phase and next action. An empty request starts prediction, typing reveals submission, and a running request can be paused.
- Put suggestions and acceptance above the request field. Short Word comparisons fit their content, with scrolling retained for long paragraphs.
- Group model settings, diagnostics and optional PowerPoint inputs under More options.

## Office Cursor preview — build 63

- Use Word image search and PowerPoint editing straight from the macOS download. It includes a private Python/Pillow runtime, and both editors can still use the existing model connection.
- Preview the selected PowerPoint slide with macOS Quick Look when LibreOffice is absent. Rendering uses a disposable copy and supports hidden slides.
- Test the relocated, signed archive with an unusable host Python environment before publishing.

## Office Cursor preview — build 62

- Ask for a picture in Word and review the actual Commons image, its placement and source. Acceptance embeds the image after the selected paragraph with the source and license in its alternative text.
- The Word search shares the PowerPoint public-domain/CC0 filters. If a model query yields no eligible images, it can try one shorter query. Python 3 and Pillow are checked only when an image is requested.
- Resolve Word documents by full path and check native image anchors when guarding edits to complex paragraphs.

## Office Cursor preview — build 61

- Preview and apply left, center, right, justified or distributed alignment to one Word body paragraph. Office Cursor checks the original alignment again before accepting and verifies the result in Word.
- Formatting changes preserve the text and character formatting. Existing text-only proposals remain supported.

## Office Cursor preview — build 60

- Insert a new Word paragraph before or after a selected body paragraph. The review shows the anchor, the insertion side and the proposed text. Acceptance checks the native baseline and verifies the resulting document body.
- Fix captures in the last paragraph and in single-paragraph documents. The native reader now checks the bound file before accessing selection or text, including the post-prediction freshness check.
- New model replies identify their operation explicitly. Previously saved text-replacement proposals remain readable.

## Office Cursor preview — build 59

- When idle, the controller follows Word or PowerPoint activation. It keeps unsubmitted instructions and active work in their current editor. Word retains the selected document until the user binds a new one.
- Returning users start in the menu bar. An existing PowerPoint session preference arms foreground discovery. A saved model connection alone does not start PowerPoint inference.
- The PowerPoint worker waits for filesystem notifications in the background and the hidden preview wakes for commands. Foreground verification, writeback and checkpointing retain their existing guards.

## Office Cursor preview — build 58

- Check only the selected editor’s dependencies in the app and diagnostic CLI. The Word check verifies Microsoft Word, its native bridge, prompt, schema and model configuration without starting Python or probing LibreOffice.

## Office Cursor preview — build 57

- Bind Word requests to the document shown in the window. Switching files requires selecting the new target. Both capture and model transport verify the document identity before sending paragraph context.
- Open PowerPoint or Word mode in one macOS window. Word supports requests about the selected body paragraphs, before/after review, guarded text replacement, dismissal, and a follow-up suggestion after acceptance.
- Use the existing model connection or signed-in CLI for either editor. The app and archive now use the Office Cursor name.
- Stop the status refresh timer when the controller is paused and wait for PowerPoint activation when it is closed.

## 0.1.0 preview — build 55

- Replace unbounded startup Python probing with the same bounded resolver used by environment diagnostics: two seconds per candidate and an eight-second overall probe budget, then actionable environment failure.
- Run resolution in a native bootstrap process, display a distinct timed environment-check phase, preserve worker arguments and API settings on stdin, and exec the selected interpreter without changing the worker PID. No controller or credential access is initialized by this path.
- Clean up and reap a blocked probe when pausing, including a probe that ignores SIGTERM. Add real-process timeout, fallback, total-budget, argument/stdin, stop and failure-status regression coverage.

## 0.1.0 preview — build 54

- Use Qwen4-Max non-thinking mode only for the focused post-search image choice on the supported Aliyun API connection. General editing, no-fit fallback and correction attempts retain their existing reasoning mode; other providers/models and CLI behavior are unchanged.
- Keep strict selection validation, current-page checks and native acceptance. An invalid fast choice enters the existing bounded correction path with normal reasoning.
- Add provider-payload and correction-mode coverage. A four-call same-input live comparison averaged 3.90 s for non-thinking selection versus 5.08 s for low-effort thinking; this small sample is not a general latency guarantee. A separate normal run inserted the searched photo, preserved all existing objects and continued automatically. See `docs/PERFORMANCE.md`.

## 0.1.0 preview — build 53

- Give post-search image selection a focused three-field response schema and layout/history context without full DrawingML. Keep every candidate image, source attribution, request and dismissal context.
- Preserve the full editing fallback when no suitable image insertion is selected; reject malformed selection, unknown asset IDs and invalid positions. Keep foreground, preview and writeback validation.
- Add API/CLI protocol, abstention, stale-state and exact PPTX equivalence coverage, plus a reproducible same-pixels benchmark. Controlled selection text is 66.6–70.2% smaller; the live sample did not demonstrate a latency improvement, so no speedup is claimed.
- Record model stage, text-request bytes and image counts without logging model prompts or slide contents.

## 0.1.0 preview — build 52

- Bound both current-document and full-page reads to 30 seconds, with a one-second termination grace period for unresponsive readers. Never apply this deadline to native writes or unknown operations.
- Distinguish PowerPoint read failures from model connection errors. Provide actionable, path-redacted guidance; transient read timeouts retry and invalidate stale inference instead of masquerading as background waiting.
- Add real-process timeout/recovery tests, including a reader that ignores SIGTERM, plus worker recovery and failure-classification regressions. Reverify actual text acceptance and automatic continuation using the existing unlocked connection.

## 0.1.0 preview — build 51

- Immediately retry one proposal that fails model-output validation, retaining the original request and immutable page context. Provide fixed, category-specific correction guidance rather than replaying untrusted response contents as instructions.
- Keep service, authentication, rate-limit, renderer and filesystem failures on their existing recovery paths. A second invalid proposal returns to normal session backoff; stale pages and pause prevent repair from starting.
- Validate DrawingML before native edit analysis, including malformed XML and incomplete shape headers. Invalid suggestions never become visible or write to PowerPoint.
- Record repair count, failed-attempt time and total prediction time in the temporary metrics. Add tests for recovery, bounded retries, fault classification, stale/pause cancellation and destination preservation; reverify native arrow insertion and automatic continuation with the existing unlocked connection.

## 0.1.0 preview — build 50

- Prepare the immutable before-page preview while the model responds, then reuse it when rendering the proposed result. The renderer keeps its private session profile, joins background work before another export and falls back to full rendering if preparation fails. Existing freshness and writeback checks remain intact.
- Add local phase timings for foreground checks, other prediction work, final confirmation, native startup and display initialization. Background rendering is labelled as overlapping work, not added twice to elapsed time.
- Add deterministic overlap/fallback tests and a reproducible same-output benchmark. With a simulated 2-second model call, four local runs measured 4.23–4.66 s sequential versus 3.28–3.33 s overlapping; all preview pixels and PPTX parts matched. These are controlled samples, not a fixed provider speed guarantee.

## 0.1.0 preview — build 49

- Replace the fixed-height request field with a scrolling, plain-text multiline editor. Long instructions wrap without being clipped; Return inserts a newline and Command-Return submits. Keep undo, paste and the existing 1–2000-character validation.
- Preserve input-method composition when handling the submit shortcut, and prevent Tab from inserting literal tab characters into the request.
- Add real native-window screenshots and a reproducible 24-second screenshot walkthrough to both project READMEs. Clearly distinguish live captures, UI-only tests and edited playback from continuous recording.
- Reverify automatic image search, source attribution, actual insertion preserving five existing objects and automatic follow-up on the public process fixture without asking for credentials.

## 0.1.0 preview — build 48

- Remove the fixed initial 500 ms debounce for an explicitly submitted editing request. The worker still re-reads the foreground snapshot before prediction and retains all scope, stale-state and native writeback checks.
- Keep the initial debounce for passive prediction and the normal settle path if the slide changes between reads. Regression coverage distinguishes these three cases.
- Measure submission-to-displayed-preview on a public fixture, including initial capture and presentation of the result, separately from model and rendering durations. Report samples rather than promising a fixed end-to-end speedup.

## 0.1.0 preview — build 47

- Protect native preview/writeback and accepted-checkpoint persistence with a cross-process transaction lock. Pause first disallows new acceptance, waits off the UI thread for the protected work, then stops the session process group.
- Show “正在结束” until the worker actually exits. Retain process ownership during shutdown and queue replacement sessions so writes cannot overlap.
- Normal app quit defers termination until the active session or legacy native write finishes. Quitting cancels queued restarts.
- Add standard app/edit menus for Command-Q, paste, select-all, cut/copy and undo/redo; verified Chinese paste and safe Command-Q in an isolated app copy.
- Add real-process shutdown regressions plus a clearly labelled UI fixture for slow writes/checkpoints. The fixture never invokes a model or edits PowerPoint.

## 0.1.0 preview — build 46

- Fix a stranded session after native acceptance fails: the preview child now handles retry/dismiss after failure while continuing to prohibit commands during an active write or export.
- A failed proposal cannot be submitted twice. Selection/page baseline guards remain strict; a stale proposal is rejected before editing.
- Replace raw JXA paths and wrapper errors with actionable messages. Distinguish a known pre-write stale rejection from an uncertain write result that needs user inspection.
- Reproduced the old retry command remaining unread after a real stale-selection failure. Verified the corrected failure → retry → real model preview → accepted text edit → automatic follow-up sequence without reconnecting or re-entering a key.

## 0.1.0 preview — build 45

- Add an in-app environment check with actionable dependency results, refresh, usage-guide links and a copyable summary that omits credentials, document contents and full local paths.
- Share the launcher's Python search path, skip interpreters without Pillow and bound diagnostic probes. Check packaged resources and distinguish local installation readiness from model login/network readiness.
- Provide `--check-environment` and `--show-environment-check` without initializing the model controller or reading the Keychain. The source check script delegates to the built app when available.
- Show missing-dependency exits as “环境未就绪” instead of a generic connection error; explain how to reuse an existing key without entering it again.
- Add regression coverage for Python fallback, paths containing spaces, missing dependencies, diagnostic privacy, probe timeout and worker error classification.

## 0.1.0 preview — build 44

- Add compact, validated shape-insertion instructions for text labels, arrows, rectangles, rounded rectangles, ellipses and chevrons. The app generates editable native DrawingML, retaining the full-fragment path for designs needing other styles.
- Support shared fill, stroke, text color, typeface, size, weight, alignment and horizontal text inset; group multiple additions while preserving existing slide objects.
- Validate item counts, bounds, finite values, strings, colors and mutually exclusive operations. Package checks now compare all Python resources against their sources.
- A three-label fixture shrank from 2,626 bytes of DrawingML response to 517 bytes of compact JSON. Real qwen4-max generated the aligned labels in 4.608 s, with 2.404 s rendering; native acceptance and the next compact suggestion passed. Timings are samples, not a fixed speedup guarantee.
- Ask for shorter user-facing summaries that describe the visible change instead of coordinate lists.

## 0.1.0 preview — build 43

- Reuse an isolated LibreOffice profile within each editing session, avoiding repeated initialization for later previews. User LibreOffice profiles are never used.
- Rotate the temporary profile after export errors so a broken profile does not block every subsequent suggestion; remove it with the session on pause/exit.
- A repeatable public-fixture benchmark reduced warm full-preview time from 2.206–2.276 s with isolated exports to 1.499–1.517 s with session reuse, with identical RGBA pixels and PPTX part contents. Cold start still costs initialization.
- Verified two real accepted changes and a third preview in one qwen4-max session: render times 2.455 / 1.767 / 1.806 s. Model generation remains a separate bottleneck for DrawingML-heavy proposals.

## 0.1.0 preview — build 42

- Support direct native bold and italic changes for text with a known uniform style. Compact model edits preserve other formatting and carry unsaved styles into subsequent previews.
- Include style in the live baseline, preserve style-only suggestions during normalization, verify every written run and restore styles after a later write failure. Unknown/mixed properties remain unsupported for direct whole-range changes.
- Verified a real qwen4-max request to remove italics while retaining bold, Arial, 22 pt, color and placement, followed by another automatic suggestion without reconnecting the model.
- Add offline regression checks for inherited styles, combined edits, stale baselines, run readback failures and transactional rollback.

## 0.1.0 preview — build 41

- Keep the floating preview in the lower-left of the PowerPoint window, with acceptance controls aligned directly above it. The card follows window movement and stays inside the visible display.
- Use the complete proposed slide thumbnail instead of covering the central editing canvas. Native-session preview positioning no longer needs image-based canvas detection.
- Restore a bounded control-window content width when showing a long request or preview summary.
- Verified two explicit API text requests, native acceptance and continuation. The second used the new lower-left preview process and reused the already-unlocked connection without another authorization step.

## 0.1.0 preview — build 40

- Add an explicit editing-request field beside automatic suggestions. Requests are scoped to the captured document/page, keep the normal preview/acceptance boundary and return to automatic collaboration after acceptance.
- Move interactive Keychain reads and writes off the UI thread. Show a waiting-for-authorization state, prevent duplicate submissions, retain the previous connection on failure and avoid re-reading/re-writing a key already in memory.
- Make the control window scrollable and cap its expanded height to the visible screen, keeping the new request controls and preview reachable.
- Add temporary content-free proposal-format and phase-duration metrics, plus regression coverage for authorization waits, failed/cached connections, request forwarding, page scope and acceptance consumption.

## 0.1.0 preview — build 39

- Add compact `textEdit` proposals for text and uniform font-size changes. Local expansion preserves the original shape styling, then uses the existing preview and native equivalence checks.
- Support uniform font-size changes inherited from a template, including differently styled text runs. Keep unsaved live font-size edits in the disposable preview baseline.
- Reject conflicting operations, unsupported fields, multiline replacements and invalid sizes. Mixed-format text replacement still uses the full DrawingML path.
- Verified a real PowerPoint bridge write and saved-file round trip: changed text and size retained Arial, color, bold and italic. A test fixture's JSON response shrank from 741 to 194 bytes; this is not a measured model-latency improvement.

## 0.1.0 preview — build 38

### Editing reliability

- Prevent a native insertion's temporary PowerPoint document from restarting the active session. In-flight document observations crossing writeback are discarded; real document switches must remain stable.
- Keep predicting beyond early acceptances, recover from empty/transient failures with bounded backoff, and restore accepted unsaved objects from private bounded checkpoints.
- Treat missing optional fields and explicit nulls as the same slide content, preserving useful editing history across Swift/JXA snapshots.

### User experience

- Show actual prediction, search, render, review, writeback, waiting and failure stages, with elapsed time during work.
- Review the current proposal directly in the control window, accept/dismiss it, inspect the image source, or save a suggested copy when direct writeback is unsupported.
- Use a compact window when idle and expand only when a preview is available. Preserve provider preferences and show actionable Keychain recovery.
- Render pure geometric edits with a lightweight, explicitly labelled placement diagram.

### Automatic image assets

- Model-directed Commons search works without uploaded references or a search API key.
- Offer public-domain/CC0 candidates after bounded, host-validated downloads and raster normalization; retain provenance in picture alternative text.
- Fall back to normal editing when search is unavailable.

### Open-source project

- Chinese and English quick starts, reproducible overview/demo media, source credits, issue/PR templates, contribution/security guides and explicit quality roadmap.
- Offline checks cover API behavior, cancellation, continuous history, checkpoints, image search, fast preview, phases and document-follow races. See `docs/QA-2026-11-28.md` for live test evidence and remaining limitations.

This remains an ad-hoc-signed preview. Apple notarization and a broader PowerPoint/macOS compatibility matrix are not yet complete.
