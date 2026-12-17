# ModelPeek notes

Facts the code relies on, checked against primary sources before coding (task B1).

## Sources checked
- ggml / llama.cpp source (tag b13151): `ggml/include/gguf.h` (`enum gguf_type`), `ggml/include/ggml.h` (`enum ggml_type`),
  `ggml/src/ggml-common.h` (block layouts and `static_assert` sizes), `ggml/src/ggml.c` (`type_traits`), `include/llama.h` (`enum llama_ftype`).
- GGUF spec: `docs/gguf.md` in the ggml-org/ggml repository (master, fetched 2026-12-17).
- safetensors format: README of huggingface/safetensors, "Format" section (main, fetched 2026-12-17).
- Apple: macOS SDK headers `QuickLookUI.framework/Headers/QLPreviewProvider.h` and `QLPreviewReply.h`, and Xcode 27.3's own
  "Quick Look Preview Extension" template (`TemplateInfo.plist` NSExtension block and `PreviewProvider.swift`).
  The UTImportedTypeDeclarations keys are the standard Info.plist keys (UTTypeIdentifier, UTTypeConformsTo, UTTypeTagSpecification).

## GGUF layout (little-endian)
- Header: magic `GGUF` (bytes 47 47 55 46), `uint32 version`, `uint64 tensor_count`, `uint64 metadata_kv_count`.
  v1 used `uint32` counts and string lengths: reported as unsupported.
  The spec says endianness cannot be read from the header; in practice a big-endian file's version bytes are swapped
  (3 reads as 0x03000000), which is the same heuristic gguf-py uses. Such files are reported as unsupported big-endian.
- String: `uint64 len` + UTF-8 bytes, no terminator.
- KV: string key, `uint32 value_type`, value. Array value: `uint32 item_type`, `uint64 count`, items (arrays may nest).
- Tensor info: string name, `uint32 n_dims` (ggml max 4), `uint64 dims[n_dims]`, `uint32 ggml_type`, `uint64 offset` (relative to the aligned data section).
- Data section begins at the next multiple of `general.alignment` (default 32). ModelPeek never reads it.

### GGUF value type ids (`enum gguf_type`)
| id | type | id | type |
|---|---|---|---|
| 0 | UINT8 | 7 | BOOL (1 byte) |
| 1 | INT8 | 8 | STRING |
| 2 | UINT16 | 9 | ARRAY |
| 3 | INT16 | 10 | UINT64 |
| 4 | UINT32 | 11 | INT64 |
| 5 | INT32 | 12 | FLOAT64 |
| 6 | FLOAT32 | | |

### Tensor type ids (`enum ggml_type`), block size and bytes per block, bits per weight = bytes*8/block
| id | name | block | bytes | bpw |
|---|---|---|---|---|
| 0 | F32 | 1 | 4 | 32 |
| 1 | F16 | 1 | 2 | 16 |
| 2 | Q4_0 | 32 | 18 | 4.5 |
| 3 | Q4_1 | 32 | 20 | 5 |
| 6 | Q5_0 | 32 | 22 | 5.5 |
| 7 | Q5_1 | 32 | 24 | 6 |
| 8 | Q8_0 | 32 | 34 | 8.5 |
| 9 | Q8_1 | 32 | 36 | 9 |
| 10 | Q2_K | 256 | 84 | 2.625 |
| 11 | Q3_K | 256 | 110 | 3.4375 |
| 12 | Q4_K | 256 | 144 | 4.5 |
| 13 | Q5_K | 256 | 176 | 5.5 |
| 14 | Q6_K | 256 | 210 | 6.5625 |
| 15 | Q8_K | 256 | 292 | 9.125 |
| 16 | IQ2_XXS | 256 | 66 | 2.0625 |
| 17 | IQ2_XS | 256 | 74 | 2.3125 |
| 18 | IQ3_XXS | 256 | 98 | 3.0625 |
| 19 | IQ1_S | 256 | 50 | 1.5625 |
| 20 | IQ4_NL | 32 | 18 | 4.5 |
| 21 | IQ3_S | 256 | 110 | 3.4375 |
| 22 | IQ2_S | 256 | 82 | 2.5625 |
| 23 | IQ4_XS | 256 | 136 | 4.25 |
| 24 | I8 | 1 | 1 | 8 |
| 25 | I16 | 1 | 2 | 16 |
| 26 | I32 | 1 | 4 | 32 |
| 27 | I64 | 1 | 8 | 64 |
| 28 | F64 | 1 | 8 | 64 |
| 29 | IQ1_M | 256 | 56 | 1.75 |
| 30 | BF16 | 1 | 2 | 16 |
| 34 | TQ1_0 | 256 | 54 | 1.6875 |
| 35 | TQ2_0 | 256 | 66 | 2.0625 |
| 39 | MXFP4 | 32 | 17 | 4.25 |
| 40 | NVFP4 | 64 | 36 | 4.5 |
| 41 | Q1_0 | 128 | 18 | 1.125 |
| 42 | Q2_0 | 64 | 18 | 2.25 |
| 43 | F8_E4M3 | 1 | 1 | 8 |

