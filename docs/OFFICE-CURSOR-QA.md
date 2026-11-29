# Office Cursor integration evidence

This record belongs to the in-progress Office Cursor migration. The public PPT Cursor build 55 does not offer the Word interface yet.

## Shared foundation and Word native adapter — 2026-11-29

The existing Swift API predictor now delegates provider transport to `StructuredModelClient`. PPT context/schema/output validation remain in the PPT adapter. A Word adapter supplies bounded paragraph context, its own schema and strict target/before-text validation. Local document paths and the full Word body are excluded from model context. The shared `OfficeHost` / `OfficeDocument` types distinguish local PPTX and DOCX identities.

The new Word bridge uses the installed Microsoft Word scripting dictionary. Read-only operations share the existing 30-second deadline; writes do not inherit that kill timer. The current write operation is one native paragraph text change per acceptance. It preserves the paragraph mark and limits mutation to the changed text span, including surrogate-pair boundary handling. It rejects protected/tracked-change documents and paragraphs containing tables, fields or inline objects until dedicated support is implemented. These are current migration limits, not completion of the combined product.

A disposable copy of the public four-paragraph `Examples/Word-Demo.docx` was opened with the native UI. The compiled `word-inspect` adapter captured current selection, native paragraph positions, nearby context and full local baseline. A scripted proposal changed the title from “Office Cursor — Word collaboration” to “Office Cursor — collaborative writing”. Native readback confirmed the exact new body and all other paragraphs unchanged; Word's visible UI showed the change. Resubmitting the original baseline was rejected as stale without another write.

The cursor was then moved to the Chinese/emoji paragraph. A second scripted proposal replaced 🌱 with 🌲, exercising a UTF-16 surrogate pair with a shared high surrogate. Readback confirmed the exact intended replacement, unchanged Chinese text and preservation of all other paragraphs. No model request or new credential access was used for these native adapter tests. The results are under `/tmp/office-cursor-live-review/word-foundation` and are not evidence of an integrated Word preview/acceptance UI or real-model collaboration yet.

`Scripts/test-word-core.sh` covers host scope, context privacy, unsupported/changed targets, before-text matching, control-character rejection, OpenAI and Aliyun structured requests and cancelled requests. The original PPT API request/image-order/error suite also passes after transport extraction. Full regression and combined-app live tests remain required before release.

The complete offline regression suite passed after adding the Word adapter and extracting shared transport. Additional host-URL and UTF-16 length bounds were checked by the focused Word suite afterward. The combined UI, real-model Word acceptance and idle/activation behavior are still implementation work, not verified product capabilities.

## Combined window and native Word acceptance

An isolated copy of the packaged Office Cursor app used the existing Codex CLI login on the public Word fixture. In Word mode the control window displayed both “We helps teams write clear documents.” and the proposed “We help teams write clear documents.” Clicking Accept changed the sentence in Word. Its other three paragraphs, including the Chinese and emoji text, remained equal. The request cleared and the window entered the next read automatically. The tester saved the public fixture. This run covers one real-model Word acceptance. Longer sessions and Word formatting and image support still need verification or implementation.

Four consecutive explicit revisions in the same running app produced visible Word edits. During a fifth request the active Word window switched away from the public fixture. Build 56 sent context from the newly active document and produced an empty proposal. No write occurred. The build 56 release was withdrawn. Build 57 binds the target filename before submission, checks the active file before capture and verifies the captured document identity at the model boundary. An offline provider test switches between identically named files in different directories and asserts zero outbound requests for the mismatch.


## Editor activation and idle behavior, build 59

A separately signed copy of the production macOS app ran with clean preferences, the returning-user menu bar startup path and no saved API connection. Word and PowerPoint were already open. Opening a disposable public DOCX selected Word in 68.42 ms. Returning to the verified public PPTX selected PowerPoint in 49.51 ms. Each measurement ran from the launch request to receipt of the controller’s selected-mode message. These are two warm activation samples. They exclude cold Office startup, document loading, model inference and physical display latency.

After startup settled, a six-second macOS process sample recorded 0.307 ms of combined user/system CPU for the controller, three interrupt wakeups, one package-idle wakeup and 77.3 MiB resident at the end. No controller child process was present at the sample point. This isolated controller did not run an editing session during the idle sample.

The worker regression runs the production watch loop in a separate Python process with a fixture reader. It checks that retry-file activity while hidden causes no reader or model calls, a foreground signal wakes the reader and stop wakes the sleeping worker without reading. The preview regression checks that hiding stops its 200 ms timer, a real session-directory change delivers commands and foreground sampling resumes. These component checks do not measure total CPU of Microsoft Office.

### Five Word acceptances and switching files

The packaged build 59 test instance used the existing Codex CLI login and a disposable copy of `Examples/Word-Demo.docx`. In a single running control window, five explicit instructions changed the first paragraph through “Office Cursor — Team review”, “Team review”, “协作审阅”, “协作审阅指南” and “Collaborative review guide”. For each transition the displayed before/after pair matched and the tester clicked Accept. Each write completed and the next reading/prediction phase began automatically. The fifth follow-up was paused. Saving the public copy in Microsoft Word and parsing its DOCX confirmed the final title and exact preservation of the other three paragraphs, including the emoji. The application log recorded five native write phases.

With the first file still bound, a second public DOCX was opened in Word. Submitting a request returned the document-changed message in the control window. The second file remained byte-identical to the original fixture. Explicitly selecting the new document updated the displayed filename and preserved the typed instruction. The offline transport test separately asserts zero model calls for mismatched paths, including two files with the same name. The live switch test exercised the rejection before the prediction phase.
