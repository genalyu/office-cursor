# Product quality plan

The target is a dependable human–AI PowerPoint workflow with the installation, documentation, feedback and release discipline expected of a mature open-source desktop app. This is a completion checklist, not a claim that every item is already delivered.

## Live acceptance gates

- [x] Restart the packaged app and restore the user's existing provider.
- [x] Verify at least five consecutive real model suggestions and accepted writes on a disposable public fixture, including continuation beyond the third acceptance.
- [x] Verify automatic web search, preview, provenance and actual image insertion without uploaded references.
- [x] Verify distinct live prediction, search, rendering, ready, applying, background and paused states through controller events and observed control-window states; live elapsed labels advanced 3 s → 6 s. Every menu-bar frame has not been screen-recorded.
- [x] Pause/resume after unsaved insertion and prove continued prediction.
- [ ] Measure end-to-end latency by phase, and optimize observed bottlenecks without relaxing baseline verification.
- [ ] Verify keyboard and clickable acceptance separately; synthetic input is not evidence of a physical keyboard press.

## Product and release quality

- [x] Control window provides readable progress, a current preview, accept/dismiss, pause/retry and recovery actions.
- [x] Model setup, inaccessible credentials and dependencies have actionable feedback; key-free diagnostic UI verified in build 45, stale/write-failure recovery verified in build 46.
- [ ] Cancellation, switching documents, stale responses and failures preserve user work.
- [x] Regression checks and packaging pass locally and on CI through build 52; downloaded release checksum, signature and worker/bridge-source matches verified.
- [x] Current Apple Silicon preview download, prerequisites and troubleshooting. Intel builds and a broader compatibility matrix remain open.
- [x] Bilingual README with concise value proposition, verified preview renders, workflow and installation; real native-window screenshots now show image review and accepted PowerPoint results.
- [x] Short promotional video, longer demo replay and a 24-second native-screenshot walkthrough, with source provenance and explicit non-real-time labelling. Continuous native screen recording remains open.
- [x] Public bilingual demo player with working inline video playback, direct clip links, downloads and responsive layout; README links lead to playback rather than GitHub's raw-file view.
- [x] Reproducible media sources, captions, credits and the existing public demo deck.
- [x] Contribution guide, architecture, roadmap, changelog, security policy, issue/PR templates and useful repository metadata.

## Current priorities after build 52

- Compact native additions now pass real-model label generation, editable group acceptance and automatic continuation. The aligned-label request took 4.608 s model / 2.404 s render; the next compact proposal took 6.686 / 1.732 s. Broaden representative diagrams and complex-style coverage without sacrificing output fidelity.
- Broaden real-provider timing samples beyond the verified API font-size and CLI requested-text scenarios. Temporary format/duration metrics are implemented without logging prompts or slide contents.
- Full submit-to-display-ready text samples measured 6.678 s before and 6.599 s after removing an explicit request's unnecessary initial 500 ms debounce. Model/render variation offsets some savings; do not advertise a fixed total speedup. Build 50 adds worker and native phase measurements and overlaps immutable baseline rendering with model inference. A live requested edit reached display-ready in 5.109 s with equal preview pixels/PPTX parts, accepted successfully and continued. The initial controller capture/worker startup remains a 0.789 s combined residual; broader representative sampling remains open. See PERFORMANCE.md for reproducible benchmarks and timing definitions.
- The full explicit-request control-window submission/acceptance path passed twice through the API connection; the real CLI/model/staging path also passed. Continue covering broader edit types and longer sessions.
- Authorization now runs off the UI thread with an explicit pending state; native waiting-state responsiveness was verified. Keep testing recovery and normal switching without extra key reads/writes.
- Pause/quit now wait through writeback and checkpoint persistence; real-process and isolated-controller tests cover shutdown and serialized restart. A live scoped request was cancelled after switching between public documents with the same slide ID; neither the request nor a write leaked to the target. Automatic Source-A → Target-B → Source-A following also passed with the retained unlocked controller and build 49 worker: the target recovered from an invalid proposal, accepted a fresh editable arrow group and continued; the original source snapshot and file hash stayed unchanged. Physical pause during a real write remains open.
- Invalid model proposals now receive one bounded immediate correction before backoff; tests distinguish malformed content from service/render faults and prohibit repair after stale-state or stop detection. Live arrow insertion and continuation pass, but naturally occurring real-provider repair remains a separate coverage item.
- Failed acceptance now retains retry controls, with a real rejection → retry → acceptance → continuation test. Returning to the source after cross-document cancellation also passed a fresh requested edit, native acceptance and automatic continuation without reauthorizing the provider.
- Uniform bold/italic now pass native writeback and real-provider acceptance. Broaden text color/alignment and mixed-run editing, add continuous native UI footage and finish the remaining live gates above. Native screenshots and an explicitly edited screenshot walkthrough are published; the new multiline input passed isolated UI verification.
- Metadata and full-page reads now have a bounded deadline, with a separate read-failure state and safe transient recovery. Real text acceptance and automatic continuation passed with build 52 worker/preview. An isolated real-write/pause test stopped at metadata-read timeout before launching its worker; its public deck stayed unchanged. This remains unverified and must not be reported as passed.
- Reuse the already-unlocked running connection while the owner is away; avoid restarts or credential operations requiring their interaction.

## Benchmark

[CC Switch](https://github.com/farion1231/cc-switch) is a reference for product presentation, onboarding and maintenance completeness. PPT Cursor has a different scope and should make its own capabilities and limitations explicit. Stars are not an acceptance criterion.

## Test discipline

Only disposable copies of public example presentations are used for automated live acceptance. Never modify or include a user's working presentation in public screenshots or recordings. Record actual measurements separately from mocked regressions. Keep this checklist open until current evidence satisfies each gate.
