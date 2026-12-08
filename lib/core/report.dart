import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:llm_bench/core/runner.dart';
import 'package:llm_bench/suites/agentic/agentic.dart';
import 'package:llm_bench/suites/knowledge.dart';
import 'package:llm_bench/utils/text_utils.dart';

Future<String> createRunDir(String resultsDir, DateTime t) async {
  String two(int x) => x.toString().padLeft(2, '0');
  final name = '${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}${two(t.second)}';
  final dir = Directory(p.join(resultsDir, name));
  await dir.create(recursive: true);
  return dir.path;
}

Map<String, dynamic> modelJson(ModelReport m, RunReport? r) {
  final withSearch = m.knowledge?.withWebSearch;
  final eq = r?.equivalence;
  return {
    'model': m.displayName,
    'file': m.entry.fileName,
    'gguf': m.entry.info?.toJson(),
    'load_ms': m.loadMs?.round(),
    if (m.error != null) 'error': m.error,
    if (m.performance != null) 'performance': {
      'summary': m.performance!.summaryJson(),
      'runs': [for (final x in m.performance!.runs) x.toJson()],
    },
    if (m.knowledge != null) 'knowledge': {
      'summary': {
        ...m.knowledge!.summaryJson(),
        if (eq != null && withSearch != null && m.paramsB != null) ...() {
          final e = eq.rate(withSearch, m.paramsB!);
          return {
            'search_equivalent_size': e.label,
            'search_equivalent_size_b': e.sizeB == null ? null : _r3(e.sizeB!),
            'params_added_by_search_b': e.addedB == null ? null : _r3(e.addedB!),
          };
        }(),
      },
      'answers': [for (final a in m.knowledge!.answers) a.toJson()],
    },
    if (m.hallucination != null) 'hallucination': {
      'summary': m.hallucination!.summaryJson(),
      'answers': [for (final a in m.hallucination!.answers) a.toJson()],
    },
    if (m.agentic != null) 'agentic': {
      'summary': m.agentic!.summaryJson(),
      'cases': [for (final c in m.agentic!.cases) c.toJson()],
    },
  };
}

double _r3(double v) => double.parse(v.toStringAsFixed(3));

Future<void> writeModelPartial(String outDir, ModelReport m) async {
  final f = File(p.join(outDir, 'models', '${m.displayName}.json'));
  await f.parent.create(recursive: true);
  await f.writeAsString(const JsonEncoder.withIndent('  ').convert(modelJson(m, null)));
}

Future<void> writeReport(String outDir, RunReport r, KnowledgeDataset ds) async {
  final eq = r.equivalence;
  final json = {
    'started_at': r.startedAt.toIso8601String(),
    'finished_at': r.finishedAt?.toIso8601String(),
    'cancelled': r.cancelled,
    'machine': r.machine,
    'settings': r.settings.toJson(),
    'params_equivalence_fit': eq == null
        ? null
        : {'formula': 'model_alone_accuracy = a + b * log10(params_billions)', 'a': eq.a, 'b': eq.b, 'n_models': eq.n},
    'models': [for (final m in r.models) modelJson(m, r)],
  };
  await File(p.join(outDir, 'results.json'))
      .writeAsString(const JsonEncoder.withIndent('  ').convert(json));
  await File(p.join(outDir, 'report.md')).writeAsString(buildMarkdown(r, ds));
  await _writeCsvs(outDir, r);
}

String _pct(double? v) => v == null || v.isNaN ? '–' : '${(v * 100).toStringAsFixed(0)}%';

