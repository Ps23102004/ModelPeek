# Acceptance results

Run from the repo root on macOS 27.2 (Apple silicon), Xcode 27.3, Swift 6.4.4, offline, on 2026-12-17.
Output is pasted as produced; SwiftPM build-progress lines are trimmed and the home directory is shown as `~`.

| # | Criterion | Result |
|---|---|---|
| 1 | `swift test`: exit 0, at least 40 tests | PASS (67 tests) |
| 2 | fixture GGUF prints architecture, parameter count, quant histogram | PASS |
| 3 | `--json` is valid JSON | PASS (0) |
| 4 | safetensors `--html` has no `<script` | PASS (0) |
| 5 | 64 random bytes: non-zero exit, one-line error, no crash | PASS (exit 1) |
| 6 | `make build` | PASS |
| 7 | `make install` + `pluginkit` lists the extension (one line) | PASS |
| 8 | `mdls` shows the declared type, not `dyn.*` | PASS |
| re-run | After the review fixes: criteria 1 to 6 re-run and PASS (73 tests, `--json` valid, 0 `<script`, exit 1, `make build` exit 0) | 7, 8 and manual not re-run: the extension sources are unchanged, so the installed app still carries the parser from before the fixes |
| manual | Finder: select file, press Space, preview in under 1 s | Not run (developer check). `qlmanage -p` showed the preview for both fixtures and a real 1.85 GB GGUF, window up about 0.85 s after launching `qlmanage`. |

```
$ swift test 2>&1 | tail -3
✔ Test parameterCountIsExact() passed after 0.754 seconds.
✔ Suite GGUFTests passed after 0.755 seconds.
✔ Test run with 67 tests in 5 suites passed after 0.755 seconds.
```

```
$ swift run modelpeek make-fixture /tmp/mp-demo.gguf && swift run modelpeek /tmp/mp-demo.gguf
Build complete! (0.35 sec)
wrote /tmp/mp-demo.gguf (98720 bytes)
[1 / 1]
Build complete! (0.32 sec)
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

Chat template
  {% for message in messages %}<|{{ message['role'] }}|>
  {{ message['content'] }}<|end|>
  {% endfor %}{% if add_generation_prompt %}<|assistant|>
  {% endif %}

Metadata (14)
  general.architecture [string] = llama
  general.name [string] = ModelPeek Demo Tiny
  general.file_type [uint32] = 15
  general.alignment [uint32] = 32
  llama.context_length [uint32] = 4096
  llama.embedding_length [uint32] = 256
  llama.block_count [uint32] = 1
  llama.attention.head_count [uint32] = 4
  llama.rope.freq_base [float32] = 10000.0
  tokenizer.ggml.model [string] = llama
  tokenizer.ggml.tokens [array<string>] = [32 × string] "<unk>", "<s>", "</s>", "tok0", "tok1", "tok2", "tok3", "tok4", …
  tokenizer.ggml.bos_token_id [uint32] = 1
  tokenizer.ggml.eos_token_id [uint32] = 2
  tokenizer.chat_template [string] = {% for message in messages %}<|{{ message['role'] }}|>\n{{ message['content'] }}<|end|>\n{% endfor %}{% if add_generation_prompt %}<|assistant|>\n{% endif %}
```

```
$ swift run modelpeek /tmp/mp-demo.gguf --json | python3 -m json.tool > /dev/null ; echo $?
Build complete! (0.20 sec)
0
```

```
$ swift run modelpeek make-fixture /tmp/mp-demo.safetensors && swift run modelpeek /tmp/mp-demo.safetensors --html | grep -c "<script"
Build complete! (0.19 sec)
wrote /tmp/mp-demo.safetensors (1902 bytes)
[1 / 1]
Build complete! (0.35 sec)
0
```

```
$ head -c 64 /dev/urandom > /tmp/mp-bad.gguf && swift run modelpeek /tmp/mp-bad.gguf ; echo $?
Build complete! (0.20 sec)
modelpeek: mp-bad.gguf: not a GGUF or safetensors file
1
```

```
$ make build
xcodebuild -project ModelPeek.xcodeproj -scheme ModelPeek -configuration Release \
		-derivedDataPath build -jobs 2 -quiet build
--- xcodebuild: WARNING: Using the first of multiple matching destinations:
{ platform:macOS, arch:arm64, id:<device-id>, name:My Mac }
{ platform:macOS, arch:x86_64, id:<device-id>, name:My Mac }
{ platform:macOS, name:Any Mac }
test -d "build/Build/Products/Release/ModelPeek.app/Contents/PlugIns/ModelPeekPreview.appex"
codesign --verify --deep "build/Build/Products/Release/ModelPeek.app"
```

```
$ make install && pluginkit -m -p com.apple.quicklook.preview | grep -i modelpeek
xcodebuild -project ModelPeek.xcodeproj -scheme ModelPeek -configuration Release \
		-derivedDataPath build -jobs 2 -quiet build
--- xcodebuild: WARNING: Using the first of multiple matching destinations:
{ platform:macOS, arch:arm64, id:<device-id>, name:My Mac }
{ platform:macOS, arch:x86_64, id:<device-id>, name:My Mac }
{ platform:macOS, name:Any Mac }
test -d "build/Build/Products/Release/ModelPeek.app/Contents/PlugIns/ModelPeekPreview.appex"
codesign --verify --deep "build/Build/Products/Release/ModelPeek.app"
mkdir -p "~/Applications"
rm -rf "~/Applications/ModelPeek.app"
cp -R "build/Build/Products/Release/ModelPeek.app" "~/Applications/"
# Xcode registers the copy in build/ too; drop it so Quick Look uses the installed one.
pluginkit -r "build/Build/Products/Release/ModelPeek.app/Contents/PlugIns/ModelPeekPreview.appex"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "build/Build/Products/Release/ModelPeek.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f -R "~/Applications/ModelPeek.app"
pluginkit -a "~/Applications/ModelPeek.app/Contents/PlugIns/ModelPeekPreview.appex"
open -g -j "~/Applications/ModelPeek.app"
qlmanage -r >/dev/null 2>&1
qlmanage -r cache >/dev/null 2>&1
     io.github.modelpeek.ModelPeek.Preview(0.1.0)
```

```
$ mdls -name kMDItemContentType /tmp/mp-demo.gguf
kMDItemContentType = "io.github.modelpeek.gguf"
```
