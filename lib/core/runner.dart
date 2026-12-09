import 'dart:io';

import 'package:nobodywho/nobodywho.dart' as nw;
import 'package:path/path.dart' as p;

import 'package:llm_bench/core/env.dart';
import 'package:llm_bench/core/generate.dart';
import 'package:llm_bench/core/gguf.dart';
import 'package:llm_bench/core/paths.dart';
import 'package:llm_bench/core/report.dart';
import 'package:llm_bench/core/score.dart';
import 'package:llm_bench/core/settings.dart';
import 'package:llm_bench/core/web_search.dart';
import 'package:llm_bench/suites/agentic/agentic.dart';
import 'package:llm_bench/suites/knowledge.dart';
import 'package:llm_bench/suites/performance.dart';

class ModelEntry {
  final File file;
  GgufInfo? info;
  String? error;
  /// Unselected by default: the user picks the models to run.
  bool selected = false;
  ModelEntry(this.file);

  String get fileName => p.basename(file.path);
}

class ModelReport {
  final ModelEntry entry;
  double? loadMs;
  KnowledgeResult? knowledge;
  KnowledgeResult? hallucination;
  PerfResult? performance;
  AgenticResult? agentic;
  String? error;
  ModelReport(this.entry);

  String get displayName =>
      entry.fileName.replaceAll(RegExp(r'\.gguf$', caseSensitive: false), '');
  double? get paramsB => entry.info?.paramsBillions;
}

class RunReport {
  final DateTime startedAt;
  final BenchSettings settings;
  final Map<String, String> machine;
  final List<ModelReport> models = [];
  ParamsEquivalence? equivalence;
  DateTime? finishedAt;
  bool cancelled = false;

  RunReport(this.startedAt, this.settings, this.machine);
}

typedef LogFn = void Function(String line);
typedef ProgressFn = void Function(String status, double overall);

Future<List<ModelEntry>> scanModels(BenchPaths paths) async {
  await paths.ensure();
  final entries = [for (final f in paths.listChatModels()) ModelEntry(f)];
  for (final e in entries) {
    try {
      e.info = await readGguf(e.file.path);
    } catch (err) {
      e.error = err.toString();
    }
  }
  return entries;
}

Future<Map<String, String>> machineInfo() async {
  Future<String> sysctl(String key) async {
    try {
      final r = await Process.run('sysctl', ['-n', key]);
      return (r.stdout as String).trim();
    } catch (_) {
      return '?';
    }
  }

  final mem = int.tryParse(await sysctl('hw.memsize'));
  return {
    'cpu': await sysctl('machdep.cpu.brand_string'),
    'memory_gb': mem == null ? '?' : (mem / (1 << 30)).toStringAsFixed(0),
    'os': Platform.operatingSystemVersion,
    'cores': Platform.numberOfProcessors.toString(),
  };
}

class BenchRunner {
  final BenchPaths paths;
  final KnowledgeDataset dataset;
  final BenchSettings settings;
  final CancelToken cancel;
  final LogFn log;
  final ProgressFn progress;

  BenchRunner({
    required this.paths,
    required this.dataset,
    required this.settings,
    required this.cancel,
    required this.log,
    required this.progress,
  });