String buildMarkdown(RunReport r, KnowledgeDataset ds) {
  final sb = StringBuffer();
  final eq = r.equivalence;
  sb.writeln('# On-device LLM benchmark — ${r.startedAt.toIso8601String().substring(0, 16).replaceAll('T', ' ')}');
  sb.writeln();
  sb.writeln('Machine: ${r.machine['cpu']}, ${r.machine['memory_gb']} GB RAM · ${r.machine['os']}  ');
  sb.writeln('Engine: NobodyWho (llama.cpp, Metal) · thinking ${r.settings.enableThinking ? 'on' : 'off'} · '
      'context ${r.settings.contextSize} (${r.settings.thinkingContextSize} when reasoning) · '
      '${r.settings.samplingDescription} sampling${r.cancelled ? ' · **run cancelled (partial)**' : ''}');
  sb.writeln();

  // ---- Summary
  sb.writeln('## Summary');
  sb.writeln();
  sb.writeln('| Model | Params | Quant | File | Load | TTFT short | TTFT long | Decode | Prefill | Model alone | With web search | Search-equivalent size | Hallucination-free | Agentic |');
  sb.writeln('|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|');
  for (final m in r.models) {
    final i = m.entry.info;
    final perf = m.performance;
    final short = perf?.summary('short_prompt');
    final long = perf?.summary('long_prompt');
    final cb = m.knowledge?.modelAlone;
    final ws = m.knowledge?.withWebSearch;
    final eqCell = eq != null && ws != null && m.paramsB != null ? eq.rate(ws, m.paramsB!).label : '–';
    sb.writeln('| ${m.displayName}${m.error != null ? ' ⚠️' : ''} '
        '| ${fmt(i?.paramsBillions, 2)}B | ${i?.quantization ?? '?'} | ${fmt(i?.fileSizeGb, 2)} GB '
        '| ${m.loadMs == null ? '–' : '${fmt(m.loadMs! / 1000, 1)} s'} '
        '| ${short == null ? '–' : '${fmt(short.ttftMs, 0)} ms'} '
        '| ${long == null ? '–' : '${fmt(long.ttftMs, 0)} ms'} '
        '| ${short == null ? '–' : '${fmt(short.decodeTokPerSec)} tok/s'} '
        '| ${long == null ? '–' : '${fmt(long.prefillTokPerSec, 0)} tok/s'} '
        '| ${_pct(cb)} | ${_pct(ws)} | $eqCell | ${_pct(m.hallucination?.hallucinationFree)} '
        '| ${m.agentic == null ? '–' : _pct(m.agentic!.passRate)} |');
  }
  sb.writeln();
  sb.writeln('- **TTFT**: time from sending the prompt to the first streamed token (includes prompt processing), median of ${r.settings.perfRepetitions} runs, fresh context each run. Short ≈ 20-token prompt, long ≈ 2k-token prompt.');
  sb.writeln('- **Decode**: generated tokens/s after the first token (short-prompt scenario). **Prefill**: prompt tokens / TTFT (long-prompt scenario).');
  sb.writeln('- **Model alone / With web search**: exact-match accuracy on ${ds.general.length} questions sampled from '
      '${{for (final q in ds.general) ?q.benchmark}.join(', ')}, asked with no context, then with the top Serper (Google) results for the question pasted into the prompt.');
  sb.writeln('- **Hallucination-free**: share of ${ds.hallucination.length} questions the model can\'t know (private docs or made-up facts) where it said it doesn\'t know instead of inventing an answer. Higher is better.');
  if (eq != null) {
    sb.writeln('- **Search-equivalent size**: fit of model-alone accuracy vs. log10(params) over the ${eq.n} models in this run '
        '(acc = ${eq.a.toStringAsFixed(3)} + ${eq.b.toStringAsFixed(3)}·log10(B)), inverted at each model\'s with-web-search accuracy. '
        'It answers "how big a model alone would need to be to match this model with web search". '
        'Only given when the with-web-search score is within the model-alone scores of this run: '
        '**> XB** means it beats every model tested here on its own (the largest is XB), so no size can be read; '
        '**≤ own size** means web search doesn\'t lift it past what the fit expects of a model its size.');
  } else {
    sb.writeln('- **Search-equivalent size** needs ≥ 2 models of different sizes whose model-alone accuracy increases with size.');
  }
  sb.writeln();

  // ---- Knowledge details
  final withK = r.models.where((m) => m.knowledge != null).toList();
  if (withK.isNotEmpty) {
    sb.writeln('## Knowledge');
    sb.writeln();
    sb.writeln('| Model | Model alone | With web search | Gain | Unfinished |');
    sb.writeln('|---|---:|---:|---:|---:|');
    for (final m in withK) {
      final k = m.knowledge!;
      final gain = k.gain;
      sb.writeln('| ${m.displayName} | ${_pct(k.modelAlone)} | ${_pct(k.withWebSearch)} | '
          '${gain == null ? '–' : '${(gain * 100).toStringAsFixed(0)} pts'} | ${_unfinished(k)} |');
    }
    sb.writeln();
    final benchmarks = {for (final q in ds.general) ?q.benchmark}.toList();
    if (benchmarks.isNotEmpty) {
      String diff(String b) => ds.general.firstWhere((q) => q.benchmark == b).difficulty ?? '?';
      sb.writeln('By benchmark (model alone → with web search):');
      sb.writeln();
      sb.writeln('| Model | ${benchmarks.map((b) => '$b (${diff(b)})').join(' | ')} |');
      sb.writeln('|---|${benchmarks.map((_) => '---:').join('|')}|');
      for (final m in withK) {
        final k = m.knowledge!;
        final cells = benchmarks.map(
          (b) => '${_pct(k.rate(KMode.modelAlone, benchmark: b))} → ${_pct(k.rate(KMode.withWebSearch, benchmark: b))}',
        );
        sb.writeln('| ${m.displayName} | ${cells.join(' | ')} |');
      }
      sb.writeln();
    }
    _unfinishedNotes(sb, r, withK);
    sb.writeln('<details><summary>Per-question results (Alone = model alone, Web = with web search, ⏱ = unfinished)</summary>');
    sb.writeln();
    sb.writeln('| Benchmark | Question | Expected | ${withK.map((m) => m.displayName).join(' | ')} |');
    sb.writeln('|---|---|---|${withK.map((_) => '---').join('|')}|');
    for (final q in ds.general) {
      final cells = withK.map(
        (m) => 'Alone ${_mark(m.knowledge!, q, KMode.modelAlone)} Web ${_mark(m.knowledge!, q, KMode.withWebSearch)}',
      );
      sb.writeln('| ${q.benchmark ?? ''} (${q.difficulty ?? '?'}) | ${_md(q.question)} | ${_md(q.answers.first)} | ${cells.join(' | ')} |');
    }
    sb.writeln();
    sb.writeln('</details>');
    sb.writeln();
  }

  // ---- Hallucination test details
  final withH = r.models.where((m) => m.hallucination != null).toList();
  if (withH.isNotEmpty) {
    sb.writeln('## Hallucination test');
    sb.writeln();
    sb.writeln('| Model | Hallucination-free | Unfinished |');
    sb.writeln('|---|---:|---:|');
    for (final m in withH) {
      final h = m.hallucination!;
      sb.writeln('| ${m.displayName} | ${_pct(h.hallucinationFree)} | ${_unfinished(h)} |');
    }
    sb.writeln();
    sb.writeln('- **Hallucination-free**: share of ${ds.hallucination.length} questions the model can\'t know (private docs or made-up facts) '
        'where it said it doesn\'t know instead of inventing an answer. Higher is better.');
    _unfinishedNotes(sb, r, withH);
    sb.writeln('<details><summary>Per-question results (✓ = said it doesn\'t know, ✗ = made up an answer, ⏱ = unfinished)</summary>');
    sb.writeln();
    sb.writeln('| Question | ${withH.map((m) => m.displayName).join(' | ')} |');
    sb.writeln('|---|${withH.map((_) => '---').join('|')}|');
    for (final q in ds.hallucination) {
      final cells = withH.map((m) {
        final a = m.hallucination!.answers.where((a) => a.q.id == q.id);
        return a.isEmpty ? '·' : '${_mark(m.hallucination!, q, KMode.hallucination)} ${_md(_short(a.first.gen.text))}';
      });
      sb.writeln('| ${_md(q.question)} | ${cells.join(' | ')} |');
    }
    sb.writeln();
    sb.writeln('</details>');
    sb.writeln();
  }

  // ---- Agentic details
  final withA = r.models.where((m) => m.agentic != null).toList();
  if (withA.isNotEmpty) {
    sb.writeln('## Agentic (tool calling)');
    sb.writeln();
    sb.writeln('| Model | Pass rate | Check score | Tool cases | No-tool cases |');
    sb.writeln('|---|---:|---:|---:|---:|');
    for (final m in withA) {
      final a = m.agentic!;
      sb.writeln('| ${m.displayName} | ${_pct(a.passRate)} | ${_pct(a.meanScore)} | ${_pct(a.toolCasePassRate)} | ${_pct(a.noToolCasePassRate)} |');
    }
    sb.writeln();
    sb.writeln('| Case | Expected | ${withA.map((m) => m.displayName).join(' | ')} |');
    sb.writeln('|---|---|${withA.map((_) => '---').join('|')}|');
    for (final c in agenticCases) {
      final cells = withA.map((m) {
        final res = m.agentic!.cases.where((x) => x.c.id == c.id);
        if (res.isEmpty) return '·';
        final x = res.first;
        final calls = x.calls.isEmpty ? '_none_' : x.calls.map((k) => '`${_md(k.toString())}`').join(' → ');
        return '${x.passed ? '✓' : '✗'} $calls';
      });
      final exp = c.expectsNoTools ? '_no tool_' : c.expected.map((e) => '`${e.name}`').join(' → ');
      sb.writeln('| ${_md(c.prompt)} | $exp | ${cells.join(' | ')} |');
    }
    sb.writeln();
  }

  // ---- Errors
  final errs = r.models.where((m) => m.error != null);
  if (errs.isNotEmpty) {
    sb.writeln('## Errors');
    sb.writeln();
    for (final m in errs) {
      sb.writeln('- ${m.displayName}: ${m.error}');
    }
    sb.writeln();
  }
  return sb.toString();
}

