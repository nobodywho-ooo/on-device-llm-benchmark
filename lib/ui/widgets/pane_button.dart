import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

class PaneButton extends StatelessWidget {
  const PaneButton({
    super.key,
    required this.label,
    required this.icon,
    required this.active,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final child = Text(label);
    final leading = Icon(icon, size: 16);

    return active
        ? ShadButton.secondary(
            size: ShadButtonSize.sm,
            leading: leading,
            onPressed: onPressed,
            child: child,
          )
        : ShadButton.ghost(
            size: ShadButtonSize.sm,
            leading: leading,
            onPressed: onPressed,
            child: child,
          );
  }
}
