import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../constants/knmi_radar_constants.dart';
import '../domain/models/precipitation_nowcast.dart';
import '../domain/models/radar_frame.dart';
import '../domain/models/weather_models.dart';
import '../domain/repositories/weather_repository.dart';
import '../providers/radar_provider.dart';
import '../providers/warnings_provider.dart';
import '../utils/result.dart';
import 'weather_alert_analyzer.dart';

/// Service coordinating short-term precipitation nowcasts.
///
/// Coordinates [RadarProvider] and [WeatherRepository] to fuse radar imagery
/// frames with high-resolution point precipitation series and weather
/// conditions.
class PrecipitationNowcastService {
  PrecipitationNowcastService({
    required RadarProvider radarProvider,
    required WeatherRepository weatherProvider,
    WeatherWarningsProvider? warningsProvider,
  })  : _radarProvider = radarProvider,
        _weatherProvider = weatherProvider,
        _warningsProvider = warningsProvider;

  final RadarProvider _radarProvider;
  final WeatherRepository _weatherProvider;
  final WeatherWarningsProvider? _warningsProvider;

  /// The newest radar series, to use while the next one loads.
  ({double lat, double lon, MinutelyForecast series})? _lastRadar;

  Future<List<KnmiWarning>> _savedWarnings(double lat, double lon) async {
    final provider = _warningsProvider;
    if (provider == null) return const [];
    try {
      return await provider.lastWarnings(lat: lat, lon: lon);
    } catch (e) {
      debugPrint('PrecipitationNowcastService: no saved warnings: $e');
      return const [];
    }
  }

  /// The last radar series for ([lat], [lon]) if it is still good. Without it
  /// every reload would show Open-Meteo's answer first and then change it.
  MinutelyForecast? _recentRadarSeries(double lat, double lon) {
    final last = _lastRadar;
    return last == null || last.lat != lat || last.lon != lon
        ? null
        : _ifRecent(last.series);
  }

  /// The same after a new start of the app.
  Future<MinutelyForecast?> _savedRadarSeries(double lat, double lon) async {
    try {
      return _ifRecent(
        await _radarProvider.lastPrecipitationSeries(lat: lat, lon: lon),
      );
    } catch (e) {
      debugPrint('PrecipitationNowcastService: no saved radar series: $e');
      return null;
    }
  }

  static MinutelyForecast? _ifRecent(MinutelyForecast? series) {
    final issuedAt = series?.issuedAt;
    return issuedAt == null ||
            clock.now().difference(issuedAt) > RadarFreshness.maxAge
        ? null
        : series;
  }

  /// Fetch radar frames directly from the underlying provider.
  Future<List<RadarFrame>> getRadarFrames({
    double? lat,
    double? lon,
    bool forceRefresh = false,
  }) async {
    final result = await _radarProvider.fetchRadarFrames(
      lat: lat,
      lon: lon,
      forceRefresh: forceRefresh,
    );
    return switch (result) {
      Ok(:final value) => value,
      Err(:final error) => () {
        debugPrint(
          'PrecipitationNowcastService: Failed to get radar frames: $error',
        );
        return const <RadarFrame>[];
      }(),
    };
  }

  /// Invalidates provider-specific tile and image caches.
  void invalidateCaches() => _radarProvider.invalidateCaches();

