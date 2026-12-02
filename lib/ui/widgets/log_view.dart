import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

/// Live log. When warnings or errors appear, the view splits side by side: the
/// full log on the left and, on the right, only the warning/error lines, each
/// prefixed with the model it came from.
class LogView extends StatefulWidget {
  const LogView({super.key, required this.lines, required this.controller});

  final List<String> lines;
  final ScrollController controller;

  @override
  State<LogView> createState() => _LogViewState();
}

class _LogViewState extends State<LogView> {
  final _issuesScroll = ScrollController();
  int _lastIssueCount = 0;

  static bool isIssue(String line) =>
      line.contains('⚠') || line.contains('ERROR');

  /// Warning/error lines with the model they belong to, taken from the
  /// runner's `━━ <file>  (...)` header lines.
  static List<String> issues(List<String> lines) {
    final out = <String>[];
    String? model;

    for (final l in lines) {
      final t = l.trimLeft();

      if (t.startsWith('━━ ')) {
        model = t
            .substring(3)
            .split('  ')
            .first
            .replaceAll(RegExp(r'\.gguf$', caseSensitive: false), '');
      } else if (isIssue(t)) {
        out.add(model == null ? t : '$model  $t');
      }
    }

    return out;
  }

  @override
  void dispose() {
    _issuesScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);

    if (widget.lines.isEmpty) {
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

    final issueStyle = style.copyWith(
      color: theme.colorScheme.destructive,
      fontWeight: FontWeight.w600,
    );

    final log = SelectionArea(
      child: ListView.builder(
        controller: widget.controller,
        itemCount: widget.lines.length,
        itemBuilder: (_, i) {
          final l = widget.lines[i];
          return Text(l, style: isIssue(l) ? issueStyle : style);
        },
      ),
    );

    final found = issues(widget.lines);

    if (found.isEmpty) {
      _lastIssueCount = 0;
      return log;
    }

    if (found.length > _lastIssueCount) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_issuesScroll.hasClients) {
          _issuesScroll.jumpTo(_issuesScroll.position.maxScrollExtent);
        }
      });
    }

    _lastIssueCount = found.length;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(flex: 3, child: log),
        const VerticalDivider(width: 24),
        Expanded(
          flex: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    LucideIcons.triangleAlert,
                    size: 14,
                    color: theme.colorScheme.destructive,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Warnings & errors (${found.length})',
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.small.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: SelectionArea(
                  child: ListView.builder(
                    controller: _issuesScroll,
                    itemCount: found.length,
                    itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(found[i], style: issueStyle),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
