import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:llm_bench/core/paths.dart';
import 'package:llm_bench/core/score.dart';
import 'package:llm_bench/ui/scores/bar_chart.dart';
import 'package:llm_bench/ui/scores/model_colors.dart';

/// Argument that marks a window as the Scores window (see `main.dart`).
const scoresWindowArgument = 'scores';

class ScoresApp extends StatelessWidget {
  const ScoresApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ShadApp(
      title: 'Intelligence Score',
      debugShowCheckedModeBanner: false,
      theme: ShadThemeData(
        brightness: Brightness.light,
        colorScheme: const ShadZincColorScheme.light(),
      ),
      darkTheme: ShadThemeData(
        brightness: Brightness.dark,
        colorScheme: const ShadZincColorScheme.dark(),
      ),
      home: const ScoresScreen(),
    );
  }
}

class ScoresScreen extends StatefulWidget {
  const ScoresScreen({super.key});

  @override
  State<ScoresScreen> createState() => _ScoresScreenState();
}

class _ScoresScreenState extends State<ScoresScreen> {
  final _dir = BenchPaths(resolveBenchRoot()).scoreDir;
  List<ModelScore> _scores = [];
  StreamSubscription<FileSystemEvent>? _watch;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
    // Reload when a run rewrites the score files.
    Directory(_dir).create(recursive: true).then((d) {
      _watch = d.watch().listen((_) {
        _debounce?.cancel();
        _debounce = Timer(const Duration(milliseconds: 300), _load);
      });
    });
  }

  @override
  void dispose() {
    _watch?.cancel();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final s = await readScores(_dir);
    if (mounted) setState(() => _scores = s);
  }

  @override
  Widget build(BuildContext context) => ScoresView(
    scores: _scores,
    onReload: _load,
    onOpenFolder: () => Process.run('open', [_dir]),
  );
}

/// The charts, given the scores (no file access, so it can be tested alone).
class ScoresView extends StatelessWidget {
  const ScoresView({
    super.key,
    required this.scores,
    this.onReload,
    this.onOpenFolder,
  });

  final List<ModelScore> scores;
  final VoidCallback? onReload;
  final VoidCallback? onOpenFolder;

  String _label(ModelScore s) {
    final name = shortModelName(s.model);
    return s.thinking ? '$name\n(thinking)' : name;
  }

  String _tooltip(ModelScore s, String metric, String value) {
    final d = s.updatedAt.toLocal();
    String two(int x) => x.toString().padLeft(2, '0');
    return '${s.model}\n$metric: $value\n'
        'Thinking ${s.thinking ? 'on' : 'off'} · updated ${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  List<BarDatum> _bars(
    double? Function(ModelScore) value,
    String metric, {
    required bool percent,
  }) {
    final sorted = scores.where((s) => value(s) != null).toList()
      ..sort((a, b) => value(b)!.compareTo(value(a)!));
    return [
      for (final s in sorted)
        () {
          final v = percent ? value(s)! * 100 : value(s)!;
          final text = percent
              ? '${v.toStringAsFixed(0)}%'
              : v.toStringAsFixed(1);
          return BarDatum(
            _label(s),
            v,
            text,
            _tooltip(s, metric, text),
            color: (dark) =>
                modelBrandColor(s.model, s.architecture, dark: dark),
            logo: modelLogo(s.model, s.architecture),
          );
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    return Scaffold(
      backgroundColor: theme.colorScheme.background,
      body: scores.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'No scores yet.\nTurn on "Update score" in the main window and run the benchmark '
                  'with General knowledge, Hallucination test and Agentic selected (in one run or several).',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.muted,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Intelligence Score',
                        style: theme.textTheme.h3,
                      ),
                    ),
                    ShadButton.outline(
                      leading: const Icon(LucideIcons.folderOpen, size: 16),
                      onPressed: onOpenFolder,
                      child: const Text('Score folder'),
                    ),
                    const SizedBox(width: 8),
                    ShadButton.outline(
                      leading: const Icon(LucideIcons.refreshCw, size: 16),
                      onPressed: onReload,
                      child: const Text('Reload'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Average of Model alone, With web search, Hallucination-free and Agentic, each weighted 25%, on a 0–100 scale. '
                  'Higher is better.',
                  style: theme.textTheme.muted,
                ),
                const SizedBox(height: 16),
                ShadCard(
                  child: ScoreBarChart(
                    data: _bars(
                      (s) => s.score,
                      'Intelligence Score',
                      percent: false,
                    ),
                    height: 380,
                  ),
                ),
                const SizedBox(height: 24),
                _densityCard(),
                const SizedBox(height: 24),
                LayoutBuilder(
                  builder: (context, c) {
                    final twoCols = c.maxWidth >= 900;
                    final cards = [
                      for (final e in scoreComponents.entries)
                        ShadCard(
                          title: Text(e.value),
                          description: Text(_componentHelp[e.key]!),
                          child: Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: ScoreBarChart(
                              data: _bars(
                                (s) => s.components[e.key],
                                e.value,
                                percent: true,
                              ),
                              height: 300,
                            ),
                          ),
                        ),
                    ];
                    if (!twoCols) {
                      return Column(
                        children: [
                          for (final card in cards)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: card,
                            ),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        for (var i = 0; i < cards.length; i += 2)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: cards[i]),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: i + 1 < cards.length
                                      ? cards[i + 1]
                                      : const SizedBox(),
                                ),
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
    );
  }
}

extension on ScoresView {
  Widget _densityCard() {
    final data = _bars(
      (s) => s.density,
      'Intelligence Density',
      percent: false,
    );
    final (max, ticks) = niceScale(
      data.isEmpty
          ? 1
          : data.map((d) => d.value).reduce((a, b) => a > b ? a : b),
    );
    return ShadCard(
      title: const Text('Intelligence Density'),
      description: const Text(
        'Intelligence Score per billion parameters (score ÷ size in B). Higher means more capability for its size.',
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: ScoreBarChart(data: data, max: max, ticks: ticks, height: 340),
      ),
    );
  }
}

/// Axis top and 5 evenly spaced ticks (0 … max) on a 1/2/2.5/5 × 10ⁿ step.
(double, List<double>) niceScale(double maxValue) {
  final raw = maxValue / 4;
  var mag = 1.0;
  while (mag * 10 <= raw) {
    mag *= 10;
  }
  while (mag > raw && mag > 1e-6) {
    mag /= 10;
  }
  final step = [
    1,
    2,
    2.5,
    5,
    10,
  ].map((m) => m * mag).firstWhere((s) => s >= raw, orElse: () => 10 * mag);
  return (step * 4, [for (var i = 0; i <= 4; i++) step * i]);
}

const _componentHelp = {
  'model_alone': 'General knowledge accuracy, question only',
  'with_web_search': 'General knowledge accuracy, web search results given',
  'hallucination_free': 'Unknowable questions answered "I don\'t know"',
  'agentic': 'Tool-calling cases passed',
};
