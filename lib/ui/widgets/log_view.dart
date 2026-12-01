import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

class LogView extends StatelessWidget {
  const LogView({super.key, required this.lines, required this.controller});

  final List<String> lines;
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    if (lines.isEmpty) {
      return Center(
        child: Text(
          'Select models and press Run.',
          style: theme.textTheme.muted,
        ),
      );
    }
    final style = theme.textTheme.small.copyWith(
      fontFamily: 'Menlo',
      fontSize: 12,
      height: 1.5,
    );
    return SelectionArea(
      child: ListView.builder(
        controller: controller,
        itemCount: lines.length,
        itemBuilder: (_, i) => Text(lines[i], style: style),
      ),
    );
  }
}
