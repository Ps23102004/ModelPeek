# ModelPeek

Quick Look for local AI model files: select a `.gguf` or `.safetensors` file in Finder, press Space, and see what it is.

> Demo gif: _placeholder_. A 5-10 s Finder recording (select the bundled fixture, press Space) is still to be recorded.

ModelPeek reads only the file header, so a 40 GB model previews as fast as a 100 KB one, and the parser is written to
reject malformed or hostile files with an error instead of crashing (see "Known limitations"). The same parser ships as a Swift package (`ModelHeaderKit`) and a small CLI (`modelpeek`).

## Screenshots

| Light | Dark |
|---|---|
| ![Preview, light mode](docs/screenshots/preview-light.png) | ![Preview, dark mode](docs/screenshots/preview-dark.png) |

These two are the extension's HTML (`modelpeek mp-demo.gguf --html`) rendered in a headless browser.
[`docs/screenshots/quicklook-safetensors.png`](docs/screenshots/quicklook-safetensors.png) is the real Quick Look window
(`qlmanage -p`) showing the bundled safetensors fixture.

## What it shows

- Format and version, model name, architecture, file-type / quantization label (e.g. `Q4_K_M`)
- Parameter count (sum over tensors of the product of their dimensions) and tensor count
- Tensor-type mix: tensors, parameters, share and bits per weight per type, plus the average bits per weight
- Context length, embedding size, layer count, vocab size, tokenizer model
- The embedded chat template, in a scrollable block
- File size and the full raw metadata list (long values clipped to 512 characters; large arrays show their length and first 8 items)

What it deliberately does not do: load tensor data, estimate memory or "will it fit", render or run the chat template,
download anything, talk to Hugging Face, or edit files. There is no network access at all.

## Install (build from source)

Requires macOS 14+, Xcode 16 or newer and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
git clone https://github.com/Ps23102004/ModelPeek.git
cd ModelPeek
make install      # builds, copies ModelPeek.app to ~/Applications, registers the extension
```

Then check **System Settings > General > Login Items & Extensions > Quick Look** and make sure ModelPeek is on.
Select a `.gguf` or `.safetensors` file in Finder and press Space. `make uninstall` removes the app and its registration.

There is no notarized download. The app is signed ad hoc ("sign to run locally") because notarization needs a paid
Apple Developer account; a downloaded ad-hoc build would be blocked by Gatekeeper, so building from source is the
supported way to install it.

## CLI

```sh
swift run modelpeek make-fixture /tmp/mp-demo.gguf   # writes a tiny valid sample model (also .safetensors)
swift run modelpeek /tmp/mp-demo.gguf                # readable summary
swift run modelpeek /tmp/mp-demo.gguf --json         # machine-readable
swift run modelpeek /tmp/mp-demo.gguf --html         # the same page the Quick Look extension shows
```

Sample output for the bundled fixture:

```
ModelPeek Demo Tiny
  format        GGUF v3
  architecture  llama
  parameters    140 K (139776)
  quantization  Q4_K_M  (avg 5.57 bits/weight)
  file size     99 KB
  context       4096
  embedding     256
  layers        1
  vocab         32
  tokenizer     llama
  tensors       5

Tensor types
  Q4_K      2 tensors     73.7 K    52.7%   4.50 bits/weight
  Q6_K      1 tensor      65.5 K    46.9%   6.56 bits/weight
  F32       2 tensors     512       0.4%    32.00 bits/weight
...
```

Unreadable files exit with status 1 and a one-line error, e.g. `modelpeek: mp-bad.gguf: not a GGUF or safetensors file`.
Strings from the file are escaped before they reach the terminal (control characters, bidi overrides), so a crafted
file cannot inject terminal escape sequences.

## Using ModelHeaderKit

```swift
// Package.swift: .package(url: "https://github.com/Ps23102004/ModelPeek.git", branch: "main")
// target dependency: .product(name: "ModelHeaderKit", package: "ModelPeek")
import ModelHeaderKit

