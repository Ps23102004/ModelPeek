# Build log

Times are local wall-clock (HH:MM:SS) on the build day.

| Task | Start | End | Done-check | Fix rounds | Notes |
|---|---|---|---|---|---|
| B1 | 15:01:10 | 15:05:28 | pass (first try) | 0 | Facts from local llama.cpp b13151 source, ggml gguf.md, safetensors README, macOS SDK headers and Xcode 27.3 QL template |
| B2 | 15:07:44 | 15:09:00 | pass (first try) | 0 | swift build + swift test (1 placeholder test) pass |

## Deviations from the plan
- The fixture writers (GGUFBuilder, SafetensorsBuilder, SampleModels) live in Sources/ModelHeaderKit/FixtureBuilder.swift instead of only in the test target, because the CLI `make-fixture` command needs them and an executable cannot import a test target. Tests/ModelHeaderKitTests/FixtureBuilder.swift holds the test-only fixtures.
