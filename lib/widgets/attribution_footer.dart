import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/l10n.dart';

/// A small footer shown at the bottom of the dashboard that satisfies the
/// attribution requirements of the data providers used by this app.
class AttributionFooter extends StatelessWidget {
  const AttributionFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24.0),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 4,
        runSpacing: 4,
        children: [
          _AttributionLink(
            label: l10n.attributionWeatherData,
            url: 'https://open-meteo.com/',
          ),
          Text('·', style: _style(context)),
          _AttributionLink(
            label: l10n.attributionRadar,
            url: 'https://dataplatform.knmi.nl/',
          ),
          Text('·', style: _style(context)),
          const _AttributionLink(
            label: 'OpenFreeMap',
            url: 'https://openfreemap.org/',
          ),
          const _AttributionLink(
            label: '© OpenMapTiles',
            url: 'https://www.openmaptiles.org/',
          ),
          _AttributionLink(
            label: l10n.attributionOpenStreetMap,
            url: 'https://www.openstreetmap.org/copyright',
          ),
          Text('·', style: _style(context)),
          _AttributionLink(
            label: l10n.privacyPolicy,
            url: 'https://tiborrr.github.io/open-rain/privacy-policy/',
          ),
        ],
      ),
    );
  }

  TextStyle _style(BuildContext context) => Theme.of(context)
      .textTheme
      .bodySmall!
      .copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
}

class _AttributionLink extends StatelessWidget {
  final String label;
  final String url;

  const _AttributionLink({required this.label, required this.url});

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall!.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        );
    final linkStyle = style.copyWith(
      decoration: TextDecoration.underline,
      decorationColor: Theme.of(context).colorScheme.onSurfaceVariant,
    );

    return RichText(
      text: TextSpan(
        text: label,
        style: linkStyle,
        recognizer: TapGestureRecognizer()
          ..onTap = () => launchUrl(
                Uri.parse(url),
                mode: LaunchMode.externalApplication,
              ),
      ),
    );
  }
}
