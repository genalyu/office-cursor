# Product quality plan

The target is a dependable human–AI PowerPoint workflow with the installation, documentation, feedback and release discipline expected of a mature open-source desktop app. This is a completion checklist, not a claim that every item is already delivered.

## Live acceptance gates

- [x] Restart the packaged app and restore the user's existing provider.
- [x] Verify at least five consecutive real model suggestions and accepted writes on a disposable public fixture, including continuation beyond the third acceptance.
- [x] Verify automatic web search, preview, provenance and actual image insertion without uploaded references.
- [x] Verify distinct live prediction, search, rendering, ready, applying, background and paused states through controller events and observed control-window states; live elapsed labels advanced 3 s → 6 s. Every menu-bar frame has not been screen-recorded.
- [x] Pause/resume after unsaved insertion and prove continued prediction.
- [x] Measure end-to-end latency by phase, and optimize observed bottlenecks without relaxing baseline verification. Build 50 records a 5.109 s live text sample and equivalent-output overlap benchmarks; these are samples, not a universal speed guarantee.
- [x] Verify keyboard and clickable acceptance separately. On 2026-11-29 the user physically pressed Tab in build 52 and confirmed the change; the native snapshot verifies Research and preservation of the other objects. Clickable photo acceptance also passed.

## Product and release quality

- [x] Control window provides readable progress, a current preview, accept/dismiss, pause/retry and recovery actions.
- [x] Model setup, inaccessible credentials and dependencies have actionable feedback; key-free diagnostic UI verified in build 45, stale/write-failure recovery verified in build 46.
- [x] Cancellation, switching documents, stale responses and failures preserve user work in the recorded scenarios. Build 52 adds a real native-write pause test with an injected delay after mutation; acceptance, checkpoint and eventual worker exit were verified. This is scenario coverage, not a claim that every possible failure is covered.
- [x] Regression checks and packaging pass locally and on CI through build 55; downloaded release checksum, signature and worker/bridge-source matches verified.
- [x] Current Apple Silicon preview download, prerequisites and troubleshooting. Intel builds and a broader compatibility matrix remain open.
- [x] Bilingual README with concise value proposition, verified preview renders, workflow and installation; real native-window screenshots now show image review and accepted PowerPoint results.
- [x] Short promotional video, longer demo replay and a 24-second native-screenshot walkthrough, with source provenance and explicit non-real-time labelling. Continuous native screen recording remains open.
- [x] Public bilingual demo player with working inline video playback, direct clip links, downloads and responsive layout; README links lead to playback rather than GitHub's raw-file view.
- [x] Reproducible media sources, captions, credits and the existing public demo deck.
- [x] Contribution guide, architecture, roadmap, changelog, security policy, issue/PR templates and useful repository metadata.

## Current priorities after build 55

- Compact native additions now pass real-model label generation, editable group acceptance and automatic continuation. The aligned-label request took 4.608 s model / 2.404 s render; the next compact proposal took 6.686 / 1.732 s. Broaden representative diagrams and complex-style coverage without sacrificing output fidelity.
- Post-search image selection now uses a focused schema and context while retaining visual relevance judgment and the complete edit fallback. Fixed-output request text is 66.6–70.2% smaller with identical rendered output, but the live selection sample took 11.689 s versus an earlier related 10.016 s sample. Build 54 then isolated Qwen4-Max non-thinking mode to this choice: a four-call same-input sample averaged 3.90 s versus 5.08 s with low-effort thinking, and a normal live choice took 4.407 s with successful native acceptance. This small component sample does not establish a general end-to-end speedup; provider/vision latency remains open performance work.
- Broaden real-provider timing samples beyond the verified API font-size and CLI requested-text scenarios. Temporary format/duration metrics are implemented without logging prompts or slide contents.
- Full submit-to-display-ready text samples measured 6.678 s before and 6.599 s after removing an explicit request's unnecessary initial 500 ms debounce. Model/render variation offsets some savings; do not advertise a fixed total speedup. Build 50 adds worker and native phase measurements and overlaps immutable baseline rendering with model inference. A live requested edit reached display-ready in 5.109 s with equal preview pixels/PPTX parts, accepted successfully and continued. The initial controller capture/worker startup remains a 0.789 s combined residual; broader representative sampling remains open. See PERFORMANCE.md for reproducible benchmarks and timing definitions.
- The full explicit-request control-window submission/acceptance path passed twice through the API connection; the real CLI/model/staging path also passed. Continue covering broader edit types and longer sessions.
- Authorization now runs off the UI thread with an explicit pending state; native waiting-state responsiveness was verified. Keep testing recovery and normal switching without extra key reads/writes.
- Pause/quit now wait through writeback and checkpoint persistence; real-process and isolated-controller tests cover shutdown and serialized restart. A live scoped request was cancelled after switching between public documents with the same slide ID; neither the request nor a write leaked to the target. Automatic Source-A → Target-B → Source-A following also passed with the retained unlocked controller and build 49 worker: the target recovered from an invalid proposal, accepted a fresh editable arrow group and continued; the original source snapshot and file hash stayed unchanged. The previously open live-write pause gate passed on 2026-11-29 using an isolated build 52 copy with a delay after the actual text mutation; see the fixture guide and QA record.
- Invalid model proposals now receive one bounded immediate correction before backoff; tests distinguish malformed content from service/render faults and prohibit repair after stale-state or stop detection. Live arrow insertion and continuation pass, but naturally occurring real-provider repair remains a separate coverage item.
- Failed acceptance now retains retry controls, with a real rejection → retry → acceptance → continuation test. Returning to the source after cross-document cancellation also passed a fresh requested edit, native acceptance and automatic continuation without reauthorizing the provider.
- Uniform bold/italic now pass native writeback and real-provider acceptance. Broaden text color/alignment and mixed-run editing, add continuous native UI footage and finish the remaining live gates above. Native screenshots and an explicitly edited screenshot walkthrough are published; the new multiline input passed isolated UI verification.
- Metadata and full-page reads now have a bounded deadline, with a separate read-failure state and safe transient recovery. Real text acceptance and automatic continuation passed with build 52 worker/preview. An isolated real-write/pause test stopped at metadata-read timeout before launching its worker; its public deck stayed unchanged. That initial attempt remains a failed test attempt. A subsequent 2026-11-29 test reached real mutation, accepted pause, persisted the checkpoint and exited; the new evidence is recorded separately.
- The owner returned on 2026-11-29, authorized reuse of the saved Keychain entry and physically tested Tab. The authorized build 52 controller remains open while new sessions use the verified newer worker/preview resources. Keep that connection open; documentation-only changes do not require another rebuild or authorization.

- Build 55 makes real startup and diagnostics share bounded Python discovery. Production-binary tests cover stuck candidates, total budget, fallback, input preservation and cancellation cleanup; current in-memory controller remains authorized and uses its existing launcher until a normal restart.

## Benchmark

[CC Switch](https://github.com/farion1231/cc-switch) is a reference for product presentation, onboarding and maintenance completeness. Office Cursor has a different scope and should make its own capabilities and limitations explicit. Stars are not an acceptance criterion.

## Test discipline

Only disposable copies of public example presentations are used for automated live acceptance. Never modify or include a user's working presentation in public screenshots or recordings. Record actual measurements separately from mocked regressions. Keep this checklist open until current evidence satisfies each gate.
