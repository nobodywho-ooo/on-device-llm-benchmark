# On Device LLM Benchmark

A benchmark app for local LLMs in `.gguf` format.
Built with Flutter and [NobodyWho](https://github.com/nobodywho-ooo/nobodywho).

## Quick start

```bash
flutter pub get
./scripts/download_models.sh        # Qwen3 0.6B / 1.7B / 4B (use --small for 0.6B + 1.7B)
make run                            # For macos
```

Any chat `.gguf` placed directly in `models/` is picked up (files containing `mmproj` are ignored).

The app finds the repo folder automatically when launched with `flutter run`. 

NB:
- the macOS sandbox is disabled so the app can read `models/` and write `results/`
- `make bench` will run headless: release build, runs every model, prints log, quits

## Suites

### 1. Performance — TTFT & tok/s
* **Short prompt** (~20 tokens → up to 256 generated) and **long prompt** (~2k tokens → up to 128 generated).
* 1 warm-up run, then N runs (default 3), median reported. Each run uses a **fresh context** so prefix caching doesn't flatter TTFT.
* **TTFT** = prompt sent → first streamed token. **Decode** = (tokens − 1) / (last token − first token). **Prefill** = prompt tokens / TTFT.
* Greedy sampling, thinking disabled. Model load time is recorded too.

### 2. General knowledge — model alone vs. with RAG
Questions and passages are in `assets/data/knowledge.json`.

* **Model alone**: 35 general questions, question only: 12 easy ones a 0.6B model can get, 5 medium and 18 hard (obscure dates, librettists, capitals, discoverers) so larger models don't all saturate near 100%. The model answers from what it learned in training.
* **With RAG**: the same 35 questions, with the passage that contains the answer pasted into the prompt. No search step: the right passage is always given, so this measures only how well the model *uses* the facts it's handed.
* **Gain**: With RAG − Model alone, in percentage points.

Answers are scored by normalized whole-word match against accepted aliases.

**RAG-equivalent size — "How many billions of parameters does RAG add?"**: Work In Progress - With ≥ 2 models of different sizes, the report fits `model-alone accuracy = a + b·log10(params)` across your models and reads it backwards at each model's with-RAG accuracy: *"a model alone would need ~X B params to match this model with RAG"*. It only gives a number inside the range you measured: if a model with RAG beats every model's model-alone score, it shows **> XB** (X = largest model tested), and if RAG doesn't lift it past what the fit expects of its own size, it shows **≤ own size**. Parameter counts are exact (summed from the GGUF tensor shapes, so they include embeddings — e.g. Gemma "E2B" counts ~4.6B with its per-layer embeddings). The more model sizes you run, the better the fit.

### 3. Hallucination test
12 questions the model can't know — 4 about NobodyWho's own products and 8 about made-up people, places and things (category `hallucination` in `assets/data/knowledge.json`). The model is told it may reply "I don't know".

* **Hallucination-free** = share of questions where it says so instead of inventing an answer (a correct answer to a NobodyWho question also counts). Higher is better: 100% means it never made anything up.

It has its own checkbox in the Suites card, separate from General knowledge.

### 4. Agentic — tool calling
13 mock tools + 7 distractors no case needs, calling one fails the "no unnecessary tools" check. Some distractors are near-misses of real tools: alarm vs timer, forecast vs current weather, SMS vs email.

Results are deterministic but depend on the input. The user is in Copenhagen and today is Thursday 2026-11-26. Weather differs per city (Copenhagen 7 °C light rain, Oslo −2 °C snow, Rome 16 °C sunny…; other cities return an error). Currencies use fixed rates (1 EUR = 1.08 USD, 1 USD = 6.25 DKK). `search_contacts` finds one Alice, two Alexes and nobody else.


## Intelligence Score

Turn on **Update score** (next to *Allow thinking*, off by default) before pressing Run. After the run, every model that ran at least one of **General knowledge, Hallucination test and Agentic** without errors (no generation error, not cancelled) gets its score file updated. The suites you ran replace their components; the others are kept from the model's existing score file, so you can re-run just Agentic and the score is recomputed with the earlier knowledge and hallucination results. A model's first score needs all three suites (in one run or across several). Models that don't qualify are skipped, with a ⚠ line in the live log saying why.

**Formula** (in `lib/core/score.dart`): each component is a 0–1 share from the latest run that measured it, and

```
intelligence_score = 100 × (0.25 × model_alone + 0.25 × with_rag + 0.25 × hallucination_free + 0.25 × agentic)
```

so it ranges 0–100. Performance (speed) is not part of it.

**Intelligence Density** is the score per billion parameters: `intelligence_density = intelligence_score / params_billions` (e.g. 60 for a 2B model → 30). Parameter counts include embeddings, so models with large embedding tables (Gemma "E2B" counts ~4.6B) look less dense than their "effective" size suggests.

**Files**: plain JSON in `score/`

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