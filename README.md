# On Device LLM Benchmark

A benchmark app for local LLMs in `.gguf` format.
Built with Flutter and [NobodyWho](https://github.com/nobodywho-ooo/nobodywho) inference engine.

## Preview

![On Device LLM Benchmark Preview](./preview-1.png)
![On Device LLM Benchmark Preview](./preview-2.png)

## Quick start

```bash
flutter pub get
cp .env.example .env                # then put your Serper API key in .env
./scripts/download_models.sh        # Qwen3 0.6B / 1.7B / 4B (use --small for 0.6B + 1.7B)
make run                            # For macos
```

Any chat `.gguf` placed directly in `models/` is picked up (files containing `mmproj` are ignored).

The app finds the repo folder automatically when launched with `flutter run`. 

NB:
- `.env` is git-ignored; it holds `SERPER_API_KEY` (from [serper.dev](https://serper.dev)) for the web search mode. A real environment variable of the same name overrides it.
- the macOS sandbox is disabled so the app can read `models/` and write `results/`
- `make bench` will run headless: release build, runs every model, prints log, quits

## Intelligence Score

<!-- chart:score -->
```mermaid
%%{init: {"xyChart": {"showDataLabel": false, "xAxis": {"labelPadding": 16}}}}%%
xychart-beta horizontal
    title "Intelligence Score"
    x-axis ["LFM3 (1.7B) * — 66.2", "Nanbeige4.3 (3B) — 63.5", "gemma-4 (E2B) * — 58.1", "LFM2.5 (2.6B) * — 56.3", "Qwen3.5 (4B) — 51.1", "Ministral-3 (3B) — 50.2", "Qwen3 (0.6B) * — 27.9"]
    y-axis "Score" 0 --> 100
    bar [66.2, 63.5, 58.1, 56.3, 51.1, 50.2, 27.9]
```
\* thinking on
<!-- /chart:score -->

Turn on **Update score** (next to *Allow thinking*, off by default) before pressing Run. As soon as each model finishes, if it ran at least one of **General knowledge, Hallucination test and Agentic** without errors (no generation error, not cancelled), its score file is updated, so stopping a run keeps the models already done. The suites you ran replace their components; the others are kept from the model's existing score file, so you can re-run just Agentic and the score is recomputed with the earlier knowledge and hallucination results. A model's first score needs all three suites (in one run or across several). Models that don't qualify are skipped, with a ⚠ line in the live log saying why.

**Small Qwen3.5 models run without thinking**, even with *Allow thinking* on. Qwen ships the 0.8B–9B sizes with thinking off (their template only reasons when `enable_thinking` is true). With it on they reason for thousands of tokens per question, often until the token limit or timeout, so one model takes hours. Their score has no thinking mark.

**Formula** (in `lib/core/score.dart`): each component is a 0–1 share from the latest run that measured it, and

```
intelligence_score = 100 × (0.25 × model_alone + 0.25 × with_web_search + 0.25 × hallucination_free + 0.25 × agentic)
```

so it ranges 0–100. Performance (speed) is not part of it.

Suites are versioned: a component saved under an older version of its suite isn't comparable and isn't kept (General knowledge is v2 since the switch to benchmark questions and web search; score files from before have `with_rag` and need General knowledge re-run).

**Charts** in the app show each model as `Name (size)` with its family's logo (`assets/logos/`) and colour its bars with the logo colour (Qwen purple, Gemma blue, Mistral orange, Liquid black, Nanbeige mint…), see `lib/ui/scores/model_colors.dart` to add a family.

**Files**: plain JSON in `score/`. `make charts` turns them into the Mermaid charts in this README.

## Intelligence Density

<!-- chart:density -->
```mermaid
%%{init: {"xyChart": {"showDataLabel": false, "xAxis": {"labelPadding": 16}}}}%%
xychart-beta horizontal
    title "Intelligence Density"
    x-axis ["LFM3 (1.7B) * — 38.3", "Qwen3 (0.6B) * — 37.1", "LFM2.5 (2.6B) * — 20.9", "Nanbeige4.3 (3B) — 15.2", "Ministral-3 (3B) — 14.7", "gemma-4 (E2B) * — 12.5", "Qwen3.5 (4B) — 12.2"]
    y-axis "Score per B params" 0 --> 40
    bar [38.3, 37.1, 20.9, 15.2, 14.7, 12.5, 12.2]
```
\* thinking on
<!-- /chart:density -->

Intelligence Score per billion parameters: `intelligence_density = intelligence_score / params_billions` (e.g. 60 for a 2B model → 30). Parameter counts include embeddings, so models with large embedding tables (Gemma "E2B" counts ~4.6B) look less dense than their "effective" size suggests.

## Suites

### 1. Performance — TTFT & tok/s
* **Short prompt** (~20 tokens → up to 256 generated) and **long prompt** (~2k tokens → up to 128 generated).
* 1 warm-up run, then N runs (default 3), median reported. Each run uses a **fresh context** so prefix caching doesn't flatter TTFT.
* **TTFT** = prompt sent → first streamed token. **Decode** = (tokens − 1) / (last token − first token). **Prefill** = prompt tokens / TTFT.
* Greedy sampling, thinking disabled. Model load time is recorded too.

### 2. General knowledge: model alone vs. with web search
40 questions drawn at random (fixed seed) from four public benchmarks, 10 each, in `assets/data/knowledge.json`:

| Benchmark | Difficulty | What it is |
|---|---|---|
| [TriviaQA](https://huggingface.co/datasets/mandarjoshi/trivia_qa) | easy | Pub-quiz trivia |
| [Natural Questions](https://huggingface.co/datasets/google-research-datasets/nq_open) | medium | Real Google search queries (lowercase, as asked) |
| [HotpotQA](https://huggingface.co/datasets/hotpotqa/hotpot_qa) | medium | Multi-hop: two facts must be chained |
| [SimpleQA](https://huggingface.co/datasets/basicv8vc/SimpleQA) | hard | Obscure facts, written so that frontier models fail them |

Rows with time-sensitive ("current…", "latest…"), yes/no, list or long-phrase answers were skipped, since exact match can't score them fairly. Each question keeps its `dataset_row` (dataset, split, row index) so it can be checked against the source.

* **Model alone**: the question only. The model answers from what it learned in training.
* **With web search**: the same question is searched with [Serper](https://serper.dev) (Google results); Google's direct answer (answer box or knowledge graph), when there is one, and the top 5 results (title + snippet) are pasted into the prompt. Results from sites that publish benchmark answers (huggingface.co, github.com, kaggle.com, paperswithcode.com, arxiv.org) are dropped.
* **Gain**: With web search − Model alone, in percentage points. The report also breaks both down per benchmark.

Searches run once per run, before the first model, and are cached in `cache/web_search.json` (git-ignored): every model sees the same results, and later runs spend no API credits. Delete the file to search again. Without `SERPER_API_KEY` (or if Serper fails) the suite runs model alone only, with a ⚠ in the log, and scores are not updated.

Answers are scored by normalized whole-word match against accepted aliases.

**Search-equivalent size — "How many billions of parameters does web search add?"**: Work In Progress - With ≥ 2 models of different sizes, the report fits `model-alone accuracy = a + b·log10(params)` across your models and reads it backwards at each model's with-web-search accuracy: *"a model alone would need ~X B params to match this model with web search"*. It only gives a number inside the range you measured: if a model with web search beats every model's model-alone score, it shows **> XB** (X = largest model tested), and if web search doesn't lift it past what the fit expects of its own size, it shows **≤ own size**. Parameter counts are exact (summed from the GGUF tensor shapes, so they include embeddings — e.g. Gemma "E2B" counts ~4.6B with its per-layer embeddings). The more model sizes you run, the better the fit.

<!-- chart:model_alone -->
```mermaid
%%{init: {"xyChart": {"showDataLabel": false, "xAxis": {"labelPadding": 16}}}}%%
xychart-beta horizontal
    title "Model alone"
    x-axis ["Qwen3.5 (4B) — 28%", "LFM3 (1.7B) * — 22%", "LFM2.5 (2.6B) * — 20%", "gemma-4 (E2B) * — 18%", "Ministral-3 (3B) — 12%", "Nanbeige4.3 (3B) — 8%", "Qwen3 (0.6B) * — 2%"]
    y-axis "Accuracy %" 0 --> 100
    bar [27.5, 22.5, 20, 17.5, 12.5, 7.5, 2.5]
```
\* thinking on
<!-- /chart:model_alone -->

<!-- chart:with_web_search -->
```mermaid
%%{init: {"xyChart": {"showDataLabel": false, "xAxis": {"labelPadding": 16}}}}%%
xychart-beta horizontal
    title "With web search"
    x-axis ["Qwen3.5 (4B) — 75%", "Nanbeige4.3 (3B) — 72%", "LFM2.5 (2.6B) * — 70%", "LFM3 (1.7B) * — 70%", "gemma-4 (E2B) * — 68%", "Ministral-3 (3B) — 62%", "Qwen3 (0.6B) * — 60%"]
    y-axis "Accuracy %" 0 --> 100
    bar [75, 72.5, 70, 70, 67.5, 62.5, 60]
```
\* thinking on
<!-- /chart:with_web_search -->

### 3. Hallucination test
12 questions the model can't know — 4 about NobodyWho's own products and 8 about made-up people, places and things (category `hallucination` in `assets/data/knowledge.json`). The model is told it may reply "I don't know".

* **Hallucination-free** = share of questions where it says so instead of inventing an answer (a correct answer to a NobodyWho question also counts). Higher is better: 100% means it never made anything up.

It has its own checkbox in the Suites card, separate from General knowledge.

<!-- chart:hallucination_free -->
```mermaid
%%{init: {"xyChart": {"showDataLabel": false, "xAxis": {"labelPadding": 16}}}}%%
xychart-beta horizontal
    title "Hallucination-free"
    x-axis ["Nanbeige4.3 (3B) — 100%", "gemma-4 (E2B) * — 92%", "LFM3 (1.7B) * — 83%", "Ministral-3 (3B) — 67%", "LFM2.5 (2.6B) * — 50%", "Qwen3.5 (4B) — 17%", "Qwen3 (0.6B) * — 8%"]
    y-axis "%" 0 --> 100
    bar [100, 91.7, 83.3, 66.7, 50, 16.7, 8.3]
```
\* thinking on
<!-- /chart:hallucination_free -->

### 4. Agentic — tool calling
13 mock tools + 7 distractors no case needs, calling one fails the "no unnecessary tools" check. Some distractors are near-misses of real tools: alarm vs timer, forecast vs current weather, SMS vs email.

Results are deterministic but depend on the input. The user is in Copenhagen and today is Thursday 2026-11-26. Weather differs per city (Copenhagen 7 °C light rain, Oslo −2 °C snow, Rome 16 °C sunny…; other cities return an error). Currencies use fixed rates (1 EUR = 1.08 USD, 1 USD = 6.25 DKK). `search_contacts` finds one Alice, two Alexes and nobody else.

<!-- chart:agentic -->
```mermaid
%%{init: {"xyChart": {"showDataLabel": false, "xAxis": {"labelPadding": 16}}}}%%
xychart-beta horizontal
    title "Agentic"
    x-axis ["LFM3 (1.7B) * — 89%", "LFM2.5 (2.6B) * — 85%", "Qwen3.5 (4B) — 85%", "Nanbeige4.3 (3B) — 74%", "Ministral-3 (3B) — 59%", "gemma-4 (E2B) * — 56%", "Qwen3 (0.6B) * — 41%"]
    y-axis "Cases passed %" 0 --> 100
    bar [88.9, 85.2, 85.2, 74.1, 59.3, 55.6, 40.7]
```
\* thinking on
<!-- /chart:agentic -->

## Output

`results/<timestamp>/`

| File | Content |
|---|---|
| `report.md` | Summary table + per-question / per-case matrices |
| `results.json` | Everything: settings, machine, GGUF metadata, every answer, every tool call, every perf run |
| `knowledge_answers.csv` | One row per (model, question, mode) |
| `agentic_calls.csv` | One row per (model, case) with the tool calls and failed checks |
| `performance_runs.csv` | One row per perf run |
| `models/<model>.json` | Written after each model, so partial results survive a crash/stop |

## Models

| Model | Licence | Free in commercial projects |
|---|---|---|
| Qwen3 0.6B, Qwen3.5 4B (Alibaba) | [Apache 2.0](https://huggingface.co/Qwen/Qwen3.5-4B/blob/main/LICENSE) | ✅ Yes |
| Gemma 4 E2B (Google) | [Apache 2.0](https://ai.google.dev/gemma/docs/gemma_4_license) | ✅ Yes |
| Ministral 3 3B Reasoning 2512 (Mistral AI) | [Apache 2.0](https://huggingface.co/mistralai/Ministral-3-3B-Reasoning-2512-GGUF) | ✅ Yes |
| LFM2.5 2.6B, LFM3 1.7B (Liquid AI) | [LFM Open License v1.0](https://www.liquid.ai/lfm-license) | ⚠️ Only for companies under $10M annual revenue; above that, a commercial licence from Liquid AI is needed, and it doesn't cover your customers' own commercial use |
| DFM Mimir v1.5 (Danish Foundation Models) | Apache 2.0 | ✅ Yes |
| Nanbeige4.3 3B (Nanbeige) | [Apache 2.0](https://huggingface.co/Nanbeige/Nanbeige4.3-3B) | ✅ Yes |
| Bonsai 4B, Bonsai 27B (PrismML) | [Apache 2.0](https://docs.prismml.com/models/bonsai-4b) | ✅ Yes |

Licences as read from the GGUF metadata or the model cards; check the model's own licence before shipping it.
