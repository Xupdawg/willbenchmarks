# willbenchmarks

This repository contains Will's independent benchmark experiments and an opt-in
native iOS performance profiler. Existing Lepton benchmark workflows are
unchanged.

## Performance profiler (0.1.0)

The profiler measures the **whole app process**, not just Dart or the inference
engine. It starts only when requested, runs across Flutter navigation and stops
on request. While the app is backgrounded, it records lifecycle checkpoints and
pauses its own sampling timer; it does not request background execution.

### FlutterFlow integration

Add a Git dependency named `willbenchmarks`, URL
`https://github.com/Xupdawg/willbenchmarks.git`, ref `performance-profiler`
(or pin the corresponding commit), root path. Use the same Git dependency
mechanism as willcodec and willmodels.

Create a custom action `performancebenchmark`: enable **Include Build Context**,
no return value and no extra arguments. Copy the function and package import
from [flutterflow/performancebenchmark.dart](flutterflow/performancebenchmark.dart)
below FlutterFlow's automatic imports. Bind it to a temporary button on Home.
For easier phase markers during editor use, bind the same action to a temporary
button on the Capture page. An optional `benchmarkmark` action takes a required
String `phase` for fixed, non-sensitive checkpoints. It is a no-op when the
profiler is off. Do not add user text, document identifiers, credentials,
or paths to phase names.

Export and build the **native iOS** app with the existing iOS workflow. Test
Mode will show an unsupported message: it cannot supply iOS process measurements.
No Supabase changes, permissions, or model changes are necessary.

### Test sequence

1. Begin on Home with Will idle; press Start and leave it idle for about 15s.
2. Mark the editor or recording phase before entering the editor/recording.
3. Make a 15–30s voice capture, including transcription. If feasible, mark
   transcription at the moment it starts using the optional marker action.
4. Once transcription finishes, mark post transcription or idle recovery.
   Wait about 30s. Repeat the same operation 5 times using equivalent inputs;
   mark every repetition. These durations are benchmark controls, not app
   policies or automatic timeouts.
5. Test playback, compression and sync in separate phases or sessions.
6. Return to Home, then add an idle recovery phase. Stop and copy the JSON.
7. In a separate session, briefly background and reopen Will before stopping.
   A force-quit may leave only the last explicitly saved checkpoint; iOS can
   also purge caches.

Use the same build, device, sample durations and network conditions for before/
after comparisons. Repeat with a longer recording and eventually on lower-end
phones. Existing recording/data recovery paths are not modified.

### What the numbers mean

- Physical footprint: iOS process-accounted memory, not device-wide free RAM
  and not directly comparable with RSS. Compare initial, sampled peak, final
  and phase-end measurements.
- Available memory: approximate additional process allowance, not a guarantee
  that an allocation can succeed.
- CPU time: user + system process CPU seconds. Interval CPU percentage uses
  100% for a fully occupied logical core; multiple cores may exceed 100%.
  The mean is weighted by measured wall time. Long scheduling/background
  gaps are excluded from interval averages and peaks, but total process CPU
  time includes those gaps.
- Thermal: iOS nominal/fair/serious/critical, not a temperature reading.
- Sampling: 500 ms interval and explicit boundary snapshots. Peaks may be
  missed, and sampling adds a small (not yet measured) overhead. Internal
  C tests verify aggregation, not iPhone performance.
- Checkpoints: stored locally and atomically in the sandbox cache at start,
  phase changes, background/foreground and stop. Interrupted reports contain
  only their last saved checkpoint. Clearing or starting a new session replaces
  the previous report. There is no network use, telemetry, or content capture.

Process memory may remain higher because of caching or allocator behaviour;
a rising recovery baseline across repeated equivalent operations is a reason
to investigate, not proof of a leak. A stopped or terminated app cannot be
profiled by this plugin. Device-wide lag and actual native allocation leaks
require additional system-level profiling (e.g. Instruments).

### Verification

```sh
cc -std=c11 -Wall -Wextra -Werror ios/Classes/WBMetrics.c test/metrics_test.c -lm -o /tmp/wb-metrics-test
/tmp/wb-metrics-test
flutter pub get
flutter analyze lib test/performance_test.dart
flutter test test/performance_test.dart
```

The macOS smoke workflow compiles a temporary iOS Flutter host including this
plugin without code signing. A successful build is not a physical-device test.