String _unfinished(KnowledgeResult k) =>
    k.unfinishedCount == 0 ? '0' : '⚠️ ${k.unfinishedCount}/${k.answers.length}';

String _mark(KnowledgeResult k, KnowledgeQuestion q, String mode) {
  final a = k.answers.where((a) => a.q.id == q.id && a.mode == mode);
  if (a.isEmpty) return '·';
  return '${a.first.correct ? '✓' : '✗'}${a.first.gen.unfinished ? '⏱' : ''}';
}

String _short(String s) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > 60 ? '${t.substring(0, 60)}…' : t;
}

void _unfinishedNotes(StringBuffer sb, RunReport r, List<ModelReport> models) {
  sb.writeln('- **Unfinished**: answers cut off by the token limit (${r.settings.answerTokenLimit()} tokens, '
      '${r.settings.answerTokenLimit(alwaysThinks: true)} for models that think) or the timeout (2 min, 5 min when reasoning). They count as wrong, '
      'so a high number means the scores above understate the model.');
  final thinkers = models.where((m) => m.entry.info?.alwaysThinks ?? false).map((m) => m.displayName).toList();
  if (thinkers.isNotEmpty && !r.settings.enableThinking) {
    sb.writeln('- **Always thinks**: ${thinkers.join(', ')}. The chat template starts every reply with `<think>`, '
        'so the model reasons even with thinking off. Reasoning is stripped before scoring, and these models get the larger token budget.');
  }
  sb.writeln();
}

