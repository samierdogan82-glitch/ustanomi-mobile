import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/core/crash/crash_reporter.dart';

void main() {
  late List<Map<String, Object?>> sent;
  late DateTime clock;

  CrashReporter make(
          {bool enabled = true, int maxPerRun = 20, CrashSend? send}) =>
      CrashReporter(
        send: send ??
            (Map<String, Object?> b) async {
              sent.add(b);
            },
        enabled: enabled,
        maxPerRun: maxPerRun,
        now: () => clock,
        platform: 'android',
      );

  setUp(() {
    sent = <Map<String, Object?>>[];
    clock = DateTime(2026, 12, 1, 10);
  });

  test('payload matches the server contract', () {
    final Map<String, Object?> p = make().payload(
        'flutter', StateError('boom'), StackTrace.fromString('#0 a\n#1 b'));
    expect(p['kind'], 'flutter');
    expect(p['message'], 'StateError');
    expect(p['stack'], isEmpty);
    expect(p['appVersion'], kAppBuild);
    expect(p['platform'], 'android');
    // Server accepts [0-9A-Za-z.+-]{1,40} (includes/crash-reports.php).
    expect(RegExp(r'^[0-9A-Za-z.+\-]{1,40}$').hasMatch(kAppBuild), isTrue);
  });

  test('message and stack are capped', () {
    final Map<String, Object?> p = make().payload(
        'zone', Exception('x' * 2000), StackTrace.fromString('s' * 9000));
    expect((p['message']! as String).length, lessThanOrEqualTo(500));
    expect(p['stack'], isEmpty);
  });

  test('same error is not resent within the dedupe window', () async {
    final CrashReporter r = make();
    final StackTrace st = StackTrace.fromString('#0 FeedScreen.build');
    await r.report('flutter', StateError('boom'), st);
    await r.report('flutter', StateError('boom'), st);
    expect(sent, hasLength(1));
    clock = clock.add(const Duration(minutes: 11));
    await r.report('flutter', StateError('boom'), st);
    expect(sent, hasLength(2));
  });

  test('different errors are each sent', () async {
    final CrashReporter r = make();
    await r.report('flutter', StateError('a'), null);
    await r.report('flutter', ArgumentError('b'), null);
    await r.report('async', StateError('a'), null);
    expect(sent, hasLength(3));
  });

  test('stops after maxPerRun reports (crash loop)', () async {
    final CrashReporter r = make(maxPerRun: 3);
    for (int i = 0; i < 10; i++) {
      await r.report(
          'zone',
          StateError('e$i'),
          StackTrace.fromString(
              '#0 run (package:ustanomi_flutter/screen_$i.dart:5:2)'));
    }
    expect(sent, hasLength(3));
  });

  test('disabled reporter sends nothing', () async {
    await make(enabled: false).report('zone', StateError('x'), null);
    expect(sent, isEmpty);
  });

  test('a failing sender never throws', () async {
    final CrashReporter r = make(send: (_) async => throw Exception('offline'));
    await expectLater(r.report('zone', StateError('x'), null), completes);
  });

  test('no raw error, phone, email, OTP, local path or URL reaches sender',
      () async {
    const private =
        'name@example.invalid +905321234567 OTP 456789 Bearer abc123';
    await make().report(
        'zone',
        StateError(private),
        StackTrace.fromString(
            '#0 build (package:ustanomi_flutter/features/login.dart:41:2)\n'
            '#1 user (file:///home/private/test.dart:3:1)\n'
            '#2 https://example.invalid/?sensitive=yes\n$private'));
    expect(sent.single['message'], 'StateError');
    expect(sent.single['stack'], 'features/login.dart:41:2');
    for (final text in [
      'example.invalid',
      '532123',
      '456789',
      'private',
      'abc123',
      'sensitive'
    ]) {
      expect(sent.single.toString(), isNot(contains(text)));
    }
  });

  test('platform names match the server list', () {
    expect(crashPlatformName(TargetPlatform.android), 'android');
    expect(crashPlatformName(TargetPlatform.iOS), 'ios');
    expect(crashPlatformName(TargetPlatform.windows), 'other');
    expect(crashPlatformName(TargetPlatform.android, isWeb: true), 'web');
  });

  test('offline demo mode sender is a no-op', () async {
    await expectLater(
        httpCrashSend(apiBase: '')(<String, Object?>{}), completes);
  });

  test('framework errors are forwarded to the reporter', () async {
    final FlutterExceptionHandler? saved = FlutterError.onError;
    final CrashReporter r = make();
    FlutterError.onError = (_) {}; // keep test output quiet
    installCrashHandlers(r);
    FlutterError.onError!(FlutterErrorDetails(
        exception: StateError('layout'), stack: StackTrace.fromString('#0 x')));
    await Future<void>.delayed(Duration.zero);
    FlutterError.onError = saved;
    expect(sent.single['kind'], 'flutter');
    expect(sent.single['message'], 'StateError');
  });

  test('main.dart wires the reporter (guarded zone, release only)', () {
    final String src = File('lib/main.dart').readAsStringSync();
    expect(src.contains('runZonedGuarded('), isTrue);
    expect(src.contains('installCrashHandlers(crashReporter)'), isTrue);
    expect(src.contains('enabled: !kDebugMode'), isTrue);
  });
}
