import 'dart:async';

import 'login_session.dart';

/// Returns the current time. Inject a fake in tests.
typedef SessionClock = DateTime Function();

/// Creates a one-shot timer, with the same shape as `Timer.new`.
/// Inject a fake in tests so nothing waits in real time.
typedef SessionTimerFactory =
    Timer Function(Duration delay, void Function() callback);

/// Why a login session ended.
enum SessionEndReason {
  /// The clock reached `expiresAt`.
  expired,

  /// The server answered 401 to a request sent with the session's token.
  rejected,

  /// The user logged out.
  loggedOut,
}

/// Emitted on [SessionStore.onSessionEnd] when a session ends.
class SessionEnd {
  const SessionEnd(this.session, this.reason);

  /// The session that ended.
  final LoginSession session;

  /// Why it ended.
  final SessionEndReason reason;

  @override
  String toString() => 'SessionEnd(${reason.name}, $session)';
}

/// Holds the current [LoginSession] in memory and announces when it ends.
///
/// Every screen listens to [onSessionEnd] to return to the login screen.
/// Each session ends at most once, so it produces at most one event:
/// on [logout], on [reportUnauthorized], or when it expires (by the timer
/// set at [start], or when [current] / [checkExpiry] finds the clock past
/// `expiresAt`). Whatever ends a session, an expired session always ends
/// with [SessionEndReason.expired].
///
/// Never writes to disk and never decodes the token: closing the app ends
/// the session.
class SessionStore {
  /// [clock] defaults to the system clock in UTC; [timerFactory] defaults to
  /// `Timer.new`.
  SessionStore({SessionClock? clock, SessionTimerFactory? timerFactory})
    : _now = clock ?? _systemClock,
      _newTimer = timerFactory ?? Timer.new;

  final SessionClock _now;
  final SessionTimerFactory _newTimer;
  final StreamController<SessionEnd> _ended =
      StreamController<SessionEnd>.broadcast();

  LoginSession? _session;
  Timer? _expiryTimer;

  /// Session-end events, broadcast to every listener. Events are delivered
  /// asynchronously and are not replayed to listeners that subscribe later.
  Stream<SessionEnd> get onSessionEnd => _ended.stream;

  /// The active session, or `null`. If the clock is already past
  /// `expiresAt` (e.g. the app just came back from the background before the
  /// timer ran), ends the session as expired and returns `null`.
  LoginSession? get current {
    checkExpiry();
    return _session;
  }

  /// Makes [session] the active session and schedules its expiry.
  ///
  /// Replaces any active session without emitting an event for it; the old
  /// session's timer is cancelled and can no longer end anything. A session
  /// that is already expired ends at once as expired.
  void start(LoginSession session) {
    _cancelTimer();
    _session = session;
    if (_endIfExpired()) return;
    final remaining = session.expiresAt.difference(_now());
    _expiryTimer = _newTimer(remaining, () {
      // Guards against a late callback from a replaced session's timer.
      if (identical(_session, session)) _end(SessionEndReason.expired);
    });
  }

  /// Ends the active session because the user logged out. No-op without a
  /// session.
  void logout() {
    if (_session == null || _endIfExpired()) return;
    _end(SessionEndReason.loggedOut);
  }

  /// Ends the active session because the server answered 401.
  ///
  /// Pass the [token] the failed request carried to ignore a late 401 that
  /// belongs to an earlier session. No-op without a session.
  void reportUnauthorized({String? token}) {
    final session = _session;
    if (session == null || _endIfExpired()) return;
    if (token != null && token != session.accessToken) return;
    _end(SessionEndReason.rejected);
  }

  /// Ends the active session as expired if the clock is past `expiresAt`.
  /// Call this from the app's lifecycle observer on resume.
  void checkExpiry() => _endIfExpired();

  /// Cancels the timer, drops the session without an event and closes
  /// [onSessionEnd]. The store must not be used afterwards.
  Future<void> dispose() {
    _cancelTimer();
    _session = null;
    return _ended.close();
  }

  bool _endIfExpired() {
    final session = _session;
    if (session == null || !session.isExpiredAt(_now())) return false;
    _end(SessionEndReason.expired);
    return true;
  }

  void _end(SessionEndReason reason) {
    final session = _session!;
    _session = null;
    _cancelTimer();
    if (!_ended.isClosed) _ended.add(SessionEnd(session, reason));
  }

  void _cancelTimer() {
    _expiryTimer?.cancel();
    _expiryTimer = null;
  }
}

DateTime _systemClock() => DateTime.now().toUtc();
