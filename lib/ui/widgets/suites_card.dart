import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:llm_bench/core/settings.dart';

class SuitesCard extends StatelessWidget {
  const SuitesCard({
    super.key,
    required this.settings,
    required this.generalCount,
    required this.hallucinationCount,
    required this.running,
    required this.onChanged,
  });

  final BenchSettings settings;
  final int generalCount;
  final int hallucinationCount;
  final bool running;

  /// Wraps a mutation of [settings] so the parent can rebuild (e.g. `setState`).
  final void Function(VoidCallback update) onChanged;

  @override
  Widget build(BuildContext context) {
    return ShadCard(
      title: const Text('Suites'),
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _check(
              'Performance',
              'TTFT, decode & prefill tok/s',
              settings.runPerformance,
              (v) => settings.runPerformance = v,
            ),
            _check(
              'General knowledge',
              '$generalCount benchmark questions, model alone vs. with web search',
              settings.runKnowledge,
              (v) => settings.runKnowledge = v,
            ),
            _check(
              'Hallucination test',
              'Questions without an answer',
              settings.runHallucination,
              (v) => settings.runHallucination = v,
            ),
            _check(
              'Agentic',
              'Tool selection, order & arguments',
              settings.runAgentic,
              (v) => settings.runAgentic = v,
            ),
          ],
        ),
      ),
    );
  }

  Widget _check(String label, String sub, bool value, void Function(bool) set) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: ShadCheckbox(
        value: value,
        onChanged: running ? null : (v) => onChanged(() => set(v)),
        label: Text(label),
        sublabel: Text(sub),
      ),
    );
  }
}
