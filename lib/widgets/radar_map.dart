import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/radar_controller.dart';
import '../controllers/radar_image_status.dart';
import '../domain/models/radar_frame.dart';
import '../domain/models/radar_layer_config.dart';
import '../l10n/l10n.dart';
import '../providers/radar_provider.dart';
import '../theme.dart';
import '../utils/clock_format.dart';
import '../utils/radar_image.dart';
import '../utils/radar_palette.dart';
import '../utils/weather_units.dart';
import 'basemap_layer.dart';

/// The map with the rain radar.
///
/// Every frame that was shown stays in the map's child list, and playback only
/// changes the opacity. A frame that is mounted again would flash, because its
/// image has to be decoded first.
///
/// At first only the image of now loads. The others follow when the user plays
/// or moves the radar: KNMI's free limit is small.
class RadarMap extends StatefulWidget {
  final double lat;
  final double lon;
  final RadarController controller;
  final RadarProvider provider;
  final bool isLoading;
  final Duration utcOffset;

  /// A higher map, for wide screens.
  final bool isTall;
  final WeatherUnits units;

  /// Opens the setting for the user's own KNMI key.
  final VoidCallback? onUseOwnKey;

  const RadarMap({
    super.key,
    required this.lat,
    required this.lon,
    required this.controller,
    required this.provider,
    this.isLoading = false,
    this.utcOffset = Duration.zero,
    this.onUseOwnKey,
    this.isTall = false,
    this.units = WeatherUnits.metric,
  });

  @override
  State<RadarMap> createState() => _RadarMapState();
}

class _RadarMapState extends State<RadarMap> {
  final MapController _mapController = MapController();
  final Set<String> _mountedFrameIds = <String>{};
  final RadarImageStatus _images = RadarImageStatus();
  final Set<String> _failedTileAttempts = <String>{};
  final Map<String, Set<TileImage>> _activeTiles = <String, Set<TileImage>>{};
  int _refreshes = RadarImageCache.instance.refreshes;
  NetworkTileProvider? _tileProvider;
  _TileHttpClient? _wrappedTileClient;
  http.Client? _tileHttpClient;

  /// Longer than the pause of [KnmiApiClient] after its quota error.
  static const Duration _firstRetryDelay = Duration(seconds: 25);
  static const Duration _maxRetryDelay = Duration(minutes: 5);
  Duration _retryDelay = _firstRetryDelay;
  Timer? _retryTimer;

  int _pointers = 0;
  bool _showsGestureHint = false;
  Timer? _gestureHintTimer;

  static const double _initialZoom = 8.0;

  /// The whole radar area, and about one town.
  static const double _minZoom = 5;
  static const double _maxZoom = 12;

  /// How long one radar image takes to fade into the next.
  static const Duration _fade = Duration(milliseconds: 300);

  bool _isEnlarged = false;

  static const double _height = 260;
  static const double _tallHeight = 400;

  /// How many images load ahead while the radar plays.
  static const int _lookahead = 3;

  /// True after the user moved the map, which brings a button to go back.
  bool _isMoved = false;

  /// One finger scrolls the page on a touch screen; two fingers move the map.
  static final bool _isTouch =
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
  static final int _interactions =
      InteractiveFlag.all &
      ~InteractiveFlag.rotate &
      (_isTouch
          ? ~(InteractiveFlag.drag | InteractiveFlag.flingAnimation)
          // The scroll wheel scrolls the page.
          : ~InteractiveFlag.scrollWheelZoom);

  bool get _isOverQuota {
    final frame = widget.controller.currentFrame;
    if (frame == null) return false;
    return widget.provider.getLayerConfig(frame).apiClient?.isOverQuota ??
        false;
  }

  void _zoom(double levels) {
    final camera = _mapController.camera;
    _mapController.move(
      camera.center,
      (camera.zoom + levels).clamp(_minZoom, _maxZoom),
    );
    setState(() => _isMoved = true);
  }

