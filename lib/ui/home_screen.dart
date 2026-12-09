import 'dart:async';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:llm_bench/core/generate.dart';
import 'package:llm_bench/core/paths.dart';
import 'package:llm_bench/core/runner.dart';
import 'package:llm_bench/core/settings.dart';
import 'package:llm_bench/suites/knowledge.dart';
import 'package:llm_bench/ui/scores/scores_window.dart';
import 'package:llm_bench/ui/widgets/home_header.dart';
import 'package:llm_bench/ui/widgets/log_view.dart';
import 'package:llm_bench/ui/widgets/models_card.dart';
import 'package:llm_bench/ui/widgets/pane_button.dart';
import 'package:llm_bench/ui/widgets/results_table.dart';
import 'package:llm_bench/ui/widgets/status_card.dart';
import 'package:llm_bench/ui/widgets/suites_card.dart';

const _autorun = bool.fromEnvironment('AUTORUN');

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

enum _Pane { log, results }

class _HomeScreenState extends State<HomeScreen> {
  final paths = BenchPaths(resolveBenchRoot());
  final settings = BenchSettings();
  final _log = <String>[];
  final _logScroll = ScrollController();

  List<ModelEntry> _models = [];
  KnowledgeDataset? _dataset;
  bool _scanning = false;
  bool _running = false;
  CancelToken? _cancel;
  String _status = 'Idle';
  double _progress = 0;
  RunReport? _lastReport;
  String? _lastOutDir;
  _Pane _pane = _Pane.log;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    // Scan the models directory first and independently of the dataset, so a
    // dataset load/parse failure never leaves the model list empty.
    final scan = _scan();

    try {
      final raw = await rootBundle.loadString('assets/data/knowledge.json');
      _dataset = KnowledgeDataset.fromJson(raw);
    } catch (err) {
      _addLog('Failed to load knowledge dataset: $err');
    }

    await scan;

    if (_autorun) {
      // Headless runs use every readable model.
      for (final m in _models) {
        m.selected = m.info != null;
      }
    }

    if (_autorun && _models.any((m) => m.selected)) {
      await _run();
      exit(0);
    }
  }

  Future<void> _scan() async {
    if (mounted) {
      setState(() => _scanning = true);
    }

    try {
      final models = await scanModels(paths);

      if (!mounted) {
        return;
      }

      setState(() => _models = models);
    } catch (err) {
      _addLog('Failed to scan ${paths.modelsDir}: $err');
    } finally {
      if (mounted) {
        setState(() => _scanning = false);
      }
    }
  }

  void _addLog(String line) {
    setState(() => _log.add(line));
    if (_autorun) stdout.writeln(line);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logScroll.hasClients) {
        _logScroll.jumpTo(_logScroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _run() async {
    final selected = _models.where((m) => m.selected).toList();

    if (selected.isEmpty || _dataset == null) {
      return;
    }

    final cancel = CancelToken();

    setState(() {
      _running = true;
      _cancel = cancel;
      _log.clear();
      _progress = 0;
      _pane = _Pane.log;
    });

    try {
      final runner = BenchRunner(
        paths: paths,
        dataset: _dataset!,
        settings: settings,
        cancel: cancel,
        log: _addLog,
        progress: (s, v) => setState(() {
          _status = s;
          _progress = v.clamp(0, 1);
        }),
      );
      final (report, outDir) = await runner.run(selected);

      setState(() {
        _lastReport = report;
        _lastOutDir = outDir;
        _pane = _Pane.results;
      });
    } catch (e) {
      _addLog('FATAL: $e');
      setState(() => _status = 'Failed: $e');
    } finally {
      setState(() {
        _running = false;
        _cancel = null;
      });
    }
  }

  void _stop() {
    _cancel?.cancel();
    setState(() => _status = 'Stopping…');
  }

  void _open(String path) => Process.run('open', [path]);

  /// Opens the Scores window, or brings it back if it's already open.
  Future<void> _openScores() async {
    try {
      for (final w in await WindowController.getAll()) {
        if (w.arguments == scoresWindowArgument) {
          await w.show();

          return;
        }
      }
      await WindowController.create(
        const WindowConfiguration(
          arguments: scoresWindowArgument,
          hiddenAtLaunch: false,
        ),
      );
    } catch (err) {
      _addLog('⚠ Could not open the Scores window: $err');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final selectedCount = _models.where((m) => m.selected).length;
    final anySuite =
        settings.runKnowledge ||
        settings.runHallucination ||
        settings.runPerformance ||
        settings.runAgentic;
    return Scaffold(
      backgroundColor: theme.colorScheme.background,
      body: Column(
        children: [
          HomeHeader(
            running: _running,
            selectedCount: selectedCount,
            canRun: selectedCount > 0 && anySuite,
            enableThinking: settings.enableThinking,
            onThinkingChanged: (v) =>
                setState(() => settings.enableThinking = v),
            updateScore: settings.updateScore,
            onUpdateScoreChanged: (v) =>
                setState(() => settings.updateScore = v),
            onOpenScores: _openScores,
            onOpenModels: () => _open(paths.modelsDir),
            onOpenResults: () => _open(_lastOutDir ?? paths.resultsDir),
            onRun: _run,
            onStop: _stop,
          ),
          const Divider(height: 1),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 380, child: _sidebar()),
                const VerticalDivider(width: 1),
                Expanded(child: _main(theme)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sidebar() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ModelsCard(
          models: _models,
          modelsDir: paths.modelsDir,
          scanning: _scanning,
          running: _running,
          onRescan: _scan,
          onToggle: (m, v) => setState(() => m.selected = v),
          onSelectAll: (v) => setState(() {
            for (final m in _models) {
              if (m.info != null) {
                m.selected = v;
              }
            }
          }),
        ),
        const SizedBox(height: 16),
        SuitesCard(
          settings: settings,
          generalCount: _dataset?.general.length ?? 0,
          hallucinationCount: _dataset?.hallucination.length ?? 0,
          running: _running,
          onChanged: setState,
        ),
      ],
    );
  }

  Widget _main(ShadThemeData theme) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StatusCard(status: _status, progress: _progress, running: _running),
          const SizedBox(height: 12),
          Row(
            children: [
              _paneButton('Live log', LucideIcons.terminal, _Pane.log),
              const SizedBox(width: 6),
              _paneButton('Results', LucideIcons.chartBar, _Pane.results),
              const Spacer(),
              if (_lastOutDir != null)
                ShadButton.link(
                  onPressed: () => _open(p.join(_lastOutDir!, 'report.md')),
                  child: const Text('Open report.md'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ShadCard(
              padding: const EdgeInsets.all(12),
              child: switch (_pane) {
                _Pane.log => LogView(lines: _log, controller: _logScroll),
                _Pane.results =>
                  _lastReport == null
                      ? Center(
                          child: Text(
                            'Run the benchmark to see results here.',
                            style: theme.textTheme.muted,
                          ),
                        )
                      : ResultsTable(report: _lastReport!),
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _paneButton(String label, IconData icon, _Pane pane) => PaneButton(
    label: label,
    icon: icon,
    active: _pane == pane,
    onPressed: () => setState(() => _pane = pane),
  );
}