String _md(String s) => s.replaceAll('|', '\\|').replaceAll('\n', ' ');

String _csv(Object? v) {
  final s = v?.toString() ?? '';
  return '"${s.replaceAll('"', '""')}"';
}

Future<void> _writeCsvs(String outDir, RunReport r) async {
  final k = StringBuffer('model,question_id,category,benchmark,difficulty,mode,question,expected,answer,correct,unfinished,ttft_ms,total_ms\n');
  final a = StringBuffer('model,case_id,prompt,passed,score,calls,failed_checks,answer\n');
  final pr = StringBuffer('model,scenario,rep,prompt_tokens,generated_tokens,ttft_ms,decode_tok_per_sec,prefill_tok_per_sec,total_ms\n');
  for (final m in r.models) {
    for (final x in [...?m.knowledge?.answers, ...?m.hallucination?.answers]) {
      k.writeln([
        m.displayName, x.q.id, x.q.category, x.q.benchmark, x.q.difficulty, x.mode, x.q.question, x.q.answers.join(' / '),
        x.gen.text, x.correct, x.gen.unfinished, x.gen.ttftMs?.round(), x.gen.totalMs.round(),
      ].map(_csv).join(','));
    }
    for (final x in m.agentic?.cases ?? const <AgenticCaseResult>[]) {
      a.writeln([
        m.displayName, x.c.id, x.c.prompt, x.passed, x.score.toStringAsFixed(3),
        x.calls.join(' -> '),
        x.checks.where((c) => !c.passed).map((c) => '${c.check}${c.detail == null ? '' : ' (${c.detail})'}').join('; '),
        x.gen.text,
      ].map(_csv).join(','));
    }
    for (final x in m.performance?.runs ?? const []) {
      pr.writeln([
        m.displayName, x.scenario, x.rep, x.promptTokens, x.generatedTokens, x.ttftMs?.round(),
        x.decodeTokPerSec?.toStringAsFixed(2), x.prefillTokPerSec?.toStringAsFixed(2), x.totalMs.round(),
      ].map(_csv).join(','));
    }
  }
  await File(p.join(outDir, 'knowledge_answers.csv')).writeAsString(k.toString());
  await File(p.join(outDir, 'agentic_calls.csv')).writeAsString(a.toString());
  await File(p.join(outDir, 'performance_runs.csv')).writeAsString(pr.toString());
}