  /// Most of the screen, but with some page around it to scroll.
  double _mapHeight(BuildContext context) {
    final height = widget.isTall ? _tallHeight : _height;
    return _isEnlarged
        ? math.max(height, MediaQuery.sizeOf(context).height * 0.65)
        : height;
  }

  void _recenter() {
    _mapController.move(LatLng(widget.lat, widget.lon), _initialZoom);
    setState(() => _isMoved = false);
  }

  RadarImageState get _shownState {
    if (!widget.provider.covers(widget.lat, widget.lon)) {
      return RadarImageState.missing;
    }
    final frame = widget.controller.currentFrame;
    if (frame == null) {
      return widget.isLoading
          ? RadarImageState.loading
          : RadarImageState.missing;
    }
    return _stateOf(frame);
  }

  RadarImageState _stateOf(RadarFrame frame) => _images.stateOf(frame.frameId);

  /// Why the map shows no rain although it may rain, or what else to know
  /// about the image. `null` when all is well.
  String? _radarNote(BuildContext context) {
    final l10n = context.l10n;
    if (!widget.provider.covers(widget.lat, widget.lon)) {
      return l10n.radarNoCoverage;
    }
    final frame = widget.controller.currentFrame;
    return switch (_shownState) {
      RadarImageState.loading => l10n.loadingRadar,
      RadarImageState.current => null,
      RadarImageState.old => l10n.radarFrom(
        ClockFormat.of(
          context,
        ).time(_images.issuedAt(frame!.frameId)!.add(widget.utcOffset)),
      ),
      RadarImageState.missing when frame != null && _images.hasImages =>
        l10n.radarImageMissing,
      RadarImageState.missing =>
        _isOverQuota ? l10n.radarOverQuota : l10n.radarUnavailable,
    };
  }

  @override
  void initState() {
    super.initState();
    widget.controller.stateOf = _stateOf;
  }

