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

## Required delivery gates

- [ ] Extract and verify shared transport, document identity and session lifecycle without PPT regressions.
- [ ] Word native capture, bounded context, stale rejection and guarded writeback on disposable public DOCX fixtures.
- [ ] Word real-model rewrite, insertion, formatting and longer-document collaboration; preview, acceptance, dismissal, pause/resume and automatic continuation.
- [ ] Continuous acceptance beyond three operations in both hosts; switch Word/PPT/documents without stale writes or lost user input.
- [ ] Preserve PPT automatic web image search and support appropriate Word image insertion with provenance.
- [ ] Shared Office Cursor control window, diagnostics, onboarding and shortcuts appropriate to each editor.
- [ ] Minimal UI plus idle/activation resource and responsiveness measurements on both hosts.
- [ ] Single renamed repository and downloadable Office Cursor package; preserve existing settings and old project-link compatibility.
- [ ] Full offline/CI plus real packaged-app tests; measure component and end-to-end latency separately.
- [ ] Bilingual project pages, clear installation/support matrix, updated architecture/contribution docs, promotional/demo videos and real screenshots covering both editors.

The checklist remains open until the combined app is implemented and verified. The existing PPT build 55 is the stable migration baseline; do not present that release as Word-capable.
