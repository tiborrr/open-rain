import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/services/location_service.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _FailingLocationService extends LocationService {
  @override
  Future<Position> getCurrentPosition({bool askPermission = false}) async {
    throw Exception('GPS disabled');
  }
}

class _SuccessfulLocationService extends LocationService {
  @override
  Future<Position> getCurrentPosition({bool askPermission = false}) async {
    return Position(
      latitude: 51.9244,
      longitude: 4.4777,
      timestamp: DateTime.now(),
      accuracy: 5.0,
      altitude: 0,
      heading: 0,
      speed: 0,
      speedAccuracy: 0,
      altitudeAccuracy: 0,
      headingAccuracy: 0,
    );
  }

  @override
  Future<String?> getCityFromCoordinates(double lat, double lon) async {
    return 'Rotterdam';
  }
}

/// Device at [lat], [lon]; the geocoder answers [city] and counts its calls.
class _MovingLocationService extends LocationService {
  _MovingLocationService(this.lat, this.lon, this.city)
      : super(prefs: SharedPreferencesAsync());

  final double lat;
  final double lon;
  final String? city;
  int geocoded = 0;

  @override
  Future<Position> getCurrentPosition({bool askPermission = false}) async => Position(
        latitude: lat,
        longitude: lon,
        timestamp: DateTime.now(),
        accuracy: 2000,
        altitude: 0,
        heading: 0,
        speed: 0,
        speedAccuracy: 0,
        altitudeAccuracy: 0,
        headingAccuracy: 0,
      );

  @override
  Future<String?> getCityFromCoordinates(double lat, double lon) async {
    geocoded++;
    return city;
  }
}

/// The geolocator plugin, as far as the app uses it.
class _FakeGeolocator extends GeolocatorPlatform {
  LocationPermission permission = LocationPermission.whileInUse;
  int asked = 0;
  Position? last;
  Position? current;

  static Position at(double lat, {Duration age = Duration.zero}) => Position(
        latitude: lat,
        longitude: 5,
        timestamp: DateTime.now().subtract(age),
        accuracy: 2000,
        altitude: 0,
        heading: 0,
        speed: 0,
        speedAccuracy: 0,
        altitudeAccuracy: 0,
        headingAccuracy: 0,
      );

  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async {
    asked++;
    return permission;
  }

  /// `null` throws, as the plugin does in a browser.
  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async => last ?? (throw UnsupportedError('web'));
  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async => current ?? (throw Exception('no fix'));
}

class _NamedLocationService extends LocationService {
  @override
  Future<String?> getCityFromCoordinates(double lat, double lon) async =>
      'City $lat';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Location Models Tests', () {
    test('ResolvedLocation equality and fields', () {
      const loc1 = ResolvedLocation(
        lat: 52.3676,
        lon: 4.9041,
        name: 'Amsterdam',
      );
      const loc2 = ResolvedLocation(
        lat: 52.3676,
        lon: 4.9041,
        name: 'Amsterdam',
      );
      const loc3 = ResolvedLocation(
        lat: 52.0,
        lon: 5.0,
        name: 'Utrecht',
        isFallback: true,
      );

      expect(loc1, equals(loc2));
      expect(loc1.hashCode, equals(loc2.hashCode));
      expect(loc1, isNot(equals(loc3)));
      expect(loc3.isFallback, isTrue);
    });

    test('LocationResult equality and getters', () {
      const res1 = LocationResult(
        name: 'Utrecht',
        latitude: 52.0907,
        longitude: 5.1214,
      );
      const res2 = LocationResult(
        name: 'Utrecht',
        latitude: 52.0907,
        longitude: 5.1214,
      );

      expect(res1, equals(res2));
      expect(res1.lat, 52.0907);
      expect(res1.lon, 5.1214);
    });
  });

  group('LocationService / LocationProvider Implementation Tests', () {
    test('getCurrentLocation falls back safely when GPS throws', () async {
      final service = _FailingLocationService();
      final resolved = await service.getCurrentLocation();

      expect(resolved.isFallback, isTrue);
      expect(resolved.lat, LocationService.defaultFallbackLat);
      expect(resolved.lon, LocationService.defaultFallbackLon);
      expect(resolved.name, LocationService.defaultFallbackName);
    });

    test('getCurrentLocation returns resolved coordinate and city name on success', () async {
      final service = _SuccessfulLocationService();
      final resolved = await service.getCurrentLocation();

      expect(resolved.isFallback, isFalse);
      expect(resolved.lat, 51.9244);
      expect(resolved.lon, 4.4777);
      expect(resolved.name, 'Rotterdam');
    });
  });

  group('LocationService remembers the last place', () {
    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
    });

    test('a later start nearby reuses it without geocoding', () async {
      final first = _MovingLocationService(52.2550, 6.1639, 'Deventer');
      final home = await first.getCurrentLocation();
      expect(home.name, 'Deventer');
      await pumpEventQueue();

      // A new app start, a few hundred metres away.
      final second = _MovingLocationService(52.2580, 6.1660, 'Elsewhere');
      final resolved = await second.getCurrentLocation();
      expect(second.geocoded, 0);
      expect(resolved, home);
    });

    test('a place without a name is remembered, until it has one', () async {
      // As in a browser, where nothing names places.
      final home = await _MovingLocationService(
        52.2550,
        6.1639,
        null,
      ).getCurrentLocation();
      expect(home.name, isNull);
      await pumpEventQueue();

      final second = _MovingLocationService(52.2580, 6.1660, 'Deventer');
      final resolved = await second.getCurrentLocation();
      expect((resolved.lat, resolved.lon), (home.lat, home.lon));
      expect(resolved.name, 'Deventer');
    });

    test('a start more than 1 km away geocodes a new place', () async {
      await _MovingLocationService(52.2550, 6.1639, 'Deventer')
          .getCurrentLocation();
      await pumpEventQueue();

      final apeldoorn = _MovingLocationService(52.2112, 5.9699, 'Apeldoorn');
      final resolved = await apeldoorn.getCurrentLocation();
      expect(apeldoorn.geocoded, 1);
      expect(resolved.name, 'Apeldoorn');
      expect(resolved.lat, 52.2112);
    });
  });

  group('LocationService on the device', () {
    late _FakeGeolocator device;
    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      GeolocatorPlatform.instance = device = _FakeGeolocator();
    });

    test('works in a browser, which has no last known position', () async {
      device.current = _FakeGeolocator.at(53);
      final place = await _NamedLocationService().getCurrentLocation();
      expect(place.isFallback, isFalse);
      expect(place.lat, 53);
    });

    test('an old position only counts without a new one', () async {
      device.last = _FakeGeolocator.at(51, age: const Duration(hours: 5));
      device.current = _FakeGeolocator.at(53);
      expect((await _NamedLocationService().getCurrentLocation()).lat, 53);
      device.current = null;
      expect((await _NamedLocationService().getCurrentLocation()).lat, 51);
    });

    test('without any position it is the last place, not Amsterdam', () async {
      device.current = _FakeGeolocator.at(53);
      await _NamedLocationService().getCurrentLocation();
      await pumpEventQueue();
      device.current = null;
      final place = await _NamedLocationService().getCurrentLocation();
      expect(place.name, 'City 53.0');
      expect(place.isFallback, isFalse);
    });

    test('asks for permission only when told to', () async {
      device.permission = LocationPermission.denied;
      final service = _NamedLocationService();
      expect(await service.needsPermission(), isTrue);
      expect((await service.getCurrentLocation()).isFallback, isTrue);
      expect(device.asked, 0);
      await service.getCurrentLocation(askPermission: true);
      expect(device.asked, 1);
    });
  });
}
