import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/utils/command.dart';
import 'package:flutter_weather/utils/result.dart';

void main() {
  group('Command', () {
    test('execute transitions through running -> completed', () async {
      final completer = Completer<Result<int>>();
      final cmd = Command1<int, void>((_) => completer.future);

      final notifications = <String>[];
      cmd.addListener(() => notifications
          .add('running=${cmd.running} completed=${cmd.completed}'));

      final future = cmd.execute(null);
      expect(cmd.running, isTrue);
      expect(cmd.completed, isFalse);

      completer.complete(const Result.ok(7));
      await future;

      expect(cmd.running, isFalse);
      expect(cmd.completed, isTrue);
      expect(cmd.value, 7);
      expect(notifications.first, 'running=true completed=false');
      expect(notifications.last, 'running=false completed=true');
    });

    test('execute is no-op while already running', () async {
      var calls = 0;
      final cmd = Command1<int, void>((_) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return const Result.ok(0);
      });

      final first = cmd.execute(null);
      await cmd.execute(null);
      await first;

      expect(calls, 1);
    });

    test('error result is captured and clearable', () async {
      final cmd = Command1<int, void>((_) async => Result.err(Exception('nope')));
      await cmd.execute(null);
      expect(cmd.error, isTrue);
      expect(cmd.errorObject, isA<Exception>());

      cmd.clearResult();
      expect(cmd.error, isFalse);
      expect(cmd.completed, isFalse);
      expect(cmd.result, isNull);
    });
  });

  group('Command1', () {
    test('forwards argument to the action', () async {
      final cmd = Command1<String, int>((n) async => Result.ok('n=$n'));
      await cmd.execute(3);
      expect(cmd.value, 'n=3');
    });
  });

  group('latestWins', () {
    test('the newest call counts, whatever finishes last', () async {
      final gates = {1: Completer<void>(), 2: Completer<void>()};
      final cmd = Command1<int, int>((n) async {
        await gates[n]!.future;
        return Result.ok(n);
      }, latestWins: true);

      final first = cmd.execute(1);
      final second = cmd.execute(2);
      gates[2]!.complete();
      await second;
      expect(cmd.value, 2);
      gates[1]!.complete();
      await first;
      expect(cmd.value, 2);
      expect(cmd.running, isFalse);
    });

    test('cancel drops the run in flight', () async {
      final gate = Completer<void>();
      final cmd = Command1<int, void>((_) async {
        await gate.future;
        return const Result.ok(1);
      }, latestWins: true);
      final run = cmd.execute(null);
      cmd.cancel();
      gate.complete();
      await run;
      expect(cmd.result, isNull);
      expect(cmd.running, isFalse);
    });
  });
}
