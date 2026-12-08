import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:llm_bench/core/generate.dart';
import 'package:llm_bench/core/runner.dart';
import 'package:llm_bench/suites/agentic/cases.dart' show agenticSuiteVersion;
import 'package:llm_bench/suites/knowledge.dart' show knowledgeSuiteVersion;

/// Score files: plain JSON in `<root>/score/`, one `<model>.json` per model plus
/// an `index.json` listing them, so any app (e.g. a React web app) can read them
/// without knowing anything about Flutter.
///
/// Intelligence Score (0–100) = 100 × Σ weight × component, where each
/// component is a 0–1 share from the latest run:
///   model_alone        General knowledge, model alone   (accuracy)
///   with_web_search    General knowledge, with web search (accuracy)
///   hallucination_free Hallucination test                (share not invented)
///   agentic            Agentic                           (case pass rate)
/// All four weigh the same (0.25). Weights are written into every file so a
/// reader can recompute or re-weight the score.
const scoreSchemaVersion = 1;

const scoreComponents = <String, String>{
  'model_alone': 'Model alone',
  'with_web_search': 'With web search',
  'hallucination_free': 'Hallucination-free',
  'agentic': 'Agentic',
};

const scoreWeights = <String, double>{
  'model_alone': 0.25,
  'with_web_search': 0.25,
  'hallucination_free': 0.25,
  'agentic': 0.25,
};

double intelligenceScore(Map<String, double> components) {
  var s = 0.0;

  for (final e in scoreWeights.entries) {
    s += e.value * (components[e.key] ?? 0);
  }

  return 100 * s;
}

class ModelScore {
  final String model;
  final String? ggufFile;
  final double? paramsBillions;
  final String? quantization;
  final String? architecture;
  final bool thinking;
  final DateTime updatedAt;
  final String? run;
  final double score;
  final Map<String, double> components;

  /// Run folder each component came from. A single-suite run only replaces the
  /// components it measured, so they can differ. Empty in older files.
  final Map<String, String> componentRuns;

  /// Per suite (`knowledge`, `hallucination`, `agentic`): how many answers
  /// contained real reasoning, and how many there were. Kept so a single-suite
  /// run can be merged into [reasoningShare]. Empty in older files.
  final Map<String, ({int reasoned, int answers})> reasoningBySuite;

  /// Version of the Agentic suite behind the `agentic` component
  /// ([agenticSuiteVersion]). Null in files written before versioning (v1).
  final int? agenticVersion;

  /// Version of the General knowledge suite behind `model_alone` and
  /// `with_web_search` ([knowledgeSuiteVersion]). Null in files written
  /// before versioning (v1, with RAG).
  final int? knowledgeVersion;

  /// Share of this run's answers that contained real reasoning (0–1). Null in
  /// files written before it existed.
  final double? reasoningShare;

  /// Intelligence Density = Intelligence Score ÷ parameters in billions
  /// (e.g. 60 for a 2B model → 30). Null when the size is unknown.
  double? get density => paramsBillions == null || paramsBillions! <= 0
      ? null
      : score / paramsBillions!;

  ModelScore({
    required this.model,
    required this.ggufFile,
    required this.paramsBillions,
    required this.quantization,
    required this.architecture,
    required this.thinking,
    required this.updatedAt,
    required this.run,
    required this.score,
    required this.components,
    this.reasoningShare,
    this.componentRuns = const {},
    this.reasoningBySuite = const {},
    this.agenticVersion,
    this.knowledgeVersion,
  });

  Map<String, dynamic> toJson() => {
    'schema_version': scoreSchemaVersion,
    'model': model,
    'gguf_file': ggufFile,
    'params_billions': paramsBillions == null
        ? null
        : _round(paramsBillions!, 3),
    'quantization': quantization,
    'architecture': architecture,
    'thinking': thinking,
    'reasoning_share': reasoningShare == null
        ? null
        : _round(reasoningShare!, 3),
    'reasoning_by_suite': {
      for (final e in reasoningBySuite.entries)
        e.key: {'reasoned': e.value.reasoned, 'answers': e.value.answers},
    },
    'updated_at': updatedAt.toUtc().toIso8601String(),
    'run': run,
    'component_runs': componentRuns,
    'agentic_suite_version': agenticVersion,
    'knowledge_suite_version': knowledgeVersion,
    'intelligence_score': _round(score, 1),
    'intelligence_density': density == null ? null : _round(density!, 2),
    'components': {
      for (final e in components.entries) e.key: _round(e.value, 4),
    },
    'weights': scoreWeights,
    'formula': 'intelligence_score = 100 * sum(weights[k] * components[k]); components are 0-1 shares',
    'density_formula':
        'intelligence_density = intelligence_score / params_billions',
  };

