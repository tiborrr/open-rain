import 'package:material_ui/material_ui.dart';

/// The small uppercase label above each dashboard section, so every section
/// is introduced the same way.
class SectionHeader extends StatelessWidget {
  final String text;

  const SectionHeader(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      // Not `header`: phones ignore that. On the web this becomes an <h2>.
      headingLevel: 2,
      child: Text(
        text,
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
