import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:llm_bench/core/runner.dart';
import 'package:llm_bench/utils/text_utils.dart';

class ModelsCard extends StatelessWidget {
  const ModelsCard({
    super.key,
    required this.models,
    required this.modelsDir,
    required this.scanning,
    required this.running,
    required this.onRescan,
    required this.onToggle,
  });

  final List<ModelEntry> models;
  final String modelsDir;
  final bool scanning;
  final bool running;
  final VoidCallback onRescan;
  final void Function(ModelEntry model, bool selected) onToggle;

  @override
  Widget build(BuildContext context) {
    return ShadCard(
      title: Row(
        children: [
          const Text('Models'),
          const Spacer(),
          ShadIconButton.ghost(
            icon: scanning
                ? const SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(LucideIcons.refreshCw, size: 16),
            onPressed: running ? null : onRescan,
          ),
        ],
      ),
      description: const Text('Every .gguf in models folder'),
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: models.isEmpty
            ? ShadAlert(
                icon: const Icon(LucideIcons.info),
                title: const Text('No models found'),
                description: Text(
                  'Drop .gguf files into\n$modelsDir\nthen press refresh.',
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [for (final m in models) _modelRow(m)],
              ),
      ),
    );
  }

  Widget _modelRow(ModelEntry m) {
    final info = m.info;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: ShadCheckbox(
        value: m.selected,
        onChanged: running || info == null ? null : (v) => onToggle(m, v),
        label: Text(m.fileName, overflow: TextOverflow.ellipsis),
        sublabel: Text(
          info == null
              ? 'Unreadable: ${m.error}'
              : '${fmt(info.paramsBillions, 2)}B params · ${info.quantization ?? '?'} · '
                    '${fmt(info.fileSizeGb, 2)} GB · ${info.architecture ?? '?'}',
        ),
      ),
    );
  }
}
