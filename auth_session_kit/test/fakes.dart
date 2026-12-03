import 'dart:async';

/// Manual clock: time moves only when a test calls [advance].
class FakeClock {
  FakeClock(this._now);

  DateTime _now;

  DateTime now() => _now;

  void advance(Duration by) => _now = _now.add(by);
}

/// Timer factory that never fires on its own; tests fire timers explicitly.
class FakeTimers {
  final List<FakeTimer> created = [];

  Timer call(Duration delay, void Function() callback) {
    final timer = FakeTimer(delay, callback);
    created.add(timer);
    return timer;
  }

  /// Timers not cancelled and not fired yet.
  List<FakeTimer> get active => created.where((t) => t.isActive).toList();
}

class FakeTimer implements Timer {
  FakeTimer(this.delay, this._callback);

  final Duration delay;
  final void Function() _callback;
  bool _active = true;
  int _tick = 0;

  /// Runs the callback as a real timer would when its delay elapses.
  void fire() {
    if (!_active) return;
    _active = false;
    _tick++;
    _callback();
  }

  /// Runs the callback even if cancelled, to simulate a late timer that
  /// was already queued when it got cancelled.
  void fireEvenIfCancelled() {
    _active = false;
    _tick++;
    _callback();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;
}
