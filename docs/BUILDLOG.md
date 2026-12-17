# Build log

Times are local wall-clock (HH:MM:SS) on the build day.

| Task | Start | End | Done-check | Fix rounds | Notes |
|---|---|---|---|---|---|
| B1 | 15:01:10 | 15:05:28 | pass (first try) | 0 | Facts from local llama.cpp b13151 source, ggml gguf.md, safetensors README, macOS SDK headers and Xcode 27.3 QL template |
| B2 | 15:07:44 | 15:09:00 | pass (first try) | 0 | swift build + swift test (1 placeholder test) pass |
| B3 | 15:09:16 | 15:10:53 | pass (first try) | 0 | 15 GGUF tests: every value type, nested array, 100k string array counted (8 kept), 5 mixed tensors, exact params/histogram/bpw. Summary.swift and the safetensors reader code were written here too because the summary needs both |
| B4 | 15:11:07 | 15:11:19 | pass after 1 fix | 1 | 8 safetensors tests; first run failed to compile (Swift type-checker timeout on one #expect arithmetic expression), split the expression |
| B5 | 15:12:22 | 15:12:42 | pass (first try) | 0 | 32 malformed-input tests incl. every-offset truncation loops (GGUF and safetensors), UInt64.max lengths/counts, overflow, invalid JSON/UTF-8, deep nesting, 5,000 seeded random/mutated inputs, each case timed < 1 s, peak RSS < 512 MB. The memory test was tightened (re-running the lying-length cases itself) before the check was counted, not after a failure |
| B6 | 15:13:19 | 15:13:33 | pass after 1 fix | 1 | 8 renderer tests; first run failed because one test expected "139.8 K" while the formatter (and another test) use "140 K" for 3-digit values; fixed the test expectation |
| B7 | 15:13:54 | 15:14:34 | pass (first try) | 0 | Acceptance commands 2-5 pass. Extra read-only checks: llama.cpp `llama-gguf` reads the make-fixture GGUF without error; six real GGUF/safetensors files (up to 22 GB) parse in 0.01-0.5 s (debug build) with 9-20 MB peak RSS |
| B8 | 15:15:27 | 15:16:07 | pass (first try) | 0 | `make build` (xcodegen + xcodebuild -jobs 4, Release) succeeds; app and appex signed ad hoc (Signature=adhoc), appex embedded at Contents/PlugIns/ModelPeekPreview.appex with sandbox + user-selected read-only entitlements. Afterwards set CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO so Release builds do not carry get-task-allow (rebuilt, check still passes) |
| B7-fix | 15:16:56 | 15:17:27 | pass after 2 test fixes | 1 | Security review fix (terminal escape injection in CLI text mode): text output moved to ModelHeaderKit/TextRenderer.swift; every file-derived string goes through Format.terminalSafe (C0 incl. \n/\t/\r, DEL, C1, bidi marks -> visible escapes); error messages too. 4 new tests. While testing found and fixed a real bug: a CRLF in the chat template was one Swift Character, so template lines did not split. HTML path was already escaped; JSONEncoder escapes C0 (checked by test) but passes DEL/C1/bidi through as valid JSON |
| B9 | 15:17:40 | 15:32:12 | pass after 1 fix | 1 | `make install` + `pluginkit -m` lists the extension; `qlmanage -p` renders the fixture GGUF, fixture safetensors and a real 1.85 GB GGUF (window up ~0.85 s after launching qlmanage). Fix: the build-dir copy was the registered one, Makefile now unregisters it. `qlmanage -p -o` crashes for every extension-based previewer (Apple ones too), documented in NOTES |

## Deviations from the plan
- The fixture writers (GGUFBuilder, SafetensorsBuilder, SampleModels) live in Sources/ModelHeaderKit/FixtureBuilder.swift instead of only in the test target, because the CLI `make-fixture` command needs them and an executable cannot import a test target. Tests/ModelHeaderKitTests/FixtureBuilder.swift holds the test-only fixtures.
- Added Sources/ModelHeaderKit/TextRenderer.swift (not in the plan layout) so the CLI text output and its terminal sanitizer can be unit-tested; requested by an automated security review after B8.
