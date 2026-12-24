import 'dart:async';
import 'dart:io';

/// `flutter test` runs every test in here with this. No test may use the real
/// services: they are slow, and all developers share KNMI's small limit.
///
/// In `testWidgets`, Flutter's own block goes first: every request gets a 400.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  HttpOverrides.global = _NoNetwork();
  await testMain();
}

class _NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _NoClient();
}

/// Can be made and closed, as many services do without a request.
class _NoClient implements HttpClient {
  @override
  void close({bool force = false}) {}

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      throw UnsupportedError(
        'Tests do not use the network: $method $url. Take the answers from '
        'CannedServer(CannedWeather.rain).client(), in '
        'test/support/canned_weather.dart.',
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'Tests do not use the network: ${invocation.memberName}',
  );
}
