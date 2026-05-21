# Research: Local-First Translation App (macOS)

**Date:** 2026-05-19
**Status:** Draft
**Researcher:** Claude Code

---

## Summary

Personal-use macOS translation app: text + voice (STT) input, broad language coverage (DeepL-like, 30+ pairs), runs entirely on local models (no SaaS fees, no rate limits, no API quotas), with output quality that reads naturally — not visibly machine-translated. Goal is **not** to beat DeepL commercially; goal is to stop paying SaaS for faithful translations.

The research reveals the problem is **already largely solved off-the-shelf**: combining an existing open-source macOS translator (Easydict or LLML) with Ollama running a recent translation-specialist LLM (Tower+ 9B from Unbabel) plus Lightning Whisper MLX for voice gets you ~90% of what DeepL produces, locally and free. A custom build is justifiable only if the goal is the building, not the outcome.

---

## Existing Solutions

| Name | Description | Pros | Cons | Relevance |
|------|-------------|------|------|-----------|
| **Easydict** ([tisfeng/Easydict](https://github.com/tisfeng/Easydict)) | Open-source macOS translator. OCR, hotkeys, multi-service: Apple Translate, Ollama, OpenAI, DeepL, Google, etc. | Mature, MIT-style, very flexible. Already integrates local Ollama models. Best UX of the open ones. | UI is dense; tuned for word-lookup as much as long-form translation. | **Very High** — likely covers the entire use case as-is |
| **LLML** ([watanabetoshinori/llml](https://github.com/watanabetoshinori/llml)) | LLM-powered translator for macOS. Backends: OpenAI, Ollama, Apple Translate. | Purpose-built for the user's exact goal (LLM + local). Simple. | Smaller community, fewer features than Easydict. | **Very High** |
| **Pot** ([pot-app/pot-desktop](https://github.com/pot-app/pot-desktop)) | Cross-platform (Tauri) translator with plugin system. | Extensible, multi-platform. | Mac UX less polished than Easydict; relies on plugins for local models. | High |
| **BarTranslate** ([thijmendam/BarTranslate](https://thijmendam.github.io/BarTranslate/)) | macOS menu-bar widget for translating clipboard content via hotkey. | Tiny, focused. | Wraps web translators by default; not a local-model solution out of the box. | Medium (UX reference) |
| **Apple Translation framework** ([developer.apple.com](https://developer.apple.com/documentation/translation/)) | First-party SwiftUI API since WWDC24. On-device CoreML models, **free**, no rate limit. macOS 14.4+. | Built-in. Free. No model management. SwiftUI-native. Truly offline. | Limited language pairs (~20). Models downloaded once per pair on first use. Quality is good-not-great vs. DeepL. SwiftUI-only (no UIKit/AppKit direct). | **High** as a free baseline / fast-path |
| **LibreTranslate / Argos Translate** | Self-hosted MT API and offline lib (OpenNMT-based). | Fully offline, 40–55 languages. | Quality clearly trails DeepL, especially for technical/legal/low-resource. BLEU significantly lower. | Medium — works but doesn't meet "doesn't feel AI-generated" |
| **Mozilla Bergamot / Firefox Translations** | WebAssembly NMT engines, in-browser. | Genuinely offline, fast, CPU-only. | ~17 production language pairs. Web-page-translation focus. Quality "more than adequate" but not DeepL-tier. | Medium |
| **Bob** | Closed-source macOS translator (App Store, paid updates). | Polished UX. | Not open-source. Paid. Doesn't meet "no SaaS" requirement. | Low (just inspiration) |

---

## Competitor / Market Analysis

### How others handle this

- **DeepL** — SaaS. Free web tier: 50K chars/month + 1 file/month. Free API: 500K chars/month, ~600 chars/min throttle, 429 errors above. Paid plans remove the cap. ([deepl docs](https://developers.deepl.com/docs/resources/usage-limits))
- **Google Translate** — SaaS. 133 languages. The accuracy/coverage benchmark for high-volume general translation.
- **Lara Translate, Smartling, SYSTRAN, Taia, Microsoft Translator** — all SaaS, all competing on enterprise/document features (file types, TMS integration, glossaries). None of them solve "local + free + unlimited."
- **Apple Translate** (built into macOS) — free + offline + Apple-grade, but **API-locked to SwiftUI** and limited language pairs. The hidden default for a lot of casual users on Mac.
- **Open-source local stack** — increasingly mature: Ollama + a translation-specialist or strong multilingual LLM, fronted by Easydict / LLML / Pot for UX.

### Dominant pattern

For "no SaaS, local, good quality" the 2026 pattern is:

```
[macOS UI wrapper (Easydict / LLML)]
        │
        ├──> Apple Translation framework (free, fast, decent quality, limited languages)
        │
        └──> Ollama serving a translation-specialist or multilingual LLM
                ├── Tower-Plus-9B (Unbabel) — current OSS SOTA for translation
                ├── Gemma 3 / Qwen 3 / Mistral Small 3.2 — strong generalists
                └── NLLB-200 — when you need 200-language breadth
```

For voice input: **Lightning Whisper MLX** (or MLX-Whisper) on Apple Silicon, piped into the translation step.

### What gets you "doesn't sound AI-generated"

Across 2026 benchmarks, the gap between MT and human-feeling output narrows when:
1. The model is **translation-specialist** (Tower+ explicitly trained for it) rather than a generic LLM.
2. You translate at **document/paragraph level** with instructions (register, audience, formality) — Tower+ supports this natively as "AI localization." ([Slator on Tower+](https://slator.com/from-ai-translation-to-ai-localization-with-unbabels-open-weight-tower/))
3. A **post-editing pass** by a strong general LLM (Claude Opus / Gemini / a local 30B+) catches idiom/register issues the MT model flattened. ([Slator: where AI translation struggles](https://slator.com/resources/ai-translation-struggles/))

### Novel angle (if you build something)

- **Two-pass pipeline native to the app**: Tower+ for accuracy → local LLM (Gemma 3 / Qwen 3) for idiom & register polish, with the second pass exposed as a toggle ("literal" vs. "natural"). No existing OSS app exposes this as a first-class UX.
- **Apple Translation framework as the zero-config default** with an "upgrade to local LLM" toggle for hard pairs. No app currently bridges the two cleanly.
- **Streaming voice transcribe + translate** as a macOS overlay (Spotlight-style hotkey) — Lightning Whisper MLX makes this realistic.

---

## Technical Feasibility

### Constraints

- **Disk/RAM**: Tower-Plus-9B at Q4 is ~5–6 GB; running it alongside Whisper-large needs ~12 GB RAM headroom comfortably. M-series Macs with 16 GB+ unified memory are fine; 8 GB is tight.
- **Apple Translation framework**: macOS 14.4+, SwiftUI-only, language list smaller than DeepL's (no PT-PT as a separate variant from PT-BR in some pairs).
- **Whisper STT latency**: Lightning Whisper MLX claims ~10× whisper.cpp; sub-second on M1+. Adequate for push-to-talk, not necessarily for true streaming dictation.
- **Privacy boundary**: fully local is achievable end-to-end. No telemetry needed.

### Dependencies

- **Models**: Tower-Plus-2B / 9B / 72B ([HuggingFace Unbabel](https://huggingface.co/Unbabel/Tower-Plus-9B)), or NLLB-200 for breadth.
- **Runtimes**: Ollama (easiest), llama.cpp (fastest CPU/Metal), MLX-LM (Apple-native, fastest on Apple Silicon for many models).
- **STT**: [Lightning Whisper MLX](https://github.com/mustafaaljadery/lightning-whisper-mlx), [MLX-Audio](https://github.com/Blaizzy/mlx-audio), or [whisper.cpp](https://github.com/ggml-org/whisper.cpp) with Core ML.
- **macOS app shell** (if building): SwiftUI + `MenuBarExtra` + `KeyboardShortcuts` (sindresorhus) for global hotkeys.

### Risks

- **Quality ceiling**: even Tower+ 9B doesn't match DeepL on every pair every time. For nuanced PT-PT (idiomatic register), expect occasional misses. The 72B closes most of the gap but needs 40+ GB RAM.
- **Reinvention**: Easydict + Ollama + Tower+ already exists as a working assembly. A custom app risks being a worse Easydict.
- **Maintenance**: keeping up with model releases (new Tower / Gemma / Qwen versions every few months) is real ongoing work.
- **Voice edge cases**: heavy accents, noisy input, code-switching — Whisper handles these unevenly even at `large-v3`.

### Verdict

**Feasible — but the question is whether to build vs. assemble.** Assembly (Easydict + Ollama + Tower-Plus-9B + Lightning Whisper MLX) likely meets the stated goal in an afternoon. Building a native SwiftUI app is a several-weekend project whose differentiation depends on the two-pass "natural" pipeline or a sharper UX.

---

## Key Takeaways

- **⚠️ Problem largely already solved.** The stated goal — "local, unlimited, faithful, not AI-sounding" — is achievable today by installing **Easydict + Ollama + `Unbabel/Tower-Plus-9B`** and adding **Lightning Whisper MLX** for voice. Try the off-the-shelf stack first before committing to building.
- **Build only if** (a) the building itself is the point, or (b) you want the two-pass "natural" pipeline that no existing OSS app exposes as a first-class feature.
- **Best model choice (2026)**: `Unbabel/Tower-Plus-9B` for translation-specialist quality on PT/EN/ES/FR/DE/IT (plus 20 others). 2B for low-RAM Macs, 72B if you have the headroom. ([HuggingFace](https://huggingface.co/Unbabel/Tower-Plus-9B))
- **Best STT**: Lightning Whisper MLX (10× whisper.cpp on Apple Silicon).
- **Free fast-path**: Apple Translation framework gives genuinely free, on-device translation for ~20 languages with zero model management — use as the default and fall back to local LLM for harder languages or "natural" mode.
- **Naturalness lever**: a second LLM pass for register/idiom polish ("rewrite this translation in fluent, idiomatic European Portuguese, no AI-isms") closes most of the visible-MT gap. Tower+ supports this via instructions at the document level natively.
- **Avoid**: LibreTranslate / Argos as the primary engine — quality is too far below DeepL for the "doesn't feel AI-generated" bar.
- **Reuse**: SwiftUI `MenuBarExtra` + `sindresorhus/KeyboardShortcuts` is the standard menu-bar pattern; copy from Easydict's UX rather than reinventing.

---

## Open Questions

- [ ] Are you happy installing **Easydict + Ollama** and testing Tower-Plus-9B before committing to building anything? (Lowest-effort path to "stop paying DeepL.")
- [ ] If building: target macOS-native (SwiftUI) or cross-platform (Tauri + Rust)? Native gets you Apple Translation + MLX cleanly; Tauri opens Linux/Windows later.
- [ ] How important is **document-level** translation (PDF, .docx, .srt) vs. snippets/clipboard? Document handling is where DeepL Pro still has a real edge.
- [ ] PT-PT specifically — is European Portuguese register a hard requirement? Most models default toward PT-BR; Tower+ distinguishes them explicitly.
- [ ] Voice latency target — push-to-talk (≥200 ms acceptable) or streaming (≤500 ms end-to-end)? Streaming is meaningfully harder.
- [ ] RAM budget on your Mac — drives the choice between Tower+ 2B / 9B / 72B and how much Whisper model size you can afford to keep resident.

---

## Sources

- [Best Offline AI Tools for Mac 2026 — embertype.com](https://embertype.com/blog/best-offline-ai-tools-mac/)
- [Build a Local AI Interpreter on macOS: 2026 Guide — freevoicereader.com](https://www.freevoicereader.com/blog/building-real-time-ai-interpreter-macos-2026)
- [LLML — github.com/watanabetoshinori/llml](https://github.com/watanabetoshinori/llml)
- [Easydict — github.com/tisfeng/Easydict](https://github.com/tisfeng/Easydict)
- [Pot — github.com/pot-app/pot-desktop](https://github.com/pot-app/pot-desktop)
- [BarTranslate](https://thijmendam.github.io/BarTranslate/)
- [Apple Translation framework — developer.apple.com](https://developer.apple.com/documentation/translation/)
- [Free, on-device translations with the Swift Translation API — polpiella.dev](https://www.polpiella.dev/swift-translation-api/)
- [Top 10 Open Source Alternatives to DeepL — femaleswitch.com](https://www.femaleswitch.com/directories/tpost/c8lhx2x031-top-10-open-source-alternatives-to-deepl)
- [LibreTranslate vs Google Translate — machinetranslation.com](https://www.machinetranslation.com/blog/libretranslate-vs-google-translate)
- [Project Bergamot — browser.mt](https://browser.mt/)
- [Mozilla local translation add-on — blog.mozilla.org](https://blog.mozilla.org/en/mozilla/local-translation-add-on-project-bergamot/)
- [NLLB-200 — Nature paper](https://www.nature.com/articles/s41586-024-07335-x)
- [NLLB-200 announcement — ai.meta.com](https://ai.meta.com/blog/nllb-200-high-quality-machine-translation/en-gb/)
- [MADLAD-400 / NLLB-200 / OPUS-MT comparison — spikeseed.ai](https://blog.spikeseed.ai/luxembourgish-translators/)
- [Tower-Plus-9B — huggingface.co/Unbabel/Tower-Plus-9B](https://huggingface.co/Unbabel/Tower-Plus-9B)
- [Tower-Plus-72B — huggingface.co/Unbabel/Tower-Plus-72B](https://huggingface.co/Unbabel/Tower-Plus-72B)
- [Tower+ paper — arxiv.org/abs/2506.17080](https://arxiv.org/html/2506.17080v1)
- [From AI Translation to AI Localization with Tower+ — Slator](https://slator.com/from-ai-translation-to-ai-localization-with-unbabels-open-weight-tower/)
- [Hello TowerLLM — unbabel.com](https://unbabel.com/hello-towerllm/)
- [Best LLM for Translation in 2026 — lingvanex.com](https://lingvanex.com/blog/what-is-the-best-llm-for-translation-in-2026/)
- [Machine Translation Benchmarks Leaderboard 2026 — awesomeagents.ai](https://awesomeagents.ai/leaderboards/translation-benchmarks-leaderboard/)
- [Where AI Translation Struggles in 2026 — Slator](https://slator.com/resources/ai-translation-struggles/)
- [What is AI translation in 2026 — RWS](https://www.rws.com/blog/what-is-ai-translation-in-2026/)
- [whisper.cpp — github.com/ggml-org/whisper.cpp](https://github.com/ggml-org/whisper.cpp)
- [Lightning Whisper MLX — github.com/mustafaaljadery/lightning-whisper-mlx](https://github.com/mustafaaljadery/lightning-whisper-mlx)
- [MLX-Audio — github.com/Blaizzy/mlx-audio](https://github.com/Blaizzy/mlx-audio)
- [Open-Source Speech-to-Text on macOS — whisperclip.com](https://whisperclip.com/blog/posts/open-source-speech-to-text-on-macos-whisper-cpp-aiko-and-more)
- [DeepL Usage and Limits — developers.deepl.com](https://developers.deepl.com/docs/resources/usage-limits)
- [DeepL Free tier launch — pricingsaas.com](https://pricingsaas.com/news/deepl/20251118/)
- [KeyboardShortcuts — github.com/sindresorhus/KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts)
- [Build a macOS menu bar utility in SwiftUI — nilcoalescing.com](https://nilcoalescing.com/blog/BuildAMacOSMenuBarUtilityInSwiftUI/)
