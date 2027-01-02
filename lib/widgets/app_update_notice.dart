import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_update_controller.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import 'notice_card.dart';

/// Floats at the bottom of the screen while Google Play has a newer version,
/// so the weather stays where it is.
class AppUpdateNotice extends StatelessWidget {
  const AppUpdateNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final update = context.watch<AppUpdateController>();
    final version = update.offered;
    if (version == null) return const SizedBox.shrink();
    // Next to the buttons a large text would not fit.
    final isLargeText = MediaQuery.textScalerOf(context).scale(10) > 13;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 12),
      child: Dismissible(
        key: ValueKey(version),
        onDismissed: (_) => update.dismiss(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Material(
            elevation: 6,
            color: Theme.of(context).colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(AppTheme.borderRadius),
            child: isLargeText
                ? _buildCard(context, update)
                : _buildLine(context, update),
          ),
        ),
      ),
    );
  }

  Widget _buildLine(BuildContext context, AppUpdateController update) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSecondaryContainer;
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
        child: Row(
          children: [
            Icon(Icons.system_update, size: 20, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                l10n.appUpdateAvailable,
                style: theme.textTheme.bodyMedium?.copyWith(color: color),
              ),
            ),
            TextButton(
              onPressed: update.openStore,
              style: TextButton.styleFrom(
                foregroundColor: color,
                textStyle: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              child: Text(l10n.appUpdateOpen),
            ),
            IconButton(
              tooltip: l10n.notNow,
              onPressed: update.dismiss,
              icon: Icon(Icons.close, size: 20, color: color),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(BuildContext context, AppUpdateController update) {
    final l10n = context.l10n;
    return NoticeCard(
      icon: Icons.system_update,
      message: l10n.appUpdateAvailable,
      actions: [
        TextButton(onPressed: update.dismiss, child: Text(l10n.notNow)),
        TextButton(
          onPressed: update.openStore,
          child: Text(l10n.appUpdateOpen),
        ),
      ],
    );
  }
}
