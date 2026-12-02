import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

class HomeHeader extends StatelessWidget {
  const HomeHeader({
    super.key,
    required this.running,
    required this.selectedCount,
    required this.canRun,
    required this.enableThinking,
    required this.onThinkingChanged,
    required this.updateScore,
    required this.onUpdateScoreChanged,
    required this.onOpenScores,
    required this.onOpenModels,
    required this.onOpenResults,
    required this.onRun,
    required this.onStop,
  });

  final bool running;
  final int selectedCount;
  final bool canRun;
  final bool enableThinking;
  final ValueChanged<bool> onThinkingChanged;
  final bool updateScore;
  final ValueChanged<bool> onUpdateScoreChanged;
  final VoidCallback onOpenScores;
  final VoidCallback onOpenModels;
  final VoidCallback onOpenResults;
  final VoidCallback onRun;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'On-device LLM Benchmark',
              style: theme.textTheme.h4,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 16),
          ShadButton.outline(
            leading: const Icon(LucideIcons.chartColumnBig, size: 16),
            onPressed: onOpenScores,
            child: const Text('Scores'),
          ),
          const SizedBox(width: 8),
          ShadButton.outline(
            leading: const Icon(LucideIcons.folderOpen, size: 16),
            onPressed: onOpenModels,
            child: const Text('Models folder'),
          ),
          const SizedBox(width: 8),
          ShadButton.outline(
            leading: const Icon(LucideIcons.fileChartColumn, size: 16),
            onPressed: onOpenResults,
            child: const Text('Results folder'),
          ),
          const SizedBox(width: 16),
          ShadSwitch(
            value: enableThinking,
            onChanged: running ? null : onThinkingChanged,
            label: const Text('Allow thinking'),
          ),
          const SizedBox(width: 16),
          ShadSwitch(
            value: updateScore,
            onChanged: running ? null : onUpdateScoreChanged,
            label: const Text('Update score'),
          ),
          const SizedBox(width: 16),
          if (running)
            ShadButton.destructive(
              leading: const Icon(LucideIcons.square, size: 16),
              onPressed: onStop,
              child: const Text('Stop'),
            )
          else
            ShadButton(
              leading: const Icon(LucideIcons.play, size: 16),
              onPressed: canRun ? onRun : null,
              child: Text(
                'Run on $selectedCount model${selectedCount == 1 ? '' : 's'}',
              ),
            ),
        ],
      ),
    );
  }
}
