import 'package:auth_session_kit/auth_session_kit.dart';
import 'package:test/test.dart';

import 'fakes.dart';

final loginTime = DateTime.utc(2026, 12, 3, 6);
const shift = Duration(hours: 12);

LoginSession sessionFor(String username, {Duration validFor = shift}) =>
    LoginSession(
      accessToken: 'token-$username',
      expiresAt: loginTime.add(validFor),
      user: {'id': username, 'username': username, 'full_name': username},
    );

void main() {
  late FakeClock clock;
  late FakeTimers timers;
  late SessionStore store;
  late List<SessionEnd> ended;

  setUp(() {
    clock = FakeClock(loginTime);
    timers = FakeTimers();
    store = SessionStore(clock: clock.now, timerFactory: timers.call);
    ended = [];
    store.onSessionEnd.listen(ended.add);
  });

  tearDown(() => store.dispose());

  test('starts with no session', () {
    expect(store.current, isNull);
  });

  test('start then current returns the same token and user', () {
    final session = sessionFor('nv001');
    store.start(session);

    expect(store.current, same(session));
    expect(store.current!.accessToken, 'token-nv001');
    expect(store.current!.user['username'], 'nv001');
  });

  group('expiry timer', () {
    test('is scheduled for the remaining time until expiresAt', () {
      clock.advance(const Duration(minutes: 5));
      store.start(sessionFor('nv001'));

      expect(timers.active, hasLength(1));
      expect(timers.active.single.delay, shift - const Duration(minutes: 5));
    });

    test('ends the session with reason expired, exactly once', () async {
      final session = sessionFor('nv001');
      store.start(session);

      clock.advance(shift);
      timers.active.single.fire();
      await pumpEventQueue();

      expect(store.current, isNull);
      expect(ended, hasLength(1));
      expect(ended.single.reason, SessionEndReason.expired);
      expect(ended.single.session, same(session));

      store.checkExpiry();
      store.logout();
      store.reportUnauthorized();
      await pumpEventQueue();
      expect(ended, hasLength(1));
    });
  });

  group('clock past expiresAt while the timer has not run', () {
    test('current returns null and emits expired', () async {
      store.start(sessionFor('nv001'));
      clock.advance(shift + const Duration(minutes: 30));

      expect(store.current, isNull);
      await pumpEventQueue();

      expect(ended.map((e) => e.reason), [SessionEndReason.expired]);
      expect(timers.active, isEmpty, reason: 'timer cancelled');
    });

    test('checkExpiry ends the session with reason expired', () async {
      store.start(sessionFor('nv001'));
      clock.advance(shift);

      store.checkExpiry();
      await pumpEventQueue();

      expect(ended.map((e) => e.reason), [SessionEndReason.expired]);
      expect(store.current, isNull);
    });

    test('checkExpiry before expiresAt keeps the session', () async {
      store.start(sessionFor('nv001'));
      clock.advance(shift - const Duration(seconds: 1));

      store.checkExpiry();
      await pumpEventQueue();

      expect(ended, isEmpty);
      expect(store.current, isNotNull);
    });

    test('a 401 after expiry is reported as expired', () async {
      store.start(sessionFor('nv001'));
      clock.advance(shift);

      store.reportUnauthorized();
      await pumpEventQueue();

      expect(ended.map((e) => e.reason), [SessionEndReason.expired]);
    });
  });

  group('reportUnauthorized', () {
    test('ends the session with reason rejected, once', () async {
      final session = sessionFor('nv001');
      store.start(session);

      store.reportUnauthorized();
      store.reportUnauthorized();
      await pumpEventQueue();

      expect(store.current, isNull);
      expect(ended, hasLength(1));
      expect(ended.single.reason, SessionEndReason.rejected);
      expect(ended.single.session, same(session));
      expect(timers.active, isEmpty, reason: 'timer cancelled');
    });

    test('ignores a 401 for a token that is no longer current', () async {
      store.start(sessionFor('nv001'));
      store.start(sessionFor('nv002'));

      store.reportUnauthorized(token: 'token-nv001');
      await pumpEventQueue();

      expect(ended, isEmpty);
      expect(store.current!.user['username'], 'nv002');
    });

    test('accepts a 401 for the current token', () async {
      store.start(sessionFor('nv001'));

      store.reportUnauthorized(token: 'token-nv001');
      await pumpEventQueue();

      expect(ended.map((e) => e.reason), [SessionEndReason.rejected]);
    });

    test('without a session does nothing', () async {
      store.reportUnauthorized();
      await pumpEventQueue();
      expect(ended, isEmpty);
    });
  });

  group('logout', () {
    test('ends the session with reason loggedOut, once', () async {
      store.start(sessionFor('nv001'));

      store.logout();
      store.logout();
      await pumpEventQueue();

      expect(store.current, isNull);
      expect(ended.map((e) => e.reason), [SessionEndReason.loggedOut]);
      expect(timers.active, isEmpty, reason: 'timer cancelled');
    });

    test('without a session does nothing', () async {
      store.logout();
      await pumpEventQueue();
      expect(ended, isEmpty);
    });
  });

  group('starting a new session while one is active', () {
    test('the old timer does not end the new session', () async {
      store.start(sessionFor('nv001', validFor: const Duration(hours: 1)));
      final oldTimer = timers.active.single;
      final newer = sessionFor('nv002');
      store.start(newer);

      clock.advance(const Duration(hours: 1));
      oldTimer.fireEvenIfCancelled();
      await pumpEventQueue();

      expect(store.current, same(newer));
      expect(ended, isEmpty);
      expect(oldTimer.isActive, isFalse, reason: 'old timer cancelled');
    });

    test('the new session still expires on its own timer', () async {
      store.start(sessionFor('nv001'));
      final newer = sessionFor('nv002', validFor: const Duration(hours: 2));
      store.start(newer);

      clock.advance(const Duration(hours: 2));
      timers.active.single.fire();
      await pumpEventQueue();

      expect(store.current, isNull);
      expect(ended, hasLength(1));
      expect(ended.single.session, same(newer));
      expect(ended.single.reason, SessionEndReason.expired);
    });

    test('replacing a session emits no end event', () async {
      store.start(sessionFor('nv001'));
      store.start(sessionFor('nv002'));
      await pumpEventQueue();
      expect(ended, isEmpty);
    });

    test('a later session ends independently of the earlier one', () async {
      store.start(sessionFor('nv001'));
      store.logout();
      store.start(sessionFor('nv002'));
      store.reportUnauthorized();
      await pumpEventQueue();

      expect(ended.map((e) => (e.session.user['username'], e.reason)), [
        ('nv001', SessionEndReason.loggedOut),
        ('nv002', SessionEndReason.rejected),
      ]);
    });
  });

  test('starting an already expired session ends it as expired', () async {
    clock.advance(shift);
    store.start(sessionFor('nv001'));
    await pumpEventQueue();

    expect(store.current, isNull);
    expect(ended.map((e) => e.reason), [SessionEndReason.expired]);
    expect(timers.active, isEmpty);
  });

  test('every listener receives the end event', () async {
    final second = <SessionEnd>[];
    store.onSessionEnd.listen(second.add);
    store.start(sessionFor('nv001'));

    store.logout();
    await pumpEventQueue();

    expect(ended, hasLength(1));
    expect(second, hasLength(1));
  });

  test('dispose cancels the timer and closes the stream', () async {
    store.start(sessionFor('nv001'));
    var done = false;
    store.onSessionEnd.listen(null, onDone: () => done = true);

    await store.dispose();

    expect(timers.active, isEmpty);
    expect(done, isTrue);
    expect(store.current, isNull);
  });

  test('defaults to the system clock and real timers', () {
    final real = SessionStore();
    addTearDown(real.dispose);
    final session = LoginSession(
      accessToken: 't',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      user: const {},
    );
    real.start(session);
    expect(real.current, same(session));
  });
}