let summary = try ModelSummary.load(contentsOf: URL(fileURLWithPath: "model.gguf"))
print(summary.architecture ?? "?", Format.count(summary.parameterCount), summary.quantization ?? "?")
for t in summary.typeHistogram { print(t.type, Format.percent(t.share)) }
let html = HTMLRenderer.render(summary)   // self-contained page, every file string escaped
```

Lower-level access: `GGUFReader.read(_:)` and `SafetensorsReader.read(_:)` over a `ByteReader`.

## Known limitations

These come from an independent code review and are being fixed:
- The "8 items kept" limit applies per array, so deeply nested arrays in a crafted file can keep far more values than intended.
- A safetensors header close to the 100 MB cap is copied and parsed several times, so memory use can spike.
- A single string over 1 MiB makes the whole preview fail instead of being clipped.
- JSON output escapes ASCII control characters but passes DEL, C1 and bidi characters through unchanged.
- The Finder Space-bar preview has not been checked by hand on every macOS version, and the demo gif is a placeholder.

## Safety design

- **Header-only reads.** A buffered `ByteReader` reads the ranges the parser asks for from a file handle; tensor data is never read and the file is never loaded whole.
- **No trust in length fields.** Every length and count is checked against a limit and against the bytes actually left in the file before anything is allocated or looped over. Lying files give a typed `ModelHeaderError` instead of a crash. The limits bound memory and time but are not tight: a crafted file of a few tens of MB can still make the parser keep or visit millions of values, and a safetensors header (up to 100 MB) is held in memory several times.
- **Escaped output.** The HTML page has inline CSS only: no script, no images, no remote resources, and every value from the file is HTML-escaped. CLI text output escapes control and bidi characters.
- **Sandboxed extension.** The Quick Look extension runs in the App Sandbox with read access only to the file being previewed.
- **Tests.** 67 tests, including truncation at every byte offset, `UInt64.max` lengths and counts, overflowing shapes, invalid JSON and UTF-8, deep nesting and 5,000 seeded random and mutated files, with time and memory bounds asserted per case (a generous 512 MB ceiling for the largest ones, not a tight limit).

| Limit | Value |
|---|---|
| Longest string kept (`maxStringLength`) | 1 MiB |
| All metadata strings together (`maxTotalStringBytes`) | 64 MiB |
| Array items kept per array (`maxArrayItemsKept`) | 8 (the rest are counted and skipped) |
| Array items visited per file (`maxArrayItemsVisited`) | 20,000,000 |
| Array nesting depth (`maxArrayDepth`) | 8 |
| Metadata entries (`maxMetadataCount`) | 4,096 |
| Tensors (`maxTensorCount`) | 200,000 |
| Dimensions per GGUF tensor (`maxTensorDims`) | 4 |
| safetensors JSON header (`maxSafetensorsHeader`) | 100 MB |

## Format support

| Format | Status |
|---|---|
| GGUF v3, little-endian | Supported: all 13 metadata value types, nested arrays, tensor infos, all current ggml tensor types |
| GGUF v2, little-endian | Supported |
| GGUF v1, big-endian GGUF | Rejected with a clear "unsupported" error |
| safetensors | Supported: `__metadata__` and per-tensor dtype/shape |

Known gaps:
- safetensors headers carry no architecture, context length or tokenizer (those live in `config.json`), so those fields show "—".
- Parameter counts for packed quantized safetensors (e.g. MLX 4-bit stored as `U32`) count the packed elements, not the logical weights.
- Split GGUF files (`-00001-of-00003`) are previewed one shard at a time.
- If another installed app exports its own type for `.gguf` or `.safetensors`, Finder may use that type instead; add its identifier to `QLSupportedContentTypes` in `PreviewExtension/Info.plist`.

## Development

```sh
make test         # swift test
make build        # xcodegen + xcodebuild, ad-hoc signed, output in build/
```

Layout: `Sources/ModelHeaderKit` (parser, summary, renderers; no dependencies, no UI imports), `Sources/modelpeek` (CLI),
`App` (host app), `PreviewExtension` (Quick Look extension), `project.yml` (XcodeGen). Notes on the formats and the
Quick Look setup are in [`docs/NOTES.md`](docs/NOTES.md).

## License

MIT, see [LICENSE](LICENSE).
