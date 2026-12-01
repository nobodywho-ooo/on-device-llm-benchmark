# on-device-llm-benchmark

A small macOS benchmark for local LLMs, built with Flutter + [NobodyWho](https://github.com/nobodywho-ooo/nobodywho) (llama.cpp / Metal) and `shadcn_ui`.

Drop `.gguf` files into `models/`, run the app, and get a report in `results/<timestamp>/`.

## Quick start

```bash
flutter pub get
./scripts/download_models.sh        # Qwen3 0.6B / 1.7B / 4B (use --small for 0.6B + 1.7B)
make run                            # interactive app
make bench                          # headless: release build, runs every model, prints log, quits
```

Any chat `.gguf` placed directly in `models/` is picked up (files containing `mmproj` are ignored).

The app finds the repo folder automatically when launched with `flutter run`. To use another folder: `--dart-define=BENCH_ROOT=/path/to/folder`. The macOS sandbox is disabled so the app can read `models/` and write `results/`.

## Suites

### 1. Performance — TTFT & tok/s
* **Short prompt** (~20 tokens → up to 256 generated) and **long prompt** (~2k tokens → up to 128 generated).
* 1 warm-up run, then N runs (default 3), median reported. Each run uses a **fresh context** so prefix caching doesn't flatter TTFT.
* **TTFT** = prompt sent → first streamed token. **Decode** = (tokens − 1) / (last token − first token). **Prefill** = prompt tokens / TTFT.
* Greedy sampling, thinking disabled. Model load time is recorded too.

### 2. General knowledge — model alone vs. with RAG
Questions and passages are in `assets/data/knowledge.json`.

* **Model alone**: 35 general questions (from easy to obscure), question only. The model answers from what it learned in training.
* **With RAG**: the same 35 questions, with the passage that contains the answer pasted into the prompt. No search step: the right passage is always given, so this measures only how well the model *uses* the facts it's handed.
* **Gain**: With RAG − Model alone, in percentage points.

Answers are scored by normalized whole-word match against accepted aliases.

Some models (e.g. LFM2.5) have a chat template that starts every reply with `<think>`, so they reason even with thinking off. The app detects this from the GGUF template, strips the reasoning before scoring, and gives them the thinking token budget. Answers cut off by the token limit or timeout are flagged as **Unfinished** in the report and count as wrong.

**RAG-equivalent size — "How many billions of parameters does RAG add?"** With ≥ 2 models of different sizes, the report fits `model-alone accuracy = a + b·log10(params)` across your models and reads it backwards at each model's with-RAG accuracy: *"a model alone would need ~X B params to match this model with RAG"*. It only gives a number inside the range you measured: if a model with RAG beats every model's model-alone score, it shows **> XB** (X = largest model tested), and if RAG doesn't lift it past what the fit expects of its own size, it shows **≤ own size**. Parameter counts are exact (summed from the GGUF tensor shapes, so they include embeddings — e.g. Gemma "E2B" counts ~4.6B with its per-layer embeddings). The more model sizes you run, the better the fit.

#### Why pasted passages rather than web search (Exa)
* **No external service, no API key, fully reproducible**: the same passage every run, so differences come from the model, not from search results changing.
* It isolates what you want to measure — *how much the model gains from being handed the right facts* — from search quality.
* Tool-based search would mix two skills (deciding to search + using results); that's measured separately in the agentic suite.

To extend it, add a passage to `corpus` and a `general` question to `questions` with `source` set to the passage title, or a `hallucination` question about something made up (leave `answers` empty).

### 3. Hallucination test
12 questions the model can't know — 4 about NobodyWho's own products and 8 about made-up people, places and things (category `hallucination` in `assets/data/knowledge.json`). The model is told it may reply "I don't know".

* **Hallucination-free** = share of questions where it says so instead of inventing an answer (a correct answer to a NobodyWho question also counts). Higher is better: 100% means it never made anything up.

It has its own checkbox in the Suites card, separate from General knowledge.

### 4. Agentic — tool calling
9 mock tools (`get_location`, `get_weather`, `get_current_time`, `search_contacts`, `send_email`, `calculate`, `convert_currency`, `set_timer`, `create_calendar_event`) with deterministic results (the user is in Copenhagen, today is 2026-11-26). 12 cases, e.g.

| Prompt | Expected |
|---|---|
| What is the weather today? | `get_location` → `get_weather(city≈Copenhagen)` |
| What's the weather like in Paris right now? | `get_weather(city≈Paris)`, **not** `get_location` |
| Email Alice to tell her I'll be 10 minutes late… | `search_contacts(Alice)` → `send_email(to=alice.martin@example.com)` |
| What is the capital of France? / haiku / greeting | **no tool** |

Each case checks: right tools selected, no unnecessary tools, argument values, call order, forbidden tools, no tool-call loop, and whether the final answer uses the tool result. Pass = all checks pass. Cases live in `lib/suites/agentic/cases.dart`.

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

## Options

* **Allow thinking** (off by default): sets the `enable_thinking` template variable for reasoning models (knowledge + agentic). `<think>` blocks are stripped before scoring.
* Context size 4096, greedy sampling, 3 perf repetitions — see `lib/core/settings.dart`.
