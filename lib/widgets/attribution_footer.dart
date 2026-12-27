import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/l10n.dart';

/// Names the data providers at the bottom of the dashboard, as their licences
/// require. A tap lists them with links, and the privacy policy.
class AttributionFooter extends StatelessWidget {
  const AttributionFooter({super.key});

  static const _names =
      'Open-Meteo.com · KNMI · EUMETNET OPERA · MeteoAlarm · GeoNames\n'
      'OpenFreeMap © OpenMapTiles · © OpenStreetMap';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Center(
      child: TextButton(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => const _SourcesDialog(),
        ),
        style: TextButton.styleFrom(
          foregroundColor: color,
          padding: const EdgeInsets.all(12),
        ),
        child: Column(
          children: [
            Text(
              _names,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
            const SizedBox(height: 4),
            Text(
              context.l10n.sourcesAndPrivacy,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: color,
                decoration: TextDecoration.underline,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SourcesDialog extends StatelessWidget {
  const _SourcesDialog();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final links = [
      (l10n.attributionWeatherData, 'https://open-meteo.com/'),
      (l10n.attributionRadar, 'https://dataplatform.knmi.nl/'),
      (
        l10n.attributionOperaRadar,
        'https://www.eumetnet.eu/observations/opera-radar-animation/',
      ),
      (l10n.attributionWarnings, 'https://meteoalarm.org/'),
      ('OpenFreeMap', 'https://openfreemap.org/'),
      ('© OpenMapTiles', 'https://www.openmaptiles.org/'),
      (
        l10n.attributionOpenStreetMap,
        'https://www.openstreetmap.org/copyright',
      ),
      (l10n.attributionGeocoding, 'https://www.geonames.org/'),
      (
        l10n.privacyPolicy,
        'https://tiborrr.github.io/open-rain/privacy-policy/',
      ),
    ];
    return AlertDialog(
      title: Text(l10n.sourcesAndPrivacy),
      contentPadding: const EdgeInsets.symmetric(vertical: 16),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (label, url) in links)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                title: Text(label),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => launchUrl(
                  Uri.parse(url),
                  mode: LaunchMode.externalApplication,
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.close),
        ),
      ],
    );
  }
}