  factory ModelScore.fromJson(Map<String, dynamic> j) => ModelScore(
    model: j['model'] as String,
    ggufFile: j['gguf_file'] as String?,
    paramsBillions: (j['params_billions'] as num?)?.toDouble(),
    quantization: j['quantization'] as String?,
    architecture: j['architecture'] as String?,
    thinking: j['thinking'] as bool? ?? false,
    reasoningShare: (j['reasoning_share'] as num?)?.toDouble(),
    updatedAt:
        DateTime.tryParse(j['updated_at'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
    run: j['run'] as String?,
    score: (j['intelligence_score'] as num).toDouble(),
    components: {
      for (final e in (j['components'] as Map<String, dynamic>).entries)
        e.key: (e.value as num).toDouble(),
    },
    componentRuns: {
      for (final e
          in (j['component_runs'] as Map<String, dynamic>? ?? const {}).entries)
        e.key: e.value as String,
    },
    agenticVersion: (j['agentic_suite_version'] as num?)?.toInt(),
    knowledgeVersion: (j['knowledge_suite_version'] as num?)?.toInt(),
    reasoningBySuite: {
      for (final e
          in (j['reasoning_by_suite'] as Map<String, dynamic>? ?? const {})
              .entries)
        e.key: (
          reasoned: ((e.value as Map)['reasoned'] as num).toInt(),
          answers: ((e.value as Map)['answers'] as num).toInt(),
        ),
    },
  );
}

/// Per suite run for [m]: how many answers contained real reasoning. The
/// "thinking" label follows what the model did, not the *Allow thinking*
/// setting: a model without reasoning ignores that switch.
Map<String, ({int reasoned, int answers})> _reasoningBySuite(ModelReport m) {
  ({int reasoned, int answers}) count(Iterable<GenResult> gens) =>
      (reasoned: gens.where((g) => g.reasoned).length, answers: gens.length);
  return {
    if (m.knowledge != null)
      'knowledge': count(m.knowledge!.answers.map((a) => a.gen)),
    if (m.hallucination != null)
      'hallucination': count(m.hallucination!.answers.map((a) => a.gen)),
    if (m.agentic != null) 'agentic': count(m.agentic!.cases.map((c) => c.gen)),
  };
}

double? _shareOf(Map<String, ({int reasoned, int answers})> bySuite) {
  final answers = bySuite.values.fold(0, (a, v) => a + v.answers);
  if (answers == 0) return null;
  return bySuite.values.fold(0, (a, v) => a + v.reasoned) / answers;
}

double _round(double v, int digits) => double.parse(v.toStringAsFixed(digits));

/// `Qwen3-0.6B-Q4_K_M` → `Qwen3-0.6B-Q4_K_M.json`; anything unsafe in a file
/// name becomes `_`.
String scoreFileName(String model) =>
    '${model.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}.json';

/// The score components [m] measured in this run (0–1 shares).
Map<String, double> _measuredComponents(ModelReport m) => {
  if (m.knowledge?.modelAlone != null) 'model_alone': m.knowledge!.modelAlone!,
  if (m.knowledge?.withWebSearch != null)
    'with_web_search': m.knowledge!.withWebSearch!,
  if (m.hallucination?.hallucinationFree != null)
    'hallucination_free': m.hallucination!.hallucinationFree!,
  if (m.agentic != null) 'agentic': m.agentic!.passRate,
};

/// Why nothing from [m] can go into its score, or null if this run's suites
/// can be used.
String? scoreBlocker(ModelReport m) {
  if (m.error == 'cancelled') return 'run was cancelled before it finished';
  if (m.error != null) return 'model error: ${m.error}';
  if (m.knowledge != null && m.knowledge!.withWebSearch == null) {
    return 'General knowledge ran without web search (no SERPER_API_KEY, or the search failed)';
  }
  if (_measuredComponents(m).isEmpty) {
    return 'none of General knowledge, Hallucination test, Agentic was run';
  }
  final errors = [
    ...?m.knowledge?.answers.map((a) => a.gen.error),
    ...?m.hallucination?.answers.map((a) => a.gen.error),
    ...?m.agentic?.cases.map((c) => c.gen.error),
  ].whereType<String>().length;
  if (errors > 0) return '$errors answer(s) failed with a generation error';
  return null;
}

Future<ModelScore?> _readScore(File f) async {
  if (!await f.exists()) return null;
  try {
    return ModelScore.fromJson(
      jsonDecode(await f.readAsString()) as Map<String, dynamic>,
    );
  } catch (_) {
    return null;
  }
}

/// Writes `score/<model>.json` for [m] if it ran at least one scored suite
/// without errors, then rebuilds `score/index.json`. Called as soon as a model
/// is done, so a later cancel doesn't lose it. The suites run here replace
/// their components; the others are kept from the model's existing score
/// file. A model whose score would still miss a component is skipped.
/// Returns log lines.
Future<List<String>> writeScore(
  String scoreDir,
  ModelReport m,
  String runDir,
) async {
  final dir = Directory(scoreDir);

  await dir.create(recursive: true);

  final log = <String>[];
  final run = p.basename(runDir);

  final blocker = scoreBlocker(m);

  if (blocker != null) {
    log.add('⚠ Score not updated for ${m.displayName}: $blocker');
    return log;
  }

  final file = File(p.join(scoreDir, scoreFileName(m.displayName)));
  final existing = await _readScore(file);
  final measured = _measuredComponents(m);

  // An agentic result from an older suite version isn't comparable.
  final staleAgentic =
      existing != null &&
      !measured.containsKey('agentic') &&
      existing.components.containsKey('agentic') &&
      existing.agenticVersion != agenticSuiteVersion;
  // Same for General knowledge (v1 had other questions and RAG).
  final staleKnowledge =
      existing != null &&
      !measured.containsKey('model_alone') &&
      existing.knowledgeVersion != knowledgeSuiteVersion;
  final components = {...?existing?.components, ...measured}
    ..removeWhere(
      (k, _) =>
          !scoreComponents.containsKey(k) ||
          staleAgentic && k == 'agentic' ||
          staleKnowledge && (k == 'model_alone' || k == 'with_web_search'),
    );
  final missing = [
    for (final k in scoreComponents.keys)
      if (!components.containsKey(k))
        k == 'agentic' && staleAgentic
            ? 'Agentic (saved result is from suite v${existing.agenticVersion ?? 1}, now v$agenticSuiteVersion)'
            : (k == 'model_alone' || k == 'with_web_search') && staleKnowledge
            ? '${scoreComponents[k]} (saved result is from suite v${existing.knowledgeVersion ?? 1}, now v$knowledgeSuiteVersion)'
            : scoreComponents[k]!,
  ];

  if (missing.isNotEmpty) {
    log.add(
      '⚠ Score not updated for ${m.displayName}: no usable earlier score for '
      '${missing.join(', ')} — run those suites too',
    );
    return log;
  }

  final componentRuns = {
    for (final k in scoreComponents.keys)
      k: ?(measured.containsKey(k)
          ? run
          : existing!.componentRuns[k] ?? existing.run),
  };

  final newReasoning = _reasoningBySuite(m);
  final reasoning = {...?existing?.reasoningBySuite, ...newReasoning};
  // An older file has no per-suite counts: keep its overall share unless
  // this run covers every suite.
  final reasoningShare =
      existing != null &&
          existing.reasoningBySuite.isEmpty &&
          newReasoning.length < 3
      ? existing.reasoningShare
      : _shareOf(reasoning);

  final thinkingNow = (_shareOf(newReasoning) ?? 0) >= 0.5;
  if (existing != null &&
      measured.length < scoreComponents.length &&
      existing.thinking != thinkingNow) {
    log.add(
      '  Note: ${m.displayName} ${thinkingNow ? 'reasoned' : 'did not reason'} in this run, '
      'unlike the run(s) its other components come from.',
    );
  }

  final info = m.entry.info;

  final s = ModelScore(
    model: m.displayName,
    ggufFile: m.entry.fileName,
    paramsBillions: info?.paramsBillions,
    quantization: info?.quantization,
    architecture: info?.architecture,
    thinking: (reasoningShare ?? 0) >= 0.5,
    reasoningShare: reasoningShare,
    reasoningBySuite: reasoning,
    updatedAt: DateTime.now(),
    run: run,
    componentRuns: componentRuns,
    agenticVersion: agenticSuiteVersion,
    knowledgeVersion: knowledgeSuiteVersion,
    score: intelligenceScore(components),
    components: components,
  );

  await file.writeAsString(
    const JsonEncoder.withIndent('  ').convert(s.toJson()),
  );

  final kept = scoreComponents.keys.where((k) => !measured.containsKey(k));
  final suffix = kept.isEmpty
      ? ''
      : ' (kept earlier ${kept.map((k) => scoreComponents[k]).join(', ')})';
  final was = existing == null
      ? ''
      : ' (was ${existing.score.toStringAsFixed(1)})';
  log.add(
    'Score updated: ${m.displayName} → ${s.score.toStringAsFixed(1)}$was$suffix',
  );

  await _writeIndex(scoreDir);

  return log;
}

Future<void> _writeIndex(String scoreDir) async {
  final scores = await readScores(scoreDir);
  final index = {
    'schema_version': scoreSchemaVersion,
    'updated_at': DateTime.now().toUtc().toIso8601String(),
    'weights': scoreWeights,
    'models': [
      for (final s in scores)
        {
          'model': s.model,
          'file': scoreFileName(s.model),
          'intelligence_score': _round(s.score, 1),
          'intelligence_density': s.density == null
              ? null
              : _round(s.density!, 2),
        },
    ],
  };

  await File(p.join(scoreDir, 'index.json'))
      .writeAsString(const JsonEncoder.withIndent('  ').convert(index));
}

/// Every score file in [scoreDir], best first. Unreadable files are skipped.
Future<List<ModelScore>> readScores(String scoreDir) async {
  final dir = Directory(scoreDir);

  if (!await dir.exists()) {
    return [];
  }

  final out = <ModelScore>[];

  await for (final f in dir.list()) {
    if (f is! File ||
        !f.path.endsWith('.json') ||
        p.basename(f.path) == 'index.json') {
      continue;
    }

    try {
      out.add(
        ModelScore.fromJson(
          jsonDecode(await f.readAsString()) as Map<String, dynamic>,
        ),
      );
    } catch (_) {}
  }

  out.sort((a, b) => b.score.compareTo(a.score));

  return out;
}
