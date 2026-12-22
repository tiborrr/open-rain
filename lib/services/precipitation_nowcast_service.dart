import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../constants/neighbor_sampling_constants.dart';
import '../models/precipitation_nowcast.dart';
import '../models/radar_frame.dart';
import '../models/weather_models.dart';
import '../providers/radar_provider.dart';
import '../providers/weather_provider.dart';
import '../utils/result.dart';

/// Service coordinating short-term precipitation nowcasts.
///
/// Coordinates [RadarProvider] and [WeatherProvider] to fuse radar imagery
/// frames with high-resolution point precipitation series, weather conditions,
/// and progressive spatial neighbor samples.
class PrecipitationNowcastService {
  PrecipitationNowcastService({
    required RadarProvider radarProvider,
    required WeatherProvider weatherProvider,
  })  : _radarProvider = radarProvider,
        _weatherProvider = weatherProvider;

  final RadarProvider _radarProvider;
  final WeatherProvider _weatherProvider;

  /// Fetch radar frames directly from the underlying provider.
  Future<List<RadarFrame>> getRadarFrames({bool forceRefresh = false}) async {
    final result = await _radarProvider.fetchRadarFrames(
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
  /// 2. When KNMI has answered, the series at the pin is replaced by KNMI's
  ///    radar nowcast and the radar frames are added.
  /// 3. Then spatial neighbor samples follow one by one, nearest first.
  ///
  /// Canceling the returned stream subscription immediately stops pending
  /// neighbor queries to conserve rate limits.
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
    MinutelyForecast? radarSeries;
    var radarLoading = true;
    final neighbors = <LatLng, MinutelyForecast>{};

    MinutelyForecast series() => radarSeries ?? fallback ?? weather!.minutely;

    void emit() {
      if (weather == null || done()) return;
      final minutely = series();
      controller.add(
        PrecipitationNowcast(
          weather: weather!.copyWith(
            minutely: minutely,
            neighbors: Map.unmodifiable(neighbors),
          ),
          frames: _alignFramesToMinutely(frames, minutely),
          isRadarLoading: radarLoading,
        ),
      );
    }

    // Resolves to whether any weather arrived; throws if the first result is
    // an error.
    Future<bool> loadWeather() async {
      await for (final result in _weatherProvider.fetchWeather(
        lat: lat,
        lon: lon,
        forceRefresh: forceRefresh,
      )) {
        if (done()) return false;
        switch (result) {
          case Ok(:final value):
            weather = value;
            emit();
          case Err(:final error):
            if (weather == null) throw error;
        }
      }
      return weather != null;
    }

    Future<void> loadRadar() async {
      try {
        final allFrames =
            preloadedFrames ?? await getRadarFrames(forceRefresh: forceRefresh);
        if (done() || allFrames.isEmpty) return;
        final center = await _fetchCenterSeries(
          lat: lat,
          lon: lon,
          frames: allFrames,
        );
        if (done()) return;
        frames = allFrames;
        radarSeries = center;
      } finally {
        radarLoading = false;
        emit();
      }
    }

    void run() async {
      try {
        // Both start now: neither waits for the other.
        final radar = loadRadar().catchError((Object e, StackTrace st) {
          debugPrint('PrecipitationNowcastService: radar failed: $e\n$st');
        });
        final hasWeather = await loadWeather();
        await radar;
        if (done() || !hasWeather) return;

        final neighborFrames = _alignFramesToMinutely(frames, series());
        if (neighborFrames.isNotEmpty) {
          for (final point in computeNeighborPoints(lat, lon)) {
            if (done()) return;
            final result = await _radarProvider.fetchPrecipitationSeries(
              lat: point.latitude,
              lon: point.longitude,
              frames: neighborFrames,
            );
            if (done()) return;
            if (result case Ok(value: final MinutelyForecast forecast)) {
              neighbors[point] = forecast;
              emit();
            }
          }
        }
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

  /// Calculates the 8 spatial grid neighbor coordinates around ([lat], [lon])
  /// sorted in ascending order by distance from the center.
  @visibleForTesting
  static List<LatLng> computeNeighborPoints(double lat, double lon) {
    const step = NeighborSamplingConstants.gridStepDegrees;
    final offsets = [-step, 0.0, step];
    final points = <LatLng>[
      for (final dLat in offsets)
        for (final dLon in offsets)
          if (dLat != 0 || dLon != 0) LatLng(lat + dLat, lon + dLon),
    ];

    points.sort((a, b) {
      final distA = Geolocator.distanceBetween(
        lat,
        lon,
        a.latitude,
        a.longitude,
      );
      final distB = Geolocator.distanceBetween(
        lat,
        lon,
        b.latitude,
        b.longitude,
      );
      return distA.compareTo(distB);
    });

    return points;
  }

  /// KNMI's radar series at the pin, or null when KNMI has none usable.
  Future<MinutelyForecast?> _fetchCenterSeries({
    required double lat,
    required double lon,
    required List<RadarFrame> frames,
  }) async {
    final result = await _radarProvider.fetchPrecipitationSeries(
      lat: lat,
      lon: lon,
      frames: frames,
    );
    return switch (result) {
      Ok(:final value) when _isUsableForecast(value) => value!,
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

  static List<RadarFrame> _alignFramesToMinutely(
    List<RadarFrame> frames,
    MinutelyForecast minutely,
  ) {
    if (frames.isEmpty || minutely.times.isEmpty) return frames;
    final start = minutely.times.first;
    final end = minutely.times.last;
    return [
      for (final f in frames)
        if (!f.time.isBefore(start) && !f.time.isAfter(end)) f,
    ];
  }
}
