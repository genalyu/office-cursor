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

## Focused image selection (build 53)

After web search, the model now receives a dedicated image-choice schema instead of the entire general editing protocol and DrawingML catalog. It still sees the same candidate images, provenance, current geometry/content, ordered history, user request and dismissed suggestions. An explicit no-fit decision returns to the full editing context/schema; zero candidates go straight to that fallback. Invalid selection output is rejected rather than silently treated as no fit.

Reproduce a controlled comparison with build 52 (requires its Git tag, Pillow and the normal renderer dependencies):

```sh
python3 Scripts/benchmark-image-selection.py --output /tmp/ppt-image-selection-benchmark
```

Use a new output directory each time. This script uses a generated fixture, scripted model decisions and no network calls or PowerPoint edits. It compares all before/after/overlay RGBA pixels and every staged PPTX part; all matched locally. The synthetic fixture's second request fell from 8,823 to 2,625 UTF-8 bytes (70.2%). A separate public-photo sample measured 9,311 → 3,113 bytes (66.6%), also with identical pixels/PPTX parts. Counts include instructions, JSON context and schema, excluding encoded images and transport overhead. They are not token counts or latency measurements.

Live qwen4-max selection with the new worker used the three-field format correctly and inserted the public-domain Topaz photo, preserving the three existing labels and automatically predicting again. Timings: initial model 2.120 s, search 5.036 s, selection model 11.689 s, rendering 2.208 s. A preceding build 52 selection took 10.016 s on a related public fixture. This is **not a demonstrated end-to-end speedup**; the scenes and provider timings differ, and the second call remains expensive. Foreground waiting is recorded separately and is not attributed to model latency. No fallback or format repair occurred in this sample.

Temporary metrics now identify `modelStages`, `modelTextBytes` and `modelImageCounts` alongside model durations. A selection abstention can add a general-edit call; that deliberate fallback retains the original editing capability instead of forcing an unsuitable picture. Broader paired provider samples and a faster compatible vision model remain further performance work.

## Qwen4-Max image-choice mode (build 54)

Qwen4-Max supports per-request thinking and non-thinking modes. Low reasoning effort still uses thinking; the focused image-choice call now sends `enable_thinking: false` to the supported Aliyun endpoint. General edits, a no-fit fallback and the entire bounded correction attempt keep low reasoning effort. Other models/providers and the CLI path are unchanged. See the [official thinking-mode documentation](https://help.aliyun.com/zh/model-studio/deep-thinking/) and [Qwen4-Max reference](https://www.alibabacloud.com/help/en/model-studio/qwen4-max).

On 2026-11-29, a private fixture-guarded harness alternated low-effort thinking / non-thinking / non-thinking / low-effort thinking against the same request, context, schema and candidate image bytes. Live model times were 4.838 / 3.100 / 4.709 / 5.318 s. All four responses selected the same valid public-domain Topaz image with placements inside the slide and below the three existing labels. Means: 5.078 s thinking, 3.905 s non-thinking (23.1% lower). Only two samples per mode were collected; cache, service load and order effects remain possible. This is a local component comparison, not proof of a universal or end-to-end improvement. No reasoning contents were logged.

The private harness was removed before a separate normal run and is absent from the packaged application. With the unchanged authorized connection, that run measured 3.245 s initial model, 1.900 s search, 4.407 s selection and 1.868 s result rendering. Total prediction processing was 12.357 s, including checks and local work; it excludes foreground waiting and final display initialization. No format repair or fallback occurred. Native acceptance inserted the photo at (142.5, 270), size 360 × 240 pt on a 720 × 540 pt slide; all three existing object records matched exactly. The worker then produced another suggestion automatically. These results do not promise instant image search.

To repeat the production measurement, use a fresh copy of `Examples/Tab-Demo.pptx`, the supported Aliyun qwen4-max connection, and request a real solar-power photo below the existing labels without uploading references. Copy temporary metrics before acceptance, verify the native object records afterward, and distinguish model/search/render time from foreground waiting. The four-call paired harness is not a shipped benchmark; the figures above are an observed sample, not output of `benchmark-image-selection.py`.