  @override
  void didUpdateWidget(RadarMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lat != oldWidget.lat || widget.lon != oldWidget.lon) {
      _isMoved = false;
      // Reading [MapController.camera] before [FlutterMap] has rendered once
      // throws (see flutter_map MapControllerImpl). Location can update on the
      // first dashboard frame while the map is still attaching — defer the move.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final zoom = _mapController.camera.zoom;
        _mapController.move(LatLng(widget.lat, widget.lon), zoom);
      });
    }
  }

  void _onImageResult(String frameId, RadarImageResult result) {
    if (!mounted) return;
    setState(() => _images.add(frameId, result));
    if (_images.needsRetry) {
      _retryTimer ??= Timer(_retryDelay, _retry);
    } else {
      _retryDelay = _firstRetryDelay;
    }
  }

  void _retry() {
    _retryTimer = null;
    if (!mounted) return;
    _retryDelay = _retryDelay * 2 > _maxRetryDelay
        ? _maxRetryDelay
        : _retryDelay * 2;
    setState(() {
      _images.retry();
      _failedTileAttempts.clear();
      _activeTiles.clear();
    });
  }

  void _onPointerMove(PointerMoveEvent event) {
    // Up and down scrolls the page, which is probably what the user wants.
    if (!_isTouch || _pointers != 1 || event.delta.dx.abs() < 4) return;
    if (event.delta.dx.abs() < event.delta.dy.abs() * 2) return;
    if (!_showsGestureHint) setState(() => _showsGestureHint = true);
    _gestureHintTimer?.cancel();
    _gestureHintTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _showsGestureHint = false);
    });
  }

  @override
  void dispose() {
    // A new map may already have taken over.
    if (widget.controller.stateOf == _stateOf) widget.controller.stateOf = null;
    _tileProvider?.dispose();
    _wrappedTileClient?.close();
    _mapController.dispose();
    _retryTimer?.cancel();
    _gestureHintTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final center = LatLng(widget.lat, widget.lon);

    final map = Listener(
      onPointerDown: (_) => _pointers++,
      onPointerUp: (_) => _pointers--,
      onPointerCancel: (_) => _pointers--,
      onPointerMove: _onPointerMove,
      child: Container(
        height: _mapHeight(context),
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(AppTheme.borderRadius),
            topRight: Radius.circular(AppTheme.borderRadius),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Semantics(
              label: context.l10n.radarMapLabel,
              image: true,
              excludeSemantics: true,
              child: ListenableBuilder(
                listenable: widget.controller,
                builder: (context, _) => FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: center,
                    initialZoom: _initialZoom,
                    backgroundColor: BasemapLayer.background(
                      Theme.of(context).brightness,
                    ),
                    minZoom: _minZoom,
                    maxZoom: _maxZoom,
                    backgroundGridOptions: null,
                    interactionOptions: InteractionOptions(
                      flags: _interactions,
                    ),
                    onPositionChanged: (_, hasGesture) {
                      if (hasGesture && !_isMoved) {
                        setState(() => _isMoved = true);
                      }
                    },
                  ),
                  children: [
                    if (!BasemapLayer.isTransparent) const BasemapLayer(),
                    ..._buildRadarLayers(context),
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: center,
                          width: 18,
                          height: 18,
                          // A ring, not a pin: the name of the city stays
                          // readable, and so does the rain right here.
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.fromBorderSide(
                                BorderSide(color: Colors.white, width: 5),
                              ),
                            ),
                            child: Padding(
                              padding: EdgeInsets.all(1),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.fromBorderSide(
                                    BorderSide(
                                      color: Color(0xFFD32F2F),
                                      width: 3,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    // Over the rain and the ring, so that place names stay readable.
                    if (BasemapLayer.isTransparent) const BasemapLayer(),
                  ],
                ),
              ),
            ),
            ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) => _buildCorner(context),
            ),
            if (_showsGestureHint)
              IgnorePointer(
                child: Container(
                  color: Colors.black54,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    context.l10n.mapTwoFingers,
                    textAlign: TextAlign.center,
                    style: Theme.of(
                      context,
                    ).textTheme.titleMedium?.copyWith(color: Colors.white),
                  ),
                ),
              ),
            Positioned(
              top: 4,
              right: 4,
              child: Column(
                children: [
                  MapButton(
                    tooltip: _isEnlarged
                        ? context.l10n.shrinkMap
                        : context.l10n.enlargeMap,
                    icon: Icon(
                      _isEnlarged ? Icons.close_fullscreen : Icons.open_in_full,
                      size: 20,
                    ),
                    onPressed: () => setState(() => _isEnlarged = !_isEnlarged),
                  ),
                  // Two fingers do this on a touch screen, where the small map
                  // has little room.
                  if (_isEnlarged || !_isTouch) ...[
                    MapButton(
                      tooltip: context.l10n.zoomIn,
                      icon: const Icon(Icons.add, size: 20),
                      onPressed: () => _zoom(1),
                    ),
                    MapButton(
                      tooltip: context.l10n.zoomOut,
                      icon: const Icon(Icons.remove, size: 20),
                      onPressed: () => _zoom(-1),
                    ),
                  ],
                ],
              ),
            ),
            if (_isMoved)
              Positioned(
                top: 4,
                left: 4,
                child: MapButton(
                  tooltip: context.l10n.recenterMap,
                  icon: const Icon(Icons.my_location, size: 20),
                  onPressed: _recenter,
                ),
              ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [map, _buildLegend()],
    );
  }

  /// Under the map, where it hides nothing. Also while loading: no jump.
  Widget _buildLegend() => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      if (_shownState == RadarImageState.missing) {
        return const SizedBox.shrink();
      }
      final frame = widget.controller.currentFrame;
      final palette = frame == null
          ? null
          : widget.provider.getLayerConfig(frame).legendPalette;
      return _RadarLegend(units: widget.units, palette: palette);
    },
  );

  /// The bottom of the map: a message when there is something to know.
  Widget _buildCorner(BuildContext context) {
    final note = _radarNote(context);
    final state = _shownState;
    final isLoading = state == RadarImageState.loading;
    final showsQuota = state == RadarImageState.missing && _isOverQuota;
    final colors = Theme.of(context).colorScheme;
    return Positioned(
      left: 12,
      right: 12,
      bottom: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (note != null)
            _MapStatus(
              text: note,
              leading: isLoading
                  ? SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.primary,
                      ),
                    )
                  : Icon(
                      state == RadarImageState.old
                          ? Icons.history
                          : Icons.cloud_off,
                      size: 16,
                    ),
              actionLabel: showsQuota ? context.l10n.radarUseOwnKey : null,
              onTap: showsQuota ? widget.onUseOwnKey : null,
            ),
        ],
      ),
    );
  }

  /// The frames to load: the one on the map and, while the radar plays, the
  /// next ones. They stay mounted afterwards.
  void _mountFrames(List<RadarFrame> frames) {
    final current = widget.controller.currentIndex;
    _mountedFrameIds
      ..retainAll({for (final frame in frames) frame.frameId})
      ..add(frames[current].frameId);
    if (!widget.controller.isPlaying) return;
    var ahead = 0;
    for (var i = 1; i < frames.length && ahead < _lookahead; i++) {
      final frame = frames[(current + i) % frames.length];
      _mountedFrameIds.add(frame.frameId);
      // Playback skips missing images, so they do not count.
      if (_stateOf(frame) != RadarImageState.missing) ahead++;
    }
  }

  List<Widget> _buildRadarLayers(BuildContext context) {
    final frames = widget.controller.frames;
    if (frames.isEmpty || !widget.provider.covers(widget.lat, widget.lon)) {
      _reportAvailability(false);
      return const [];
    }
    if (_refreshes != RadarImageCache.instance.refreshes) {
      _refreshes = RadarImageCache.instance.refreshes;
      _images.retry();
      _failedTileAttempts.clear();
      _activeTiles.clear();
      _retryDelay = _firstRetryDelay;
    }
    _mountFrames(frames);
    _images.keepOnly(_mountedFrameIds);
    bool isUnmounted(String key) =>
        !_mountedFrameIds.contains(key.substring(0, key.lastIndexOf(':')));
    _failedTileAttempts.removeWhere(isUnmounted);
    _activeTiles.removeWhere((key, _) => isUnmounted(key));
    _reportAvailability(_images.hasImages);

    final shown = widget.controller.currentFrame;
    final palette = RadarPalette.of(Theme.of(context).brightness);
    return [
      for (final frame in frames)
        if (_mountedFrameIds.contains(frame.frameId))
          AnimatedOpacity(
            key: ValueKey(frame.frameId),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : _fade,
            opacity:
                frame == shown && _stateOf(frame) != RadarImageState.missing
                ? (BasemapLayer.isTransparent ? 0.9 : 0.7)
                : 0,
            child: _buildRadarLayer(frame, palette),
          ),
    ];
  }

  /// Tells the chart whether there is a radar to move. After the frame, as this
  /// runs while the controller's listeners build.
  void _reportAvailability(bool hasImages) {
    if (hasImages == widget.controller.hasImages) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller.hasImages = hasImages;
    });
  }

  Widget _buildRadarLayer(RadarFrame frame, RadarPalette palette) {
    final config = widget.provider.getLayerConfig(frame);
    return switch (config) {
      RadarLayerConfig(
        :final imageUri?,
        :final imageBounds?,
        :final apiClient?,
      ) =>
        OverlayImageLayer(
          overlayImages: [
            OverlayImage(
              bounds: imageBounds,
              // The last image stays until the next nowcast is in.
              gaplessPlayback: true,
              imageProvider: RadarImage(
                uri: imageUri,
                issuedAt: frame.issuedAt,
                apiClient: apiClient,
                headers: config.headers,
                palette: palette,
                attempt: _images.attempt(frame.frameId),
                onResult: (result) => _onImageResult(frame.frameId, result),
              ),
            ),
          ],
        ),
      _ => _buildTileLayer(frame, config),
    };
  }

  Widget _buildTileLayer(RadarFrame frame, RadarLayerConfig config) {
    final attempt = _images.attempt(frame.frameId);
    final attemptKey = '${frame.frameId}:$attempt';
    return TileLayer(
      key: ValueKey(attemptKey),
      urlTemplate: config.urlTemplate,
      maxNativeZoom: config.maxNativeZoom ?? 19,
      panBuffer: 0,
      tileProvider: _tileProviderFor(config.httpClient),
      evictErrorTileStrategy: EvictErrorTileStrategy.dispose,
      tileDisplay: const TileDisplay.instantaneous(),
      userAgentPackageName: 'com.casteleijn.openrain',
      errorTileCallback: (_, _, _) {
        if (_failedTileAttempts.add(attemptKey)) {
          _onImageResult(
            frame.frameId,
            (state: RadarImageState.missing, issuedAt: null),
          );
        }
      },
      tileBuilder: (context, tileWidget, tile) {
        _activeTiles.putIfAbsent(attemptKey, () => <TileImage>{}).add(tile);
        _scheduleTileReadyCheck(frame, attemptKey, attempt);
        return _TilePresence(
          onDispose: () {
            _activeTiles[attemptKey]?.remove(tile);
            _scheduleTileReadyCheck(frame, attemptKey, attempt);
          },
          child: tileWidget,
        );
      },
    );
  }

  /// Marks [frame] current only once every mounted tile for [attemptKey] has
  /// finished loading without error, so a cached sibling tile never flips the
  /// status or resets retry backoff while another tile is still failing.
  void _scheduleTileReadyCheck(
    RadarFrame frame,
    String attemptKey,
    int attempt,
  ) {
    if (_failedTileAttempts.contains(attemptKey)) return;
    if (_images.stateOf(frame.frameId) == RadarImageState.current) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_images.attempt(frame.frameId) != attempt) return;
      if (_failedTileAttempts.contains(attemptKey)) return;
      if (_images.stateOf(frame.frameId) == RadarImageState.current) return;
      final tiles = _activeTiles[attemptKey];
      if (tiles == null || tiles.isEmpty) return;
      if (tiles.any((t) => t.loadFinishedAt == null || t.loadError)) return;
      _onImageResult(
        frame.frameId,
        (state: RadarImageState.current, issuedAt: frame.issuedAt),
      );
    });
  }

  NetworkTileProvider _tileProviderFor(http.Client? client) {
    if (_tileProvider == null || _tileHttpClient != client) {
      _tileProvider?.dispose();
      _wrappedTileClient?.close();
      _tileHttpClient = client;
      final wrapped = _TileHttpClient(
        client ?? http.Client(),
        ownsInner: client == null,
      );
      _wrappedTileClient = wrapped;
      _tileProvider = NetworkTileProvider(
        httpClient: wrapped,
        // Keep exceptions unsilenced so errorTileCallback marks failed frames.
        attemptDecodeOfHttpErrorResponses: false,
        cachingProvider: RadarTileCache.instance,
      );
    }
    return _tileProvider!;
  }
}

