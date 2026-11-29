# Shutdown UI integration fixture

`shutdown-worker.py` is a deterministic substitute for the staging worker, **only for a disposable app copy**. It never calls a model or edits a presentation. The normal offline suite already tests real process locking without this UI fixture.

To reproduce the controller checks:

1. Build the real app, then copy it outside `dist` and give the copy a unique bundle identifier. Keep the production app and its credentials untouched.
2. In the copy's Resources, rename the real `stage-drawing.py` to `stage-drawing-real.py`, copy this fixture as `stage-drawing.py`, and ad-hoc sign the copy.
3. Launch its executable with `PPT_CURSOR_SHUTDOWN_EVIDENCE` pointing to a temporary directory. Open a disposable public PPTX in PowerPoint and click Start in the test app.
4. The UI clearly identifies the simulated write. Click Pause or use Command-Q. The fixture waits for the stop request, simulates a three-second write and one-second checkpoint, and exits. Verify both completion markers, UI responsiveness and eventual termination/cleanup.
5. To test a real preview child without generating a proposal, also set `PPT_CURSOR_SHUTDOWN_PREVIEW` to a valid public-test preview directory with a fresh matching baseline. The fixture runs the production preview child, which should close on pause. Do not accept it unless performing a separately authorized live-write test.

Each run records evidence under its worker PID. Use marker timestamps to confirm that a queued replacement starts only after the previous checkpoint. Never package or publish the modified app copy; release packaging must compare its worker to the real source.

## Real native write with an injected delay

`native-shutdown-worker.py` is a separate opt-in fixture for a real write. It only accepts its configured, byte-identical public `Write-Pause-Test.pptx`, refuses `--api-stdin`, never calls a model and stores checkpoints in its configured evidence directory. It uses the production transaction lock, preview child, writeback and checkpoint functions. It is not a release resource.

Prepare a fresh copy of `Examples/Tab-Demo.pptx` named `Write-Pause-Test.pptx`, open it in PowerPoint and stage a direct Research → Discover preview against its exact current native baseline. In an independently identified disposable app copy, preserve the production worker as `stage-drawing-real.py` and install this fixture as `stage-drawing.py`. Beside it, create `native-shutdown-config.json` with `source` (absolute test-deck path), `sourceSHA256`, `preview` (prepared-preview directory) and `evidenceRoot` (private test-output directory). Do not configure a model in the isolated app.

For a deterministic pause window, modify only that app copy's `snapshot.js`: immediately after `shape.textFrame.textRange.content = nativeText`, restrict a test hook to the exact public document and `nativeText === "Discover"`; record an entry timestamp, then wait in 100 ms increments for the inherited `PPT_CURSOR_CONTROL_DIRECTORY/stop` file, with a 30-second maximum. Record a resumption timestamp. Keep the normal production validation/readback/rollback code unchanged. Ad-hoc sign the disposable copy and launch it normally. The user may need to authorize its PowerPoint control separately. Never weaken or bypass the system permission.

Accept through the UI and confirm the mutation-entry marker before clicking Pause. Require: the entry predates pause; the wait resumes on the stop request before its 30-second maximum; native completion precedes checkpoint completion; `stop-observed.json` is true; the worker exits; the actual PowerPoint text is Discover and other objects remain unchanged. `runs/<pid>/` records acceptance and completion timestamps. The original PPTX is not auto-saved. Quit the isolated app after the test; do not distribute it.

Verified with build 52 on 2026-11-29: the actual text mutation preceded a stop-triggered resumption by 10.613 seconds; native completion was followed by checkpoint completion 3.3 ms later, and the worker exited. This is real native writeback with artificial latency, not a simulated document mutation or a performance benchmark. An earlier delay-before-write fixture failed before mutation and is not counted as a passed write/pause test.
