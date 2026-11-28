# Measuring preview latency

Timing results are samples on a particular Mac, provider and public fixture. They are not a response-time guarantee. Model output length, service load, slide complexity, image search and foreground waiting all affect the result.

## Reproduce the renderer overlap benchmark

With the development dependencies from the README installed:

```sh
python3 Scripts/test-render-workspace.py --overlap-benchmark
```

This invokes the real local PowerPoint renderer on `Examples/Tab-Demo.pptx`, substitutes a fixed two-second model response, and alternates sequential/overlapped preparation twice. It asserts equality of every RGBA pixel in before/after/overlay images and every generated PPTX archive part. It makes no model or credential request and does not modify an open presentation. The older session-profile benchmark is available with `--benchmark`.

Local build 50 samples were 4.664 / 4.229 s sequential and 3.325 / 3.280 s overlapped. Background baseline rendering took 1.878 / 1.855 s and was complete before it was needed. Model simulation must not be presented as real-provider performance.

## What overlaps

The worker renders the immutable, locally synchronized baseline while waiting for the model. Before using the same private LibreOffice profile to render the result, it joins that background work. A preparation failure falls back to the complete existing render path. No model response is written to the open document until the user accepts and native validation passes.

When the current-slide screenshot is enabled, it is required as model input and therefore cannot overlap that request. Short model responses, no-op/geometry-only suggestions and expensive baselines may gain less or perform unnecessary preparation. The benchmark proves the tested output equivalence; it does not prove faster results for every slide. Background work is joined before temporary resources are removed.

## Local metrics

Successful staged previews contain a temporary `metrics.json`. It stores durations and operation types, not prompts, page text, document paths or credentials. The native preview adds its timings after validating the page and initializing the panels. Files disappear when the session discards its temporary preview; copy them before accepting/pausing if investigating a public test fixture.

- `predictionSeconds`: prediction function elapsed time through a staged result. Its non-overlapping parts are model calls, `searchSeconds`, `foregroundCheckSeconds`, `renderSeconds`, `baselineJoinSeconds` and `localProcessingSeconds`. Version 2 search timing excludes checks invoked inside search.
- From build 51, the above describes the successful attempt. `repairAttempts` is 0 or 1; `failedProposalSeconds` includes the discarded attempt and its freshness check, and `totalPredictionSeconds` covers both attempts and cleanup. Use total time when comparing repaired results. An immediate repair removes intentional backoff, not the time required for another model request or image search.
- `overlappedBaselineSeconds`: background work duration, **already overlapping** the above time. Never add it again.
- `confirmationSeconds`: final foreground confirmation, including any waiting for PowerPoint. `confirmationReadSeconds` is the subprocess-read subset.
- `firstWatchSeconds` / `firstWatchReadSeconds`: only the first displayed proposal in a worker session; include any initial debounce, retries and background waiting. Read time is a subset, not an additional duration.
- `previewStartupSeconds`, `nativeCheckSeconds`, `nativeUISeconds`: launch-to-native-entry, image/window/baseline validation, and remaining panel initialization. The cross-process startup interval uses local wall time; phase durations use monotonic clocks.
- `displayReadyAt`: wall-clock endpoint after panel initialization and `orderFront`, not the time a physical display painted a frame. Compare with an independently recorded submit time for end-to-end tests. Controller capture and worker startup precede `firstWatchSeconds`.

See the [live QA record](QA-2026-11-28.md) for the real 5.109-second request, its complete phase breakdown, native acceptance, follow-up and a separately disclosed failed/retried comparison attempt.
