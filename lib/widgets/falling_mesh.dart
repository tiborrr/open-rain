import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Where drop [i] lands the [turn]th time, from 0 to 1: somewhere else each time,
/// and spread. Few drops that are only random often land in one place.
double landingPlace(int i, int turn, math.Random random) =>
    (i * 0.4142 + turn * 0.618 + 0.25 * random.nextDouble()) % 1;

/// Many drops and flakes that are drawn at once. Each has soft edges, which a
/// line or a dot does not: that is what makes them look like water and snow.
class FallingMesh {
  final List<double> _positions = [];
  final List<int> _colors = [];
  final List<int> _indices = [];

  static const _sides = 8;
  static final List<Offset> _circle = [
    for (var i = 0; i < _sides; i++)
      Offset.fromDirection(2 * math.pi * i / _sides),
  ];

  int _add(Offset at, Color color, double opacity) {
    _positions
      ..add(at.dx)
      ..add(at.dy);
    _colors.add(color.withValues(alpha: color.a * opacity).toARGB32());
    return _colors.length - 1;
  }

  /// A falling drop as an eye sees it: a streak that is brightest at its [head]
  /// and fades to its [tail].
  void drop(Offset head, Offset tail, double width, Color color) {
    final way = head - tail;
    final length = way.distance;
    if (length == 0 || color.a == 0) return;
    final along = way / length;
    final aside = Offset(-along.dy, along.dx) * width;
    final end = _add(tail, color, 0);
    final center = _add(head, color, 1);
    final left = _add(head - aside, color, 0);
    final right = _add(head + aside, color, 0);
    final tip = _add(head + along * width * 1.2, color, 0);
    _indices.addAll([
      end, center, left, //
      end, center, right,
      left, center, tip,
      right, center, tip,
    ]);
  }

  /// A drop as a small icon shows it: as [drop], but with a round head that has
  /// its full colour.
  void bead(Offset head, Offset tail, double radius, Color color) {
    final way = head - tail;
    if (way == Offset.zero || color.a == 0) return;
    const steps = 6;
    final end = _add(tail, color, 0);
    final first = end + 1;
    for (var i = 0; i <= steps; i++) {
      // Around the front, from one side to the other.
      final side = Offset.fromDirection(
        way.direction + math.pi * (i / steps - 0.5),
        radius,
      );
      _add(head + side * 0.6, color, 1);
      _add(head + side, color, 0);
    }
    for (var i = 0; i < steps; i++) {
      final a = first + 2 * i;
      _indices.addAll([end, a, a + 2, a, a + 1, a + 2, a + 2, a + 1, a + 3]);
    }
    const last = 2 * steps;
    _indices.addAll([
      end, first, first + 1, //
      end, first + last, first + last + 1,
    ]);
  }

  /// [sharpness] is the part of it that has its full colour. A flake close by is
  /// out of focus.
  void flake(Offset at, double radius, Color color, {double sharpness = 0.4}) {
    if (color.a == 0) return;
    final center = _add(at, color, 1);
    final first = center + 1;
    for (final side in _circle) {
      _add(at + side * radius * sharpness, color, 0.92);
      _add(at + side * radius, color, 0);
    }
    for (var i = 0; i < _sides; i++) {
      final a = first + 2 * i;
      final b = first + 2 * ((i + 1) % _sides);
      _indices.addAll([center, a, b, a, a + 1, b, b, a + 1, b + 1]);
    }
  }

  void draw(Canvas canvas) {
    if (_indices.isEmpty) return;
    final vertices = ui.Vertices.raw(
      VertexMode.triangles,
      Float32List.fromList(_positions),
      colors: Int32List.fromList(_colors),
      indices: Uint16List.fromList(_indices),
    );
    canvas.drawVertices(
      vertices,
      BlendMode.modulate,
      Paint()..color = Colors.white,
    );
    vertices.dispose();
  }
}
