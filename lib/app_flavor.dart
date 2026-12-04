/// Compile-time distribution gates.
///
/// Default behavior remains the sideload build. Play builds pass:
/// --dart-define=STORE=play
class AppFlavor {
  const AppFlavor._();

  static const store = String.fromEnvironment('STORE');
  static const isPlay = store == 'play';
  static const isSideload = !isPlay;
}
