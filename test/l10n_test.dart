// Keeps the translations complete. When a feature adds text:
//   1. put it in lib/l10n/app_en.arb, with an "@key" description,
//   2. translate it in every other lib/l10n/app_<lang>.arb,
//   3. use it in code as `context.l10n.key` (or `deviceLocalizations().key`
//      where there is no BuildContext).
// These tests fail when a step is missed.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/l10n/l10n.dart';

const _l10nDir = 'lib/l10n';

/// Translations that are the same as English on purpose.
const _sameAsEnglish = <String, Set<String>>{
  'fr': {
    'minimumShort',
    'maximumShort',
    'ozone',
    'radarTimeValue',
    'knmiCodeOrange',
    'hoursAndMinutes',
  },
  'nl': {
    'minimumShort',
    'maximumShort',
    'moonHalf',
    'recentPlaces',
    'windLabel',
    'radarTimeValue',
  },
  'de': {
    'minimumShort',
    'maximumShort',
    'windLabel',
    'radarTimeValue',
    'unitsImperial',
  },
};

/// Text in code that is the same in every language: names, units and
/// symbols. Add a literal here only when it must not be translated.
const _untranslatedText = <String>{
  // A part of a PNG file.
  'PLTE',
  'Open Rain',
  'OpenFreeMap',
  '© OpenMapTiles',
  // Data providers in the footer and warning badge.
  'KNMI',
  'Met Office',
  'Environment Agency',
  'Open-Meteo.com · KNMI · EUMETNET OPERA · MeteoAlarm · GeoNamesn',
  'OpenFreeMap © OpenMapTiles · © OpenStreetMap',
  'AQI',
  'Amsterdam',
  ' mm',
  ' mm/h',
  ' km/h',
  ' in',
  'mm/h',
  'in/h',
};

/// Literals that look like words but are code: HTTP, XML and WMS
/// names.
const _codeText = <String>{
  'Authorization',
  'Layer',
  'Name',
  'Dimension',
  'PT',
  'TIME',
  'rate limit',
  // CAP placeholder and issuer matchers in the warnings parser.
  'no instructions available',
  'geen instructies beschikbaar',
  'met office',
  'environment agency',
  // A browser API, and countries.
  'Notification',
  'US',
  'PR',
  'GU',
  'VI',
};

