import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// A message above the dashboard, with what the user can do about it.
class NoticeCard extends StatelessWidget {
  const NoticeCard({
    super.key,
    required this.icon,
    required this.message,
    this.actions = const [],
    this.isWarning = false,
  });

  final IconData icon;
  final String message;

  /// Buttons, shown below the message.
  final List<Widget> actions;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (background, foreground) = isWarning
        ? (colors.tertiaryContainer, colors.onTertiaryContainer)
        : (colors.secondaryContainer, colors.onSecondaryContainer);
    return Semantics(
      container: true,
      liveRegion: isWarning,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(16, 12, 12, actions.isEmpty ? 12 : 4),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(AppTheme.borderRadius),
        ),
        child: TextButtonTheme(
          data: TextButtonThemeData(
            style: TextButton.styleFrom(
              foregroundColor: foreground,
              textStyle: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 20, color: foreground),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      message,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: foreground,
                      ),
                    ),
                  ),
                ],
              ),
              if (actions.isNotEmpty)
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(alignment: WrapAlignment.end, children: actions),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
