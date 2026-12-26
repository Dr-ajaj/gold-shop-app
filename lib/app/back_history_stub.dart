/// Outside the browser the system's back button already reaches the router.
void ownBrowserHistory() {}

class BackHistory {
  BackHistory({required this.depth, required this.back});
  final int Function() depth;
  final Future<void> Function() back;

  void start() {}
  void stop() {}
  void sync() {}
}