void main() {
  final arbs = _readArbs();
  final english = arbs['en']!;
  final keys = _messageKeys(english);

  group('Translations', () {
    test('English is the template and every language has an ARB file', () {
      expect(arbs.keys, contains('en'));
      expect(
        AppLocalizations.supportedLocales.map((l) => l.toLanguageTag()).toSet(),
        arbs.keys.toSet(),
        reason: 'Run `tool/flutter pub get` to regenerate the translations.',
      );
    });

    for (final lang in arbs.keys.where((l) => l != 'en')) {
      test('$lang has every English text, translated', () {
        final arb = arbs[lang]!;
        final problems = <String>[];

        for (final key in keys) {
          final value = arb[key];
          if (value is! String || value.trim().isEmpty) {
            problems.add('$key: missing');
            continue;
          }
          final en = english[key] as String;
          if (value == en && !(_sameAsEnglish[lang]?.contains(key) ?? false)) {
            problems.add('$key: still English ("$en")');
          }
          final want = _placeholders(en);
          final got = _placeholders(value);
          if (!_sameSet(want, got)) {
            problems.add('$key: placeholders $got, English has $want');
          }
        }
        for (final key in _messageKeys(arb)) {
          if (!keys.contains(key)) {
            problems.add('$key: not in app_en.arb');
          }
        }
        for (final key in arb.keys.where((k) => k.startsWith('@') && k != '@@locale')) {
          problems.add('$key: descriptions belong in app_en.arb only');
        }

        expect(
          problems,
          isEmpty,
          reason: 'Fix lib/l10n/app_$lang.arb. Texts that must stay English '
              'go in _sameAsEnglish in test/l10n_test.dart.',
        );
      });
    }

    test('every English text has a description for translators', () {
      final missing = keys.where((k) {
        final meta = english['@$k'];
        return meta is! Map || (meta['description'] as String? ?? '').isEmpty;
      });
      expect(missing, isEmpty);
    });

    test('every text is used in the app', () {
      final code = _dartFiles().map((f) => f.readAsStringSync()).join('\n');
      final unused = keys.where(
        (k) => !RegExp('\\.${RegExp.escape(k)}\\b').hasMatch(code),
      );
      expect(
        unused,
        isEmpty,
        reason: 'Remove texts the app no longer shows from every ARB file.',
      );
    });

    test('iOS and macOS declare every language', () {
      for (final plist in ['ios/Runner/Info.plist', 'macos/Runner/Info.plist']) {
        final content = File(plist).readAsStringSync();
        final match = RegExp(
          r'<key>CFBundleLocalizations</key>\s*<array>(.*?)</array>',
          dotAll: true,
        ).firstMatch(content);
        expect(match, isNotNull, reason: '$plist has no CFBundleLocalizations');
        final declared = RegExp(r'<string>([^<]+)</string>')
            .allMatches(match!.group(1)!)
            .map((m) => m.group(1))
            .toSet();
        expect(
          declared,
          arbs.keys.toSet(),
          reason: 'List every language in CFBundleLocalizations in $plist, '
              'or the system will not offer it.',
        );
      }
    });
  });

  test('the app has no untranslated text in code', () {
    final problems = <String>[];
    for (final file in _dartFiles()) {
      for (final literal in _stringLiterals(file.readAsStringSync())) {
        if (literal.forDevelopers || !_looksLikeText(literal.text)) continue;
        if (_untranslatedText.contains(literal.text)) continue;
        if (_codeText.contains(literal.text)) continue;
        problems.add('${file.path}:${literal.line}: "${literal.text}"');
      }
    }
    expect(
      problems,
      isEmpty,
      reason: 'Move this text to lib/l10n/app_en.arb, translate it in every '
          'lib/l10n/app_<lang>.arb and use context.l10n. Names, units and '
          'symbols that stay the same go in _untranslatedText in '
          'test/l10n_test.dart.',
    );
  });

  // The guard itself must find text, or the test above passes on nothing.
  test('the text finder sees text and skips code', () {
    const source = r"""
import 'package:x/y.dart';
// A comment with 'Quoted Words' in it.
final a = Text('Hello world');
final b = Text("Rain in ${minutes(context, 'min')} now");
final c = 'precipitation,weather_code';
final d = map['european_aqi'];
debugPrint('Developer text: $e');
throw Exception(
  'Failed to load '
  'the thing',
);
final h = {'Accept': 'application/json', 'User Agent': 'x'};
final i = ok ? 'Yes please' : 'No thanks';
final e = '''Multi
line''';
final f = 'Search';
final g = r'C:\Raw Path';
final j = Column(children: [
  Btn(onTap: () => debugPrint('dev only'), label: 'After a log'),
  Text('Wind & rain'),
  Text('Loading...'),
]);
final k = Failure(reason: 'internal', title: 'Shown title');
""";
    final found = _stringLiterals(source)
        .where((l) => !l.forDevelopers)
        .where((l) => _looksLikeText(l.text))
        .map((l) => l.text)
        .toList();
    expect(found, [
      'Hello world',
      'Rain in  now',
      'Yes please',
      'No thanks',
      'Multi\nline',
      'Search',
      r'C:\Raw Path',
      'After a log',
      'Wind & rain',
      'Loading...',
      'Shown title',
    ]);
  });
}

// -----------------------------------------------------------------------------
// ARB files
// -----------------------------------------------------------------------------

Map<String, Map<String, dynamic>> _readArbs() {
  final arbs = <String, Map<String, dynamic>>{};
  for (final file in Directory(_l10nDir).listSync().whereType<File>()) {
    final name = file.uri.pathSegments.last;
    final match = RegExp(r'^app_(.+)\.arb$').firstMatch(name);
    if (match == null) continue;
    arbs[match.group(1)!] =
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  }
  return arbs;
}

Iterable<String> _messageKeys(Map<String, dynamic> arb) =>
    arb.keys.where((k) => !k.startsWith('@'));

/// Placeholder names in an ICU message: `{name}` and `{name, plural, ...}`,
/// but not plural branches such as `other{days}`.
Set<String> _placeholders(String message) => RegExp(r'(?<![\w=])\{(\w+)\s*[,}]')
    .allMatches(message)
    .map((m) => m.group(1)!)
    .toSet();

bool _sameSet(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);

// -----------------------------------------------------------------------------
// Text in code
// -----------------------------------------------------------------------------

/// Every Dart file of the app, without the generated translations.
Iterable<File> _dartFiles() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'))
    .where((f) => !f.path.startsWith('$_l10nDir/app_localizations'));

/// True when [context], the code of the statement before a literal, shows
/// only developers see it: a directive, a `toString`, or the literal is an
/// argument of a log, error, assert or diagnostic, or a `reason:` or
/// `failure:` argument.
bool _isDeveloperText(String context) {
  if (RegExp(r'^\s*(import|export|part)\b|toString\(\)\s*=>')
      .hasMatch(context)) {
    return true;
  }
  // Drop finished calls and lists, so `f: () => debugPrint('x'), child:`
  // does not count for the arguments after it.
  var open = context;
  for (var before = ''; before != open;) {
    before = open;
    open = open.replaceAll(RegExp(r'\([^()\[\]]*\)|\[[^()\[\]]*\]'), ' ');
  }
  // The call or list the literal is in, and its own argument.
  final at = open.lastIndexOf(RegExp(r'[(\[]'));
  final callee = at < 0 ? '' : open.substring(0, at).trimRight();
  final argument = open.substring(at + 1).split(',').last;
  return RegExp(
        r'(\b(debugPrint|print|log|assert)|@pragma|Exception|Error|'
        r'Diagnostics\w*)(<[^>]*>)?$',
      ).hasMatch(callee) ||
      RegExp(r'\bthrow\b|\b(reason|failure):').hasMatch(argument);
}

