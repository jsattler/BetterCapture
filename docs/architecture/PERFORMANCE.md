# Performance

How to measure BetterCapture's cost, and the baseline every performance or refactoring change is compared against.

Performance PRs include before/after numbers from the procedure below, taken on the same machine.

## Baseline

Taken on an Apple M1 Pro with 32 GB of memory, macOS 27.2.1, at `v2026.5-beta.1`.

### Microbenchmarks

| Test                                                                  | Instructions | CPU time | Clock   | Peak memory |
| --------------------------------------------------------------------- | ------------ | -------- | ------- | ----------- |
| `AssetWriterPerformanceTests` (10 s of 1080p60 HEVC, 2 audio tracks)  | 2,556 M      | 1.06 s   | 4.80 s  | 124 MB      |
| `AudioLevelMeterPerformanceTests` (10 s of 48 kHz stereo, one source) | 53.4 M       | 3.0 ms   | 2.7 ms  |             |
| `SpectrumAnalyzerPerformanceTests` (468 analyses, 10 s of buffers)    | 28.4 M       | 1.7 ms   | 1.5 ms  |             |

### Running app

| Scenario                          | CPU avg | CPU max | Memory avg | Memory peak | Energy impact |
| --------------------------------- | ------- | ------- | ---------- | ----------- | ------------- |
| 0. Idle, popover closed           | 0.0%    | 0.2%    | 15.6 MB    | 17.0 MB     | 0.0           |
| 1. Idle, popover open             | 3.7%    | 23.0%   | 25.5 MB    | 33.0 MB     | 3.7           |
| 2. Recording main display         | 108.9%  | 111.4%  | 79.3 MB    | 83.0 MB     | 108.9         |
| 3. Content selected, overlay open | 48.4%   | 51.1%   | 37.1 MB    | 41.0 MB     | 48.4          |

Scenario 2 recorded the built-in display at its native 3024×1964, 60 fps HEVC, with system audio and microphone tracks.

Time Profiler traces explain the two large numbers:

- **Recording:** about 60% of samples are a busy loop in the writer. `drainVideo` returns from the `requestMediaDataWhenReady` block while the input is still ready, so AVFoundation calls it again immediately. AAC encoding of the two audio tracks takes about 17%.
- **Live preview:** 96% of samples are spent in `CIContext.init`, since `PreviewService` creates a context for every frame.

### Size

| Part                                   | Size   |
| -------------------------------------- | ------ |
| `BetterCapture.app`                    | 9.1 MB |
| `Contents/MacOS/BetterCapture`         | 2.9 MB |
| `Contents/Frameworks` (Sparkle)        | 2.7 MB |
| `Contents/Helpers/bettercapture` (CLI) | 2.0 MB |
| `Contents/Resources`                   | 1.4 MB |

## Microbenchmarks

`measure` tests for the code every captured buffer runs through. They live in the `Performance` test plan, which the default plan and CI skip. Run them against an optimized build:

```bash
xcodebuild test \
  -project BetterCapture.xcodeproj \
  -scheme BetterCapture \
  -testPlan Performance \
  -configuration Release \
  -destination platform=macOS \
  ENABLE_TESTABILITY=YES
```

Keep the project's signing settings. An ad-hoc signed build fails to load Sparkle because of library validation.

| Test                               | What it measures                                                                                                     |
| ---------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| `AssetWriterPerformanceTests`      | A full 10 s recording through `AssetWriter`: setup, interleaved video, system audio and microphone appends, finishing |
| `AudioLevelMeterPerformanceTests`  | `AudioLevelMeter.ingest` for 10 s of audio: mixdown to mono plus spectrum analysis                                   |
| `SpectrumAnalyzerPerformanceTests` | The FFT behind the sound indicators on its own                                                                       |

Notes:

- **Instructions retired** varies by about 0.1% between runs, so it's the number to compare. CPU time and clock vary by up to 8% from run to run.
- The writer test feeds identical frames as fast as the writer accepts them. Hardware HEVC encoding runs outside the process and isn't in the CPU numbers. What remains is BetterCapture's own per-buffer work plus AVAssetWriter's muxing and in-process AAC encoding.

## Running app

Measure a Release build: the installed app, or one built with `-configuration Release`. Quit other screen recorders, then for each scenario:

1. Quit and relaunch BetterCapture, then wait 10 s.
2. Set up the scenario.
3. Run `scripts/measure-app.sh 60`.

| Scenario                          | Setup                                                                                                                   |
| --------------------------------- | ----------------------------------------------------------------------------------------------------------------------- |
| 0. Idle, popover closed           | Nothing                                                                                                                 |
| 1. Idle, popover open             | Open the menu bar popover with microphone and system audio turned on. The live preview and sound indicators are running |
| 2. Recording main display         | HEVC, High, MOV, 60 fps, native resolution, system audio and microphone on, recording the main display                 |
| 3. Content selected, overlay open | Select a display and leave the recording overlay with its live preview open                                             |

For scenario 2, the CLI makes the recording repeatable:

```bash
bettercapture record --display main --duration 70s --name perf
sleep 5
scripts/measure-app.sh 60
```

Check the recording with `ffprobe` afterwards. Settings that didn't take effect make the numbers incomparable.

`scripts/measure-app.sh` samples `top` once per second, so it needs no extra permissions. Energy impact is the same number Activity Monitor shows. It also prints idle wake-ups; `top` reports almost none for BetterCapture, so they aren't in the table.

## Drill-down with Instruments

When a number moves, record a trace of the same scenario to see why:

```bash
xcrun xctrace record --template 'Time Profiler' --attach BetterCapture --time-limit 30s --output idle.trace
```

| Template        | Use it for                                                       |
| --------------- | ---------------------------------------------------------------- |
| `Time Profiler` | Where CPU time goes                                              |
| `Allocations`   | Allocations per second, transient allocations on capture queues  |
| `SwiftUI`       | View body re-evaluations, for example while the popover is open  |
| `Power Profiler`| Energy over time                                                 |
| `App Launch`    | Launch time, with `--launch -- /Applications/BetterCapture.app`  |
