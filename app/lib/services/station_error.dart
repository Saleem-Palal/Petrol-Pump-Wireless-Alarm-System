/// A problem with a message that is safe to show on the screen.
class StationError implements Exception {
  const StationError(this.message);

  final String message;

  /// Gives the message by itself, ready to show.
  @override
  String toString() => message;
}

/// The Central ESP32 did not answer on Wi-Fi.
class NoAnswerError extends StationError {
  const NoAnswerError() : super('The Central ESP32 did not answer.');
}
