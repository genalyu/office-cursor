# Office Cursor integration evidence

This record traces the combined Office Cursor application from its first native Word adapter through the published previews. Each section identifies the version or component tested.

## Whole-page Word predictions (build 73)

With the caret at the title of a public four-paragraph document about the Topaz Solar Farm, the signed-in Codex CLI received the current page and an empty editing instruction. It proposed an image for the third paragraph. The production picture search returned a public-domain satellite image, and the Word bridge embedded it at the proposed anchor. A fresh capture found its attribution on the page. [Wikimedia Commons source](https://commons.wikimedia.org/wiki/File:Topaz_Solar_Farm,_California_Valley.jpg)

Desktop Word pagination tests cover a page with more than eight paragraphs, edits away from the caret, and a paragraph split across two physical pages. Moving the caret to another page invalidated the previous suggestion before writing. An additional two-page table fixture exposed a native offset difference in Word’s end-of-cell marks. After normalizing those marks, capture included all four cell values and the first-page header. Updating the ordinary paragraph after the table preserved the second-page sentinel. Table cells provide read-only context.

## Foreground Office workflow (build 72)

On a Mac with desktop Word and PowerPoint, `Scripts/test-office-follow.sh` opened disposable copies of the public DOCX and PPTX examples with a local model fixture. The controller produced a Word preview, invoked the slide predictor when PowerPoint came forward, then produced a new Word preview after the slide worker stopped. Switching to Finder returned the controller to standby. The setup window stayed hidden through these transitions and a Launch Services reopen. Invoking its menu action displayed the window.

`Scripts/test-word-inline.sh` also exercised an unattended Word preview, its replacement, the registered Tab handler, one native write and shortcut release. The status test resolves every phase symbol with AppKit and checks uniqueness. The activity test checks empty, daily, 7-day, 30-day and lifetime totals against local events. These checks used no provider credentials. See the [menu panel](media/source/menu-usage.png) and [General settings](media/source/workspace-general.png) for native window captures.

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


## Native Word paragraph insertion, build 60

On three disposable public DOCX fixtures, the production Word bridge inserted one paragraph before the first paragraph, between two existing paragraphs, and after the final paragraph of a single-paragraph document. The anchors used bold text and an emoji. Each test checked the entire native body immediately after writeback and parsed the saved DOCX to verify the paragraph order, original text and bold anchor. Replaying the same accepted proposal was rejected as stale in all three cases.

The final-paragraph case initially exposed a Word automation error when creating a context range at the exclusive end of the story. The adapter now returns empty trailing context at that boundary. The native final-paragraph case then passed. Offline regressions additionally exercise an empty anchor, legacy replacement data, structural control characters and rejection of a different file before reading its body.

A separately signed build 60 app used the existing Codex CLI login on a fresh copy of the public Word fixture. A request to add the exact Chinese sentence “编辑者先核对事实，再交付定稿。” after the heading produced an insertion preview with the original heading, insertion direction and new text. Clicking Accept added a native paragraph. The app continued to the next read, and Pause stopped the follow-up. After saving in Word, XML inspection confirmed the one insertion and exact preservation of the four original paragraphs. A phase-log sample measured 13.153 seconds from the start of reading to a review-ready proposal and 0.421 seconds from the write phase to the next read. These values include local bridge work. They describe one CLI request and exclude human review time.

### Final paragraph in a 25-page Word document

A generated public DOCX contained 501 paragraphs, including numbered Latin and Chinese text and emoji. Word showed page 25 of 25 when the cursor moved to the final paragraph. One attempt encountered a switch to another public fixture and the scoped reader rejected the mismatched document. After returning to the intended public file, the production Word adapter and logged-in CLI generated the requested final-paragraph replacement. The test accepted only the exact requested proposal after a fresh native capture. Reading the saved DOCX confirmed all preceding 500 paragraphs in their original order and the exact new closing paragraph.

The full local body was 72,021 UTF-8 bytes. The encoded Word context passed to the predictor was 2,635 bytes, excluding the static prompt and schema. In this single run native capture took 0.302 seconds, CLI prediction 10.099 seconds, the pre-acceptance freshness read 0.303 seconds and the verified native write 0.378 seconds. This longer-document test used the production APIs directly. The separate insertion test above exercised the actual review window.

## Word paragraph alignment — build 61

On a disposable copy of the public Word fixture, the production native bridge applied center, right, justified, distributed and left alignment in succession to one paragraph. After each acceptance the tester saved the file in Microsoft Word and inspected the DOCX. The paragraph alignment matched the request, every character retained its original bold or italic formatting (including Chinese and an emoji), and all neighboring paragraph texts and alignments matched the original. Replaying each prior proposal was rejected. This test used explicit proposals.

A separate packaged UI run used the existing Codex CLI login and a fresh public Word fixture. Asking in Chinese to center the title produced a review labeled “左对齐 → 居中对齐” with the original title. Clicking Accept showed the writing state, then the next read and prediction started automatically. The session was paused. Independent native readback confirmed centered alignment and all four paragraph texts equal to the source. No new API key was entered.

## Word image search and native acceptance — build 62

On a fresh public DOCX, the packaged app used the existing Codex CLI login. The tester requested a photo of Topaz Solar Farm without supplying an image. The model requested “Topaz Solar Farm panels”. The control window showed the search query, a Commons public-domain image, the anchor title and a source button. Clicking Accept embedded the image after the title and automatically started another prediction. The session was paused and Word saved the file. Inspection of the DOCX confirmed one embedded 777,313-byte PNG, four unchanged original paragraph texts and the Commons title, license and source in the picture description.

The controller reported reading, predicting, searching, reviewing, writing and next prediction. During development an overly specific model query returned no eligible image. Build 62 asks the model for a shorter subject query when this happens, up to one retry. The successful run used its first query.

`python3 Scripts/test-word-picture-native.py` opens disposable public fixtures in desktop Word. It verifies a picture after a non-final paragraph and at the end of a single-paragraph document, source metadata, exact paragraph count and text, preservation of bold Unicode and right alignment, and rejection of a stale replay. The live probe exposed two Word behaviors: an inline picture can be absent from the range's inline-shape collection, and splitting a final paragraph using a default paragraph mark can change its formatting. The bridge checks document-level image anchors and preserves the final paragraph mark's formatting during staging.

Testing with additional open Word documents found that closing a background staging window could cause Word to activate another file after the target write had already succeeded. The adapter now records verified readback before cleanup and closes its own staging window in the foreground when the target is still active. The native regression recaptures the target after cleanup and checks that it matches the verified result.

The Hubble query also exposed a Wikimedia response change. The shared downloader accepts thumbnails on the exact official `thumb.wikimedia.org` host as well as `upload.wikimedia.org`, and still requires a Commons source page. Word searches titles first, then full text if necessary, so a request for a telescope prioritizes a photo of the telescope itself.

The final packaged UI was exercised on another public DOCX with several Word windows open. A deliberately unmatched first query produced no eligible pictures. The controller showed query refinement and automatically searched “Hubble Space Telescope”. Review showed a public-domain photograph of Hubble approaching Space Shuttle Endeavour. Acceptance returned to prediction on the same target, where the tester paused. Saved DOCX inspection confirmed one picture and its Commons source, with all four original paragraph texts preserved. No API key entry was needed.

## Portable editing runtime, build 63

On an Apple Silicon Mac running macOS 15.7.3, the unpacked app ran after relocation with an invalid PYTHONHOME and PYTHONPATH. The packaging regression checked that the interpreter and Pillow loaded from the signed app, verified HTTPS trust roots and compared the bytes embedded in a Word image fragment. With LibreOffice access denied to the diagnostic process, the production dependency check selected macOS Quick Look. The renderer test used the system thumbnail generator on two distinct pages, including a hidden second slide with a nonsequential part name. It checked each page's dimensions, aspect ratio and center color. This is a simulated missing-dependency environment on one Mac.

A separate GUI test used the packaged runtime with invalid host Python settings, the existing Codex CLI login and the host's installed LibreOffice. In one PowerPoint session the reviewer accepted four consecutive suggestions on a copy of the public demo. The first two changed Research to Discovery and Deliver to Delivery. The next two added arrows and a title. Each acceptance used the same command as the app's menu and led to another prediction. The event log included reading, predicting, generating a preview, waiting for acceptance and writing. The preview layout was lower left. The saved PPTX contained Discovery, Design, Delivery and the new title. These four acceptances were not physical keyboard tests.

In Word, the same GUI instance followed activation and bound a fresh public DOCX. The model chose a search for Topaz Solar Farm without a supplied image. The review showed the placement, photo and public-domain source before the reviewer clicked Accept. The window showed writing and then began the next prediction. After saving, the DOCX contained one 777,313-byte PNG referenced by the document drawing. Its alternative text included the Commons source, and all four original paragraphs matched the public fixture. Independently, the packaged worker retrieved the public photo over HTTPS under the missing-dependency profile.

## Compact editing window, build 64

The initially unbound Word window showed one document-selection action. After binding a public DOCX, typing a request replaced automatic prediction with submission. During prediction the submitted draft stayed editable, the duplicate submit button disappeared, and pause remained available. An actual model proposal displayed the two title versions and acceptance controls above the input. Acceptance changed the native Word title to “Office Cursor — Team review”, cleared the submitted text and started the next read. Pausing restored automatic prediction. The PowerPoint window exposed model settings, diagnostics, optional image input, screenshot consent and Tab preferences through its upper-right options button.

A separate public PPTX exercised automatic image search from the compact PowerPoint window. With no reference uploaded, the model requested a Commons search and chose a public-domain satellite photo of Topaz Solar Farm. The session events recorded prediction, search, preview generation, foreground waiting, review and writing. The lower-left review exposed the Commons source. The saved PPTX contained a native picture with an embedded image relationship and all three original text labels.

On the same Apple Silicon Mac with both Office hosts already running and the controller paused, opening a fresh public fixture selected Word mode in 43.7 ms and PowerPoint mode in 43.3 ms. Each interval starts before launching the file-open request and ends on receipt of the controller's mode-change message. One sample per host, with 1 ms log sampling. A separate 60-second paused-controller sample after an editing session recorded 35.586 ms combined process CPU, 142 interrupt wakeups, zero package-idle wakeups and 92.5 MiB resident at the end. No child process remained at the end. These figures cover this controller and exclude Office startup, inference and display latency.

## Commons image preparation and model settings, build 65

Consecutive requests were timed on one Apple Silicon Mac, against the live Commons service, using the distributed runtime. The model and Office writeback were excluded from these search-stage measurements. Both versions returned the same ordered source URLs and PNG hashes for every case.

| Public search | PowerPoint candidate preparation, build 64 → 65 with an empty local cache | Repeated Word thumbnail, build 64 → 65 |
| --- | --- | --- |
| Topaz Solar Farm | 5.275 → 2.723 s (3 images) | 1.006 → 0.377 s |
| Golden Gate Bridge | 2.849 → 2.278 s (2 images) | 1.189 → 0.481 s |
| James Webb Space Telescope | 3.672 → 3.091 s (3 images) | 1.216 → 0.551 s |

One paired run per topic. Each repeat performed a fresh license, URL and version lookup. Build 64 made another thumbnail request each time. Build 65 made none for those repeats. Network conditions and third-party caches can vary. Offline tests also exercise a changed file version or license, reordered network completions, failed downloads, unavailable storage, integrity errors, expiry and cache limits.

In the packaged build 65 GUI, the existing CLI login produced a Word photo proposal from a public DOCX. Review showed the placement and public-domain source, acceptance entered writing and the next prediction began. The saved DOCX contained the exact benchmark PNG bytes and all four original paragraphs. A separate settings check started on CLI with an isolated remembered API endpoint and model name. Selecting the API in the form restored both fixture values, and cancelling kept CLI selected. No user credential was read for that form check.


The same running test controller then followed PowerPoint. On a fresh public slide, five reviewed actions inserted the same public-domain photo, added two flow arrows, added a title, added a caption, then enlarged the caption from 11 to 13 points. The sixth prediction began and was paused. All five used the menu acceptance command after the lower-left preview became ready. The saved PPTX retained the three original labels, a native image with identical bytes to the Word image, and the 13-point caption. The Word thumbnail cache record retained its original timestamp after the PowerPoint request. The downloadable [editable slide](../Examples/Solar-Workflow.pptx) has publication metadata in place of the local Office author metadata. Its slide parts and rendered pixels match the saved result. [Photo source and credit](screenshots/README.md)

## Saved connection recovery, build 66

An isolated signed copy of the packaged app opened with a public Word fixture and a test API endpoint with no Keychain entry. The control window was titled “Office Cursor”, selected Word and showed “待解锁” with one unlock action. Switching to PowerPoint kept the locked state. Clicking unlock with a draft present returned the missing-entry message and retained the complete draft. This fixture exercised the real missing-entry path. Selecting Codex CLI in this isolated window restored the submit action and retained the same draft. The asynchronous connection test covers successful retrieval during a simulated authorization wait, cancellation and key reuse. The production Keychain entry was left in place.

With the CLI selected, the same test controller submitted a change on a fresh copy of the public Tab demo. The event log recorded reading, prediction, preview generation, ready and writing, followed by another read and prediction. The lower-left preview showed “将 Research 改为 Discovery。” Acceptance used the menu command. After pausing and saving in PowerPoint, the three native slide texts read “Discovery”, “Design” and “Deliver”.

## First Word document and target recovery, build 67

With Word already displaying a public DOCX, a fresh controller opened its Word controls and identified the file automatically. Five fresh process launches on the same Apple Silicon Mac took 580–742 ms from process launch to the document-ready log event (median 625 ms). The filename lookup accounted for 302–359 ms. These timings exclude Word startup, physical display latency and model inference. In a separate returning-user run, the hidden controller did not start a lookup and had no child process at the 1.5-second observation. Reopening the control window completed the lookup.

Two copies of the public Word demo tested document switching. Switching from A to B after typing but before submission stopped the request before the prediction phase and exposed document selection next to the retained draft. Selecting B produced a real model preview for B. Switching back to A before accepting rejected the write and cleared the old preview. Explicitly selecting A and resubmitting produced a fresh preview. Acceptance updated A's native title to “Office Cursor — Joint review” and started the next read. After saving A in Word, its other three paragraphs matched the original, and B was byte-identical to the public fixture.

A separate five-minute idle sample used the packaged controller with its window closed, both Office apps running and a public Word document active at startup. macOS process counters recorded 8.516 ms combined user and system CPU, 18 interrupt wakeups, 0 package-idle wakeups and 59.8 MiB resident at the end. The controller log contained no Word filename lookup or prediction. These process-level measurements exclude Word and PowerPoint.

## Native Word heading levels, build 68

In a fresh copy of the public Word demo, the packaged app used a real model to propose “正文 → 标题 2” with the original paragraph shown below it. Acceptance applied Word's built-in Heading 2 and started the next read. Word's Document Map displayed the heading. After saving, the first paragraph referenced the Heading2 style with OOXML outline level 1 (zero-based), all four original texts matched, and the other three paragraphs retained their original style assignments. In a disposable copy with a standard table-of-contents field for levels 1–3, updating the field in Word produced the heading and its page number.

A separate native adapter run applied Heading 1, Heading 2, Heading 9 and Normal successively. Each result preserved the full body and returned the expected local style name and outline level. Offline tests cover all nine model target levels, invalid requests, localized style names and stale replay. The live test used the English Word installation on this Mac.

With four paragraphs selected in another public copy, the final packaged bridge set only the second paragraph to Heading 3. The resulting levels were 2, 3, 0 and 0. The other three paragraph records and full document text matched their baselines. Replaying the same proposal returned a stale-document error. Five alternating capture samples per build on this selection had medians of 321 ms for build 67 and 330 ms for build 68, including the native script process launch. Model inference was excluded.

## Quiet restart and login items, build 69

An isolated packaged app opened the public PowerPoint fixture and started its worker. Pressing Pause in the control window ended that session. After relaunching with the same presentation still active and the historical “has started a session” flag still set, a window-server check found zero visible app windows and a process check found zero child processes. The controller stayed paused. Opening a public Word fixture selected Word while the window remained hidden. Reopening Office Cursor displayed the Word filename and an available Start button.

In a disposable GitHub-hosted macOS session, a signed fixture exercised the same native login-item registration code as the app. macOS reported Not Found initially, Enabled after registration and Not Registered after removal. Repeating each operation also passed. The local GUI check confirmed that both editors expose the opt-in control under More options. Testing covered registration, removal and application relaunch. The Mac login session itself was not restarted.

## Commons search coverage, build 70

Compared the shared search helper from builds 69 and 70 with the same five queries, the packaged Python runtime, separate empty thumbnail caches and live Commons responses. Counts are successfully decoded images. Times cover search, download and normalization for one sample per query, excluding model and Office time.

| Search terms | Build 69 | Build 70 | Build 70 seconds | Build 70 metadata requests |
| --- | ---: | ---: | ---: | ---: |
| electric vehicle charging station | 0 | 3 | 5.03 | 2 |
| metro station | 0 | 3 | 5.30 | 2 |
| bicycle repair | 0 | 3 | 7.44 | 2 |
| coffee beans | 3 | 3 | 4.17 | 1 |
| 咖啡豆 | 3 | 3 | 3.78 | 1 |

Both coffee queries returned the same three ranked filenames on the two builds. Offline regressions cover unreadable first-page thumbnails, duplicate results across passes, malformed metadata, ineligible licenses, untrusted hosts and cancellation before the fallback. The structured index guides discovery. The per-file license check determines eligibility.

In the packaged app, a Codex CLI session received a Chinese instruction to insert a charging-station photo after the first paragraph of the public Word fixture. With no uploaded picture, the preview displayed the Polish Aldi Nord charging station, its public-domain license and a source button. Acceptance displayed Writing and automatically started the next prediction, which was paused. The saved DOCX contained one embedded image with the reviewed Commons source in its alternative text and all four original paragraphs unchanged.

The same isolated test app then searched for a metro-station photo in the public PowerPoint fixture. The reviewed Stadshagen station photo carried a CC0 license. The native preview recorded lower-left placement. Menu acceptance wrote the picture to PowerPoint and started the next prediction. Saving the presentation and inspecting the slide XML confirmed the original text labels, one additional embedded picture and the reviewed source URL. The foreground run recorded Read → Predict → Search → Predict → Render → Ready → Write → Read → Predict; 27 seconds elapsed from the initial read to the ready preview in this single run.

## Foreground Word review, build 71

A packaged app with an isolated profile resumed its enabled public DOCX with Word in front and its control window closed. Codex CLI proposed a paragraph correction. The macOS window list showed a 320 × 169 point review card 16 points from Word’s left edge and 40 points above its bottom edge. Leaving a suggestion untouched generated another prediction without writing. After a no-edit response, pasting another error into the same paragraph triggered a fresh prediction.

The desktop regression in `Scripts/test-word-inline.sh` uses a disposable DOCX, a deterministic local model fixture and the production native Word session, panel and shortcut handler. The first review expired, the second displayed Tab and the original document snapshot still matched. Dispatching the first registration’s stale Carbon hotkey event did nothing. Dispatching the second registration’s event wrote the reviewed text once, preserved the remainder of the document, kept Word in front and released the shortcut. This exercises the registered handler in process. A physical keyboard press was not measured in this Word run.
