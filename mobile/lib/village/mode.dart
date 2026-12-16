/// No OS "connected" flag is used as evidence of server availability.
class Mode {
  Mode({
    this.manual = false,
    this.automatic = false,
    this.down = const Duration(seconds: 60),
    this.up = const Duration(seconds: 60),
  });
  final Duration down, up;
  bool manual, automatic, inspectCatalog = false, paused = false;
  bool? reachable;
  DateTime? checked, since;
  bool get village => (manual || automatic) && !inspectCatalog;
  bool get needsRadio => manual || automatic || reachable == false;
  void enter() {
    manual = true;
    inspectCatalog = false;
    paused = false;
  }

  void leave() {
    manual = automatic = inspectCatalog = false;
    paused = reachable != true;
  }

  void resetWindow() {
    since = null;
  }

  void record(
    bool ok,
    DateTime now, {
    required bool coordinating,
    bool foreground = true,
  }) {
    if (!foreground) {
      resetWindow();
      return;
    }
    final first = checked == null;
    if (ok != reachable || since == null || now.isBefore(since!)) {
      since = now;
    }
    checked = now;
    reachable = ok;
    final elapsed = now.difference(since!);
    if (!ok && !paused && !manual && (first || elapsed >= down)) {
      automatic = true;
    }
    if (ok && elapsed >= up) {
      paused = false;
      if (!manual && !coordinating) {
        automatic = false;
        inspectCatalog = false;
      }
    }
  }
}
