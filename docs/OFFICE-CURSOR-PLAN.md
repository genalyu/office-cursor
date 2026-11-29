# Office Cursor migration

The requested product is one downloadable macOS app and one GitHub repository for collaborative editing in Microsoft PowerPoint and Word. Word is an additional native editor integration, not a separate credential store or a file-conversion-only utility. Existing PPT functionality and saved connections must survive the migration.

## Shared architecture

- Shared app shell: model settings, Keychain identity, status, explicit requests, acceptance/dismissal, cancellation, diagnostics and keyboard routing.
- Shared structured model transport and cancellation. Document adapters supply context, schemas and validation. PPT staged rendering/search remains intact during migration.
- Explicit host/document scope. PPT owns slide identities/geometry; Word owns native ranges, paragraph structure and document revisions. No proposal crosses documents or hosts.
- Editor-specific previews: slide thumbnails for PPT; readable text diffs and structure/format changes for Word. Each acceptance rechecks the native baseline and verifies writeback.
- One Office Cursor package, CI and release workflow. Keep the existing bundle/Keychain identity until a proven migration exists; display name changes alone must not discard keys.

## Minimal UI and background responsiveness

The owner additionally requires a minimal interface with no redundant controls, negligible background presence and immediate responsiveness when PowerPoint or Word opens. Treat this as architecture and measurable behavior, not promotional wording.

- Use workspace launch/activation/termination notifications to wake the relevant adapter. No document polling or model requests while both supported editors are closed; avoid active-document polling while another app is in front.
- Keep editor-specific services lazy and cancel stale work promptly. Idle sessions must not repeatedly ask the model for the same unchanged document.
- Keep the main UI focused on the current request, progress, preview and accept/dismiss. Put model configuration, diagnostics and optional input settings behind one settings entry.
- UI interactions and activation feedback must remain immediate while native reads, authorization, rendering and inference happen off the main thread.
- Measure idle CPU/wakeups/process count, activation-to-ready feedback and request-to-preview timing on both editors. Model/network time is not literally zero and must remain separately reported.

## Available in the combined preview

| Area | Verified behavior |
| --- | --- |
| Installation | One Office Cursor download for Word and PowerPoint, with the original bundle and Keychain identity for upgrades. |
| Shared controls | One window for editor selection, model configuration, environment checks, preview, acceptance, dismissal and pause. |
| Word | Rewrite a body paragraph, insert a paragraph before or after it, change paragraph alignment, apply native heading levels, and find a public image to embed after the paragraph. Five consecutive real-model acceptances and a 501-paragraph document have been exercised on public fixtures. [Word integration evidence](OFFICE-CURSOR-QA.md) |
| PowerPoint | Preview edits in the lower-left corner, accept successive suggestions and search public images without supplying a reference. [PowerPoint integration evidence](QA-2026-11-28.md) |
| Background operation | The idle controller uses editor activation notifications. Warm host-switch timings and a short idle sample are recorded with their measurement conditions. [Activation and idle measurements](OFFICE-CURSOR-QA.md#editor-activation-and-idle-behavior-build-59) |
| Project page | Chinese and English setup instructions, an introduction, editor demos and native interface captures. [Demo gallery](https://genalyu.github.io/office-cursor/) |

## Open work

- Expand Word image selection and placement options and measure search latency across more subjects.
- Broaden testing across Office versions, cold startup and longer background sessions. Record editor activation latency separately from request-to-preview latency.
- Validate additional document structures and extend Word formatting beyond paragraph alignment and heading levels.
- Establish a Developer ID signing and notarization path for public distributions.