  /// Produces a stream of [PrecipitationNowcast] emissions for ([lat], [lon]).
  ///
  /// Open-Meteo and KNMI are queried at the same time, and nothing waits for
  /// KNMI before the first emission:
  ///
  /// 1. As soon as Open-Meteo answers (from its cache, that is at once), the
  ///    weather is emitted with Open-Meteo's own precipitation series and no
  ///    radar frames, so the dashboard can show.
  ///    A recent radar series for the same place stays in use meanwhile.
  /// 2. When KNMI has answered, the series at the pin is replaced by KNMI's
  ///    radar nowcast and the radar frames are added.
  ///
  /// Canceling the returned stream subscription stops further requests.
  Stream<PrecipitationNowcast> getNowcast({
    required double lat,
    required double lon,
    bool forceRefresh = false,
    List<RadarFrame>? preloadedFrames,
    MinutelyForecast? fallback,
  }) {
    late final StreamController<PrecipitationNowcast> controller;
    var isCanceled = false;
    controller = StreamController<PrecipitationNowcast>(
      onCancel: () {
        isCanceled = true;
      },
    );
    bool done() => isCanceled || controller.isClosed;

    WeatherData? weather;
    var frames = const <RadarFrame>[];
    var radarSeries = _recentRadarSeries(lat, lon);
    var warnings = const <KnmiWarning>[];
    var radarLoading = true;

    MinutelyForecast series() {
      final other = fallback ?? weather!.minutely;
      final radar = radarSeries;
      if (radar == null) return other;
      // A cached radar series can be over while Open-Meteo still looks ahead.
      final now = clock.now().toUtc();
      bool isOver(MinutelyForecast f) =>
          f.times.isEmpty || f.times.last.add(f.step).isBefore(now);
      return isOver(radar) && !isOver(other) ? other : radar;
    }

    void emit() {
      if (weather == null || done()) return;
      final minutely = series();
      controller.add(
        PrecipitationNowcast(
          weather: weather!.copyWith(
            minutely: minutely,
            // From the series on screen, or a downpour only the radar sees
            // would give no warning.
            alert: () => WeatherAlertAnalyzer.analyze(
              current: weather!.current,
              minutely: minutely,
              hourly: weather!.hourly,
              currentAt: weather!.updatedAt,
              nowUtc: clock.now().toUtc(),
            ),
            warnings: warnings,
          ),
          frames: _mapFrames(frames, minutely),
          isRadarLoading: radarLoading,
        ),
      );
    }

    // Throws if the first result is an error.
    Future<void> loadWeather() async {
      radarSeries ??= await _savedRadarSeries(lat, lon);
      if (warnings.isEmpty) warnings = await _savedWarnings(lat, lon);
      await for (final result in _weatherProvider.fetchWeather(
        lat: lat,
        lon: lon,
        forceRefresh: forceRefresh,
      )) {
        if (done()) return;
        switch (result) {
          case Ok(:final value):
            weather = value;
            emit();
          case Err(:final error):
            if (weather == null) throw error;
        }
      }
    }

    Future<void> loadRadar() async {
      try {
        final allFrames =
            preloadedFrames ??
            await getRadarFrames(
              lat: lat,
              lon: lon,
              forceRefresh: forceRefresh,
            );
        if (done() || allFrames.isEmpty) return;
        final center = await _fetchCenterSeries(
          lat: lat,
          lon: lon,
          frames: allFrames,
          forceRefresh: forceRefresh,
        );
        if (done()) return;
        frames = allFrames;
        if (_ifRecent(center) != null) {
          radarSeries = center;
          _lastRadar = (lat: lat, lon: lon, series: center!);
        }
      } finally {
        radarLoading = false;
        emit();
      }
    }

    Future<void> loadWarnings() async {
      final provider = _warningsProvider;
      if (provider == null) return;
      final fetched = await provider.fetchWarnings(
        lat: lat,
        lon: lon,
        forceRefresh: forceRefresh,
      );
      if (done()) return;
      if (!listEquals(fetched, warnings)) {
        warnings = fetched;
        emit();
      }
    }

    void run() async {
      try {
        // All start now: neither radar nor warnings blocks the weather.
        final radar = loadRadar().catchError((Object e, StackTrace st) {
          debugPrint('PrecipitationNowcastService: radar failed: $e\n$st');
        });
        final warningsTask = loadWarnings().catchError((
          Object e,
          StackTrace st,
        ) {
          debugPrint('PrecipitationNowcastService: warnings failed: $e\n$st');
        });
        await loadWeather();
        await Future.wait([radar, warningsTask]);
      } catch (e, st) {
        debugPrint(
          'PrecipitationNowcastService: Error running nowcast pipeline: $e\n$st',
        );
        if (!done()) controller.addError(e, st);
      } finally {
        if (!controller.isClosed) await controller.close();
      }
    }

    run();
    return controller.stream;
  }

  /// KNMI's radar series at the pin, or null when KNMI has none usable.
  Future<MinutelyForecast?> _fetchCenterSeries({
    required double lat,
    required double lon,
    required List<RadarFrame> frames,
    required bool forceRefresh,
  }) async {
    final result = await _radarProvider.fetchPrecipitationSeries(
      lat: lat,
      lon: lon,
      frames: frames,
      forceRefresh: forceRefresh,
    );
    return switch (result) {
      Ok(:final value) when _isUsableForecast(value) => MinutelyForecast(
          times: value!.times,
          precipitation: value.precipitation,
          isRadar: true,
          issuedAt: value.issuedAt ?? clock.now().toUtc(),
        ),
      Ok() => null,
      Err(:final error) => () {
        debugPrint(
          'PrecipitationNowcastService: Failed to get center KNMI precipitation: $error',
        );
        return null;
      }(),
    };
  }

  static bool _isUsableForecast(MinutelyForecast? forecast) => switch (forecast) {
        MinutelyForecast(:final times, :final precipitation)
            when times.isNotEmpty && times.length == precipitation.length =>
          true,
        _ => false,
      };

  static List<RadarFrame> _mapFrames(
    List<RadarFrame> frames,
    MinutelyForecast minutely,
  ) {
    // KNMI's frames are closer together than the map needs.
    const interval = KnmiRadarConstants.mapFrameIntervalMinutes;
    if (frames.length > 1 &&
        frames[1].time.difference(frames[0].time).inMinutes < interval) {
      frames = [
        for (final f in frames)
          if (f.time.minute % interval == 0) f,
      ];
    }
    if (frames.isEmpty || minutely.times.isEmpty) return frames;
    // Observed-only radar (e.g. RainViewer) has only past frames: keep its
    // full loop instead of trimming to the short KNMI pre-nowcast history.
    if (frames.every((f) => f.isMeasured)) return frames;
    // Also what was measured just before the series starts: it shows where the
    // rain comes from.
    final start = minutely.times.first.subtract(
      KnmiRadarConstants.shownHistory,
    );
    final end = minutely.times.last;
    return [
      for (final f in frames)
        if (!f.time.isBefore(start) && !f.time.isAfter(end)) f,
    ];
  }
}
