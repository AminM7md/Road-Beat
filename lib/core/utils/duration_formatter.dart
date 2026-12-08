String formatDurationClock(Duration duration, {bool padMinutes = false}) {
  final totalSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  final minStr = padMinutes
      ? minutes.toString().padLeft(2, '0')
      : minutes.toString();
  final secStr = seconds.toString().padLeft(2, '0');
  return '$minStr:$secStr';
}
