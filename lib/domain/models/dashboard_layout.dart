import 'package:flutter/foundation.dart';

/// A part of the dashboard that the user can hide and move.
///
/// The names are saved on the device: do not rename them. The order here is the
/// one that everybody starts with: from what people open the app for to what is
/// nice to know.
enum DashboardSection {
  rainChart,
  radarMap,
  hourly,
  daily,
  conditions,
  airQuality,
  sun,
}

/// Which parts the dashboard shows, and in what order. The rain in words and
/// the warnings are not in it: they always come first.
@immutable
class DashboardLayout {
  const DashboardLayout({
    this.order = DashboardSection.values,
    this.hidden = const {},
  });

  /// Reads what [toJson] wrote, perhaps by another version of the app.
  factory DashboardLayout.fromJson(Object? json) {
    if (json is! Map) return const DashboardLayout();
    final order = _read(json['order']);
    // A part that is new in this version comes after the part that it follows
    // for everybody else.
    for (final (i, section) in DashboardSection.values.indexed) {
      if (order.contains(section)) continue;
      order.insert(
        i == 0 ? 0 : order.indexOf(DashboardSection.values[i - 1]) + 1,
        section,
      );
    }
    return DashboardLayout(order: order, hidden: _read(json['hidden']).toSet());
  }

  /// Without names that this version does not know, and without doubles.
  static List<DashboardSection> _read(Object? names) {
    final byName = DashboardSection.values.asNameMap();
    return {
      if (names is List)
        for (final name in names) ?byName[name],
    }.toList();
  }

  /// All parts, the hidden ones too: they come back where they were.
  final List<DashboardSection> order;
  final Set<DashboardSection> hidden;

  List<DashboardSection> get visible => [
    for (final section in order)
      if (shows(section)) section,
  ];

  bool shows(DashboardSection section) => !hidden.contains(section);

  bool get isDefault =>
      hidden.isEmpty && listEquals(order, DashboardSection.values);

  DashboardLayout withVisible(
    DashboardSection section, {
    required bool visible,
  }) => DashboardLayout(
    order: order,
    hidden: visible ? ({...hidden}..remove(section)) : {...hidden, section},
  );

  /// Moves the part at [from] in [order] to [to], counted without that part.
  DashboardLayout moved(int from, int to) {
    final order = [...this.order];
    order.insert(to, order.removeAt(from));
    return DashboardLayout(order: order, hidden: hidden);
  }

  Map<String, Object> toJson() => {
    'order': [for (final section in order) section.name],
    'hidden': [for (final section in hidden) section.name],
  };

  @override
  bool operator ==(Object other) =>
      other is DashboardLayout &&
      listEquals(other.order, order) &&
      setEquals(other.hidden, hidden);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(order), Object.hashAllUnordered(hidden));
}
