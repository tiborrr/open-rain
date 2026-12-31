import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Fills the space behind [child] with a picture that moves. [painter] draws it
/// at any moment, from only the seconds it has been moving.
///
/// It only moves while it is on the screen, and not at all when the user asks
/// the device for less motion: then it is the picture at [still].
class LivingBackground extends StatefulWidget {
  const LivingBackground({
    super.key,
    required this.painter,
    required this.child,
    this.moves = true,
    this.framesPerSecond = 30,
  });

  final CustomPainter Function(ValueNotifier<double> seconds) painter;
  final Widget child;
  final bool moves;

  /// No more than it needs: every frame costs battery, and a phone shows up to
  /// 120 of them.
  final int framesPerSecond;

  /// Late enough for everything that only happens at the start to be over.
  static const still = 60.0;

  @override
  State<LivingBackground> createState() => LivingBackgroundState();
}

class LivingBackgroundState extends State<LivingBackground> {
  final ValueNotifier<double> _seconds = ValueNotifier(0);
  ScrollPosition? _scroll;
  Timer? _wait;
  int? _frame;
  Duration? _lastFrame;
  bool _isMoving = false;
  bool _isSeen = false;

  bool get isMoving => _isMoving;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scroll?.removeListener(_startOrStop);
    _scroll = Scrollable.maybeOf(context)?.position?..addListener(_startOrStop);
    if (MediaQuery.disableAnimationsOf(context)) {
      _seconds.value = LivingBackground.still;
    }
    _checkAfterLayout();
  }

  @override
  void didUpdateWidget(LivingBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    // What is above it may have become higher or lower.
    _checkAfterLayout();
  }

  @override
  void dispose() {
    _scroll?.removeListener(_startOrStop);
    _stop();
    _seconds.dispose();
    super.dispose();
  }

  void _checkAfterLayout() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _startOrStop());

  void _startOrStop() {
    if (!mounted) return;
    final moves =
        widget.moves &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled &&
        _isOnScreen();
    if (moves == _isMoving) return;
    if (moves) {
      _isMoving = true;
      _lastFrame = null;
      _askFrame();
    } else {
      _stop();
    }
  }

  void _askFrame() =>
      _frame = SchedulerBinding.instance.scheduleFrameCallback(_onFrame);

  void _stop() {
    _isMoving = false;
    _wait?.cancel();
    if (_frame case final frame?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(frame);
      _frame = null;
    }
  }

  bool _isOnScreen() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return false;
    final screen = MediaQuery.sizeOf(context).height;
    final top = box.localToGlobal(Offset.zero).dy;
    final visible =
        math.min(top + box.size.height, screen) - math.max(top, 0.0);
    // The first time it waits until there is something to see of its start.
    if (visible >= math.min(box.size.height, screen) / 2) _isSeen = true;
    return _isSeen && visible > 0;
  }

  void _onFrame(Duration time) {
    _frame = null;
    if (_lastFrame case final last?) {
      _seconds.value += (time - last).inMicroseconds / 1e6;
    }
    _lastFrame = time;
    // Not a ticker: that has the device draw every frame it can. A little early,
    // to be in time for the frame that it is for.
    _wait = Timer(
      Duration(milliseconds: 1000 ~/ widget.framesPerSecond - 4),
      _askFrame,
    );
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        // Its own layer, so only this moves and not the text on it.
        child: RepaintBoundary(
          child: CustomPaint(painter: widget.painter(_seconds)),
        ),
      ),
      widget.child,
    ],
  );
}