/// True when [text] reads like words for people, not a key, id, URL, path,
/// query or format.
bool _looksLikeText(String text) {
  // No word, only numbers and symbols such as '°'.
  if (!RegExp(r'\p{L}{2,}', unicode: true).hasMatch(text)) return false;
  final trimmed = text.trim();
  // One token without spaces: a capitalised word is text ("Search"),
  // anything else is code ("rain_alerts", "api.open-meteo.com", "rainCheck").
  if (!trimmed.contains(RegExp(r'\s'))) {
    return RegExp(r'^\p{Lu}[\p{Ll}\p{Lu}]*[.!?:…]*$', unicode: true)
        .hasMatch(trimmed);
  }
  // Several tokens, but URL, path or query parts: code.
  return !RegExp(r'://|^/|=|\$').hasMatch(trimmed);
}

class _Literal {
  _Literal(this.text, this.line, {required this.forDevelopers});

  /// The literal's text, with each interpolation replaced by nothing.
  final String text;
  final int line;

  /// Only developers see it: a log, error or map key (see [_isDeveloperText]).
  final bool forDevelopers;
}

/// The string literals in Dart [source], skipping comments and following
/// interpolations, also when they contain strings themselves.
List<_Literal> _stringLiterals(String source) {
  final found = <_Literal>[];
  var i = 0;
  var line = 1;

  void advance() {
    if (source[i] == '\n') line++;
    i++;
  }

  bool at(String s) => source.startsWith(s, i);

  late void Function({required bool untilBrace}) code;

  /// Code of the current statement so far, per nesting level.
  final statement = <StringBuffer>[];

  void string() {
    final context = statement.last.toString();
    final raw = at('r');
    if (raw) advance();
    final quote = source[i];
    final triple = at(quote * 3);
    final end = triple ? quote * 3 : quote;
    final startLine = line;
    for (var k = 0; k < end.length; k++) {
      advance();
    }
    final text = StringBuffer();
    while (i < source.length && !at(end)) {
      if (!triple && source[i] == '\n') break;
      if (!raw && source[i] == r'\') {
        advance();
        if (i < source.length) {
          text.write(source[i]);
          advance();
        }
      } else if (!raw && at(r'${')) {
        advance();
        advance();
        code(untilBrace: true);
        if (i < source.length) advance(); // the closing brace
      } else if (!raw && source[i] == r'$') {
        advance();
        while (i < source.length &&
            RegExp(r'\w').hasMatch(source[i])) {
          advance();
        }
      } else {
        text.write(source[i]);
        advance();
      }
    }
    for (var k = 0; k < end.length && i < source.length; k++) {
      advance();
    }
    // A map key: first in a `{` or after a `,`, and followed by `:`.
    final rest = source.substring(i).trimLeft();
    final before = context.trimRight();
    final mapKey = rest.startsWith(':') &&
        !rest.startsWith('::') &&
        (before.isEmpty || before.endsWith(','));
    found.add(_Literal(
      text.toString(),
      startLine,
      forDevelopers: mapKey || _isDeveloperText(context),
    ));
    // Adjacent literals ('a' 'b') share the statement context.
    statement.last.write(' ');
  }

  code = ({required bool untilBrace}) {
    var depth = 0;
    statement.add(StringBuffer());
    void read() {
      statement.last.write(source[i]);
      advance();
    }

    while (i < source.length) {
      if (at('//')) {
        while (i < source.length && source[i] != '\n') {
          advance();
        }
      } else if (at('/*')) {
        while (i < source.length && !at('*/')) {
          advance();
        }
        if (i < source.length) {
          advance();
          advance();
        }
      } else if (at("r'") || at('r"')) {
        final before = i == 0 ? '' : source[i - 1];
        if (RegExp(r'\w').hasMatch(before)) {
          advance();
        } else {
          string();
        }
      } else if (source[i] == "'" || source[i] == '"') {
        string();
      } else if (source[i] == '{' || source[i] == ';') {
        if (source[i] == '{') depth++;
        advance();
        statement.last.clear();
      } else if (source[i] == '}') {
        if (untilBrace && depth == 0) {
          statement.removeLast();
          return;
        }
        depth--;
        advance();
        statement.last.clear();
      } else {
        read();
      }
    }
    statement.removeLast();
  };

  code(untilBrace: false);
  return found;
}