/// A small message in the bottom corner of the map.
class _MapStatus extends StatelessWidget {
  const _MapStatus({
    required this.text,
    required this.leading,
    this.actionLabel,
    this.onTap,
  });

  final String text;
  final Widget leading;

  /// What a tap on the message does.
  final String? actionLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      button: onTap != null,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        excludeFromSemantics: true,
        child: Container(
          // High enough to tap when it is a button.
          constraints: BoxConstraints(minHeight: onTap == null ? 0 : 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(16),
            // Shadows do not show on the dark map.
            border: Border.all(color: theme.colorScheme.outlineVariant),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              leading,
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    if (actionLabel case final label?)
                      Text(
                        label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the radar's colours mean, in mm/h.
class _RadarLegend extends StatelessWidget {
  const _RadarLegend({required this.units, this.palette});

  final WeatherUnits units;
  final RadarPalette? palette;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    // Any bigger and it would cover the map.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5);
    final style = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurface,
    );
    return Container(
      color: theme.colorScheme.surfaceContainerLowest,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      // Colours: the chart below says the same in words and numbers.
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (from, color) in (palette ??
                    RadarPalette.of(theme.brightness))
                .legend)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(height: scaler.scale(6), color: color),
                    const SizedBox(height: 2),
                    Text(
                      units.rainStep(l10n, from),
                      style: style,
                      textScaler: scaler,
                    ),
                  ],
                ),
              ),
            const SizedBox(width: 4),
            Padding(
              padding: EdgeInsets.only(top: scaler.scale(6) + 2),
              child: Text(units.rainRateUnit, style: style, textScaler: scaler),
            ),
          ],
        ),
      ),
    );
  }
}