4, 5, 31-33, 36-38 are removed types. Unknown ids are shown as `type <id>` and excluded from the bits-per-weight average.
`general.file_type` maps to `enum llama_ftype` (e.g. 15 = Q4_K_M, 23 = IQ3_XXS, 32 = BF16); the full table is in `Summary.swift`.

## safetensors layout
- `uint64` little-endian N, then N bytes of UTF-8 JSON object, then the tensor bytes.
- Keys are tensor names mapping to `{"dtype", "shape", "data_offsets": [begin, end]}`; optional `"__metadata__"` is a string-to-string map.
- The header may be padded with trailing spaces (0x20). The reference implementation caps N at 100 MB; ModelPeek caps it at 16 MiB for previews.
- dtypes: BOOL, U8, I8, F8_E5M2, F8_E4M3, I16, U16, F16, BF16, I32, U32, F32, F64, I64, U64 (plus newer F4/F6 types; unknown ones are shown as-is).

## Quick Look preview extension (data-based)
- Principal class subclasses `QLPreviewProvider` and conforms to `QLPreviewingController`; implements
  `providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply`, returning
  `QLPreviewReply(dataOfContentType: .html, contentSize:) { reply in Data }`. Available macOS 12+.
- Extension Info.plist, `NSExtension` dict:
  - `NSExtensionPointIdentifier` = `com.apple.quicklook.preview`
  - `NSExtensionPrincipalClass` = `$(PRODUCT_MODULE_NAME).PreviewProvider`
  - `NSExtensionAttributes`: `QLIsDataBasedPreview` = YES, `QLSupportedContentTypes` = [type identifiers], `QLSupportsSearchableItems` = NO.
- Extension entitlements: `com.apple.security.app-sandbox` = true, `com.apple.security.files.user-selected.read-only` = true
  (the system extends read access to the previewed file to the extension).
- The extension must be embedded in a host app (`Contents/PlugIns/*.appex`); the system registers it when the app is
  launched once / registered with LaunchServices. Users can toggle it in System Settings > General > Login Items & Extensions > Quick Look.

## File type declarations
- On this machine `mdls` reports `dyn.*` types for both `.gguf` and `.safetensors`, and no app declares either extension,
  so a Quick Look extension cannot target them until some app declares a type.
- We do not own either format, so the host app declares them as **imported** types (`UTImportedTypeDeclarations`):
  - `io.github.modelpeek.gguf`: conforms to `public.data`, filename extension `gguf`.
  - `io.github.modelpeek.safetensors`: conforms to `public.data`, filename extension `safetensors`.
  The extension lists these two in `QLSupportedContentTypes`. If another app declares an exported type for the same extension,
  that one wins; the fix is to add its identifier to `QLSupportedContentTypes` (see Known gaps in the README).

## Install check (B9) findings
- After `make install`, `mdls -name kMDItemContentType` on a freshly written `.gguf` / `.safetensors` file reports
  `io.github.modelpeek.gguf` / `io.github.modelpeek.safetensors`, so the imported declarations are picked up.
  Files on an external volume can still show a cached `dyn.*` value in Spotlight metadata; Quick Look resolves the
  type through LaunchServices by extension and previews them anyway.
- First install showed the extension registered from `build/…/ModelPeek.app`, not from `~/Applications`:
  Xcode registers every app it builds with LaunchServices. Fix: `make install` now runs `pluginkit -r` and
  `lsregister -u` on the build copy, then `pluginkit -mAvvv` shows the `~/Applications` path.
- The ad-hoc signed, sandboxed extension loads and reads the previewed file (including a 1.85 GB file on an external
  volume) with only `app-sandbox` + `files.user-selected.read-only`; no extra entitlements were needed.
- `qlmanage -p -o <dir>` (write preview to disk) crashes inside ExtensionFoundation ("key cannot be nil") for any
  app-extension previewer, including Apple's own IPS preview extension, so it cannot be used to test data-based
  extensions. Use `qlmanage -p <file>` (opens a preview window) instead.