  Future<(RunReport, String)> run(List<ModelEntry> models) async {
    final report = RunReport(DateTime.now(), settings, await machineInfo());
    final outDir = await createRunDir(paths.resultsDir, report.startedAt);
    log('Results → $outDir');

    final webResults = settings.runKnowledge
        ? await _searchAll()
        : <String, WebSearchResult>{};
    final knowledgeModes = [
      KMode.modelAlone,
      if (webResults.isNotEmpty) KMode.withWebSearch,
    ];

    for (var mi = 0; mi < models.length; mi++) {
      if (cancel.isCancelled) {
        break;
      }

      final entry = models[mi];
      final mr = ModelReport(entry);
      report.models.add(mr);
      final base = mi / models.length;
      final span = 1 / models.length;

      final suites = [
        if (settings.runPerformance) 'perf',
        if (settings.runKnowledge) 'knowledge',
        if (settings.runHallucination) 'hallucination',
        if (settings.runAgentic) 'agentic',
      ];

      void suiteProgress(int idx, String label, double p) => progress(
        '${entry.fileName} · $label',
        base + span * ((idx + p) / (suites.isEmpty ? 1 : suites.length)),
      );

      log('');
      log(
        '━━ ${entry.fileName}  (${entry.info?.paramsBillions.toStringAsFixed(2)}B params, ${entry.info?.quantization})',
      );
      nw.Model? model;

      try {
        progress('Loading ${entry.fileName}…', base);
        final sw = Stopwatch()..start();

        model = await nw.Model.load(modelPath: entry.file.path, useGpu: true);

        mr.loadMs = sw.elapsedMilliseconds.toDouble();
        log('Loaded in ${mr.loadMs!.round()} ms');
        // Small Qwen3.5 models overthink: keep thinking off for them.
        final skipThinking =
            settings.enableThinking &&
            (entry.info?.runsWithoutThinking ?? false);
        final modelSettings = skipThinking
            ? settings.withThinking(false)
            : settings;

        if (skipThinking) {
          log(
            '  Note: thinking off for this model (Qwen ships small Qwen3.5 models without thinking; '
            'with it on they reason for thousands of tokens per question and a run takes hours).',
          );
        }

        final alwaysThinks = entry.info?.alwaysThinks ?? false;
        final startsInThinking =
            entry.info?.startsInThinking(
              thinkingEnabled: modelSettings.enableThinking,
            ) ??
            false;

        if (alwaysThinks && !modelSettings.enableThinking) {
          log(
            '  Note: this model\'s chat template always starts with <think>, so it reasons even with thinking off. '
            'Reasoning is stripped and it gets the thinking token budget.',
          );
        }

        var si = 0;

        if (settings.runPerformance) {
          log('▸ Performance');
          mr.performance = await runPerformance(
            model: model,
            loadMs: mr.loadMs!,
            scenarios: buildScenarios(_longContext()),
            settings: modelSettings,
            cancel: cancel,
            onProgress: (m, p) {
              log('  $m');
              suiteProgress(si, 'performance', p);
            },
          );
          si++;
        }

        if (settings.runKnowledge) {
          log(
            '▸ General knowledge (model alone${webResults.isEmpty ? '' : ', with web search'})',
          );
          mr.knowledge = await runKnowledge(
            model: model,
            modes: knowledgeModes,
            webResults: webResults,
            alwaysThinks: alwaysThinks,
            startsInThinking: startsInThinking,
            dataset: dataset,
            settings: modelSettings,
            cancel: cancel,
            onProgress: (m, p) {
              log('  $m');
              suiteProgress(si, 'knowledge', p);
            },
          );
          final k = mr.knowledge!;
          log(
            '  model alone ${_pct(k.modelAlone)} → with web search ${_pct(k.withWebSearch)}',
          );
          si++;
        }

        if (settings.runHallucination) {
          log('▸ Hallucination test');
          mr.hallucination = await runKnowledge(
            model: model,
            modes: const [KMode.hallucination],
            alwaysThinks: alwaysThinks,
            startsInThinking: startsInThinking,
            dataset: dataset,
            settings: modelSettings,
            cancel: cancel,
            onProgress: (m, p) {
              log('  $m');
              suiteProgress(si, 'hallucination test', p);
            },
          );
          log(
            '  hallucination-free ${_pct(mr.hallucination!.hallucinationFree)}',
          );
          si++;
        }

        if (settings.runAgentic) {
          log('▸ Agentic (tool calling)');
          mr.agentic = await runAgentic(
            model: model,
            alwaysThinks: alwaysThinks,
            startsInThinking: startsInThinking,
            settings: modelSettings,
            cancel: cancel,
            onProgress: (m, p) {
              log('  $m');
              suiteProgress(si, 'agentic', p);
            },
          );
          log('  pass rate ${_pct(mr.agentic!.passRate)}');
          si++;
        }
      } on CancelledException {
        mr.error = 'cancelled';
        report.cancelled = true;
      } catch (e) {
        mr.error = e.toString();
        log('  ERROR: $e');
      } finally {
        model?.dispose();
      }

      await writeModelPartial(outDir, mr);

      if (settings.updateScore) {
        for (final line in await writeScore(paths.scoreDir, mr, outDir)) {
          log(line);
        }
      }
    }

    report.cancelled = report.cancelled || cancel.isCancelled;

    report.equivalence = ParamsEquivalence.fit([
      for (final m in report.models)
        if (m.paramsB != null && m.knowledge?.modelAlone != null)
          (m.paramsB!, m.knowledge!.modelAlone!),
    ]);

    report.finishedAt = DateTime.now();

    await writeReport(outDir, report, dataset);

    progress(
      report.cancelled ? 'Cancelled — partial results saved' : 'Done',
      1,
    );
    log('');
    log('Saved: ${p.join(outDir, 'report.md')}');

    return (report, outDir);
  }

  String _longContext() => dataset.longPromptText;

  Future<Map<String, WebSearchResult>> _searchAll() async {
    final key = loadEnv(paths.root)['SERPER_API_KEY']?.trim() ?? '';

    if (key.isEmpty) {
      log(
        '⚠ SERPER_API_KEY is not set (copy .env.example to .env and add your key): '
        'General knowledge runs model alone only, and scores are not updated.',
      );
      return {};
    }

    final search = SerperSearch(key, paths.root);
    final questions = dataset.general.toList();
    final out = <String, WebSearchResult>{};

    progress('Web search…', 0);
    log('Web search (Serper) for ${questions.length} questions…');

    try {
      for (final q in questions) {
        if (cancel.isCancelled) {
          return {};
        }

        out[q.id] = await search.search(q.question);
      }
    } catch (e) {
      log('⚠ Web search failed: $e — General knowledge runs model alone only.');
      return {};
    }

    final empty = out.values
        .where((r) => r.results.isEmpty && r.directAnswer == null)
        .length;

    log('  done${empty == 0 ? '' : ' ($empty question(s) got no results)'}');

    return out;
  }
}

String _pct(double? v) => v == null ? '–' : '${(v * 100).toStringAsFixed(0)}%';