/// A round button on the map.
class MapButton extends StatelessWidget {
  const MapButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final Widget icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: colors.surfaceContainerLowest,
        disabledBackgroundColor: colors.surfaceContainerLowest,
        foregroundColor: colors.onSurface,
        side: BorderSide(color: colors.outlineVariant),
      ),
      icon: icon,
    );
  }
}

/// Bounded in-memory LRU cache for immutable radar tiles (such as RainViewer's
/// hash-addressed PNGs) so switching cities, toggling themes or replaying
/// loops does not re-fetch tiles already downloaded.
final class RadarTileCache implements MapCachingProvider {
  RadarTileCache._();

  static final RadarTileCache instance = RadarTileCache._();

  static const int _maxEntries = 128;

  final LinkedHashMap<String, CachedMapTile> _entries = LinkedHashMap();

  @override
  bool get isSupported => true;

  @override
  Future<CachedMapTile?> getTile(String url) async {
    final entry = _entries.remove(url);
    if (entry == null) return null;
    _entries[url] = entry;
    return entry;
  }

  @override
  Future<void> putTile({
    required String url,
    required CachedMapTileMetadata metadata,
    Uint8List? bytes,
  }) async {
    final existing = _entries.remove(url);
    final tileBytes = bytes ?? existing?.bytes;
    if (tileBytes == null) return;
    _entries[url] = (bytes: tileBytes, metadata: metadata);
    while (_entries.length > _maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  void clear() => _entries.clear();
}

/// Wraps a tile [http.Client] so transient connection drops whose
/// [http.ClientException] message contains "closed" or "cancel" (such as
/// "Connection closed before full header was received") are not mistaken by
/// `flutter_map` for planned cancellations and silently turned into transparent
/// "dry" tiles. Planned [http.RequestAbortedException]s pass through unchanged.
class _TileHttpClient extends http.BaseClient {
  _TileHttpClient(this._inner, {required bool ownsInner})
    : _ownsInner = ownsInner;

  final http.Client _inner;
  final bool _ownsInner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final http.StreamedResponse response;
    try {
      response = await _inner.send(request);
    } on http.RequestAbortedException {
      rethrow;
    } on http.ClientException catch (e, st) {
      Error.throwWithStackTrace(_TileFetchException(e.message), st);
    }
    final stream = response.stream.transform(
      StreamTransformer<List<int>, List<int>>.fromHandlers(
        handleError: (error, st, sink) {
          if (error is http.ClientException &&
              error is! http.RequestAbortedException) {
            sink.addError(_TileFetchException(error.message), st);
          } else {
            sink.addError(error, st);
          }
        },
      ),
    );
    return http.StreamedResponse(
      stream,
      response.statusCode,
      contentLength: response.contentLength,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() {
    if (_ownsInner) _inner.close();
  }
}

class _TileFetchException implements Exception {
  const _TileFetchException(this.message);
  final String message;

  @override
  String toString() => 'TileFetchException: $message';
}

/// Calls [onDispose] when a tile leaves the viewport so panned-away tiles
/// never block a frame's loaded check.
class _TilePresence extends StatefulWidget {
  const _TilePresence({required this.onDispose, required this.child});

  final VoidCallback onDispose;
  final Widget child;

  @override
  State<_TilePresence> createState() => _TilePresenceState();
}

class _TilePresenceState extends State<_TilePresence> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
