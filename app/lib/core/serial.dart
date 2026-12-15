/// Runs async jobs one after another. Later jobs see state updates from earlier ones.
class Serial {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then((_) {}, onError: (_, _) {});
    return result;
  }
}

/// Remembers one refresh that arrives while a source check is running.
class CheckLock {
  var _checking = false;
  var _refreshLater = false;

  bool start() {
    if (_checking) return false;
    _checking = true;
    return true;
  }

  bool requestRefresh() {
    if (_checking) {
      _refreshLater = true;
      return false;
    }
    return true;
  }

  bool finish() {
    _checking = false;
    if (!_refreshLater) return false;
    _refreshLater = false;
    return true;
  }
}

/// Coalesces overlapping refresh requests into the current run plus one follow-up.
class RefreshGate {
  var _running = false;
  var _again = false;

  bool request() {
    if (_running) {
      _again = true;
      return false;
    }
    _running = true;
    return true;
  }

  bool finish() {
    if (_again) {
      _again = false;
      return true;
    }
    _running = false;
    return false;
  }
}
