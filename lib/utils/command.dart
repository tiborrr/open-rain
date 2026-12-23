import 'dart:async';

import 'package:flutter/foundation.dart';

import 'result.dart';

/// Action signature for [Command0] (no arguments).
typedef CommandAction0<T> = Future<Result<T>> Function();

/// Action signature for [Command1] (single argument).
typedef CommandAction1<T, A> = Future<Result<T>> Function(A);

/// Encapsulates an async view-model action plus its running and result state.
///
/// Mirrors the Flutter architecture command pattern:
/// https://docs.flutter.dev/app-architecture/design-patterns/command
///
/// - Listeners (e.g. `ListenableBuilder`) react to running/error/completed.
/// - Re-entrant execution is blocked while [running] is true (prevents
///   double-tap firing the same action twice), unless the command is created
///   with `latestWins`: then the newest call counts and the results of older
///   ones are dropped.
/// - The most recent [Result] is exposed via [result] until cleared.
abstract class Command<T> extends ChangeNotifier {
  Command({this.latestWins = false});

  /// Whether a new call replaces the one in flight instead of being ignored.
  final bool latestWins;

  bool _running = false;
  bool _disposed = false;
  int _latestRun = 0;

  /// Whether the wrapped action is currently in flight.
  bool get running => _running;

  Result<T>? _result;

  /// The most recent [Result], or `null` while running / never executed /
  /// after [clearResult] is called.
  Result<T>? get result => _result;

  /// Whether the most recent run failed.
  bool get error => _result is Err<T>;

  /// Whether the most recent run succeeded.
  bool get completed => _result is Ok<T>;

  /// The successful value of the most recent run, or `null` otherwise.
  T? get value => switch (_result) {
        Ok<T>(:final value) => value,
        _ => null,
      };

  /// The exception of the most recent failure, or `null` otherwise.
  Exception? get errorObject => switch (_result) {
        Err<T>(:final error) => error,
        _ => null,
      };

  /// Clears the stored [Result] so listeners can react once and forget.
  void clearResult() {
    _result = null;
    notifyListeners();
  }

  Future<void> _execute(CommandAction0<T> action) async {
    if (_running && !latestWins) return;

    final run = ++_latestRun;
    _running = true;
    _result = null;
    notifyListeners();

    Result<T>? result;
    try {
      result = await action();
    } finally {
      if (run == _latestRun && !_disposed) {
        _result = result;
        _running = false;
        notifyListeners();
      }
    }
  }

  /// Drops the run in flight, if any: its result will not be used.
  void cancel() {
    _latestRun++;
    _running = false;
    clearResult();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// [Command] taking a single argument [A].
final class Command1<T, A> extends Command<T> {
  Command1(this._action, {super.latestWins});

  final CommandAction1<T, A> _action;

  /// Run the action with [argument].
  Future<void> execute(A argument) => _execute(() => _action(argument));
}
