/// The picture of the microphone being open.
///
/// A row of bars, newest on the right, each one the loudness at the moment
/// it was sampled. It answers the one question a person has while holding
/// the button down — *is this thing hearing me* — which the words cannot,
/// because the words arrive a second late and not at all when the sentence
/// has not landed yet.
///
/// It is a picture, not a measurement. The loudness behind it is whatever
/// the platform's recogniser reports, mapped onto 0..1 by the transcriber,
/// and nothing is read off it.
///
/// Two decisions worth keeping:
///
/// * **The bars shift on a timer, not on the engine's reports.** Android
///   sends a level a handful of times a second and stops sending while
///   somebody pauses for breath. Driven straight off the stream the row
///   would stutter and then freeze, which reads as the microphone having
///   died. Sampling the latest level on a fixed beat makes it move at an
///   even pace, and a quiet moment is a run of short bars rather than no
///   movement at all.
/// * **The newest bar has a floor.** Silence is drawn as a thin line, not
///   as nothing, so the row keeps its shape while somebody thinks.
library;

import 'dart:async';

import 'package:flutter/material.dart';

/// How often the row shifts along.
const _beat = Duration(milliseconds: 70);

class VoiceWave extends StatefulWidget {
  const VoiceWave({
    super.key,
    required this.levels,
    this.bars = 32,
    this.height = 26,
    this.animate,
  });

  /// Loudness, 0..1, as it arrives. See `SpeechTranscriber.soundLevel`.
  final Stream<double> levels;

  final int bars;
  final double height;

  /// False holds the row still, for a widget test that would otherwise
  /// never settle, and for somebody who has asked the system for less
  /// movement.
  final bool? animate;

  @override
  State<VoiceWave> createState() => _VoiceWaveState();
}

class _VoiceWaveState extends State<VoiceWave> {
  /// The last [VoiceWave.bars] samples, oldest first. Growable, because
  /// every beat drops the oldest and appends the newest.
  late List<double> _history = _emptyHistory();

  List<double> _emptyHistory() =>
      List<double>.filled(widget.bars, 0, growable: true);
  StreamSubscription<double>? _levels;
  Timer? _timer;

  /// The last loudness reported, held until the next beat samples it.
  double _latest = 0;

  @override
  void initState() {
    super.initState();
    _levels = widget.levels.listen(
      (level) => _latest = level,
      // A failing session is the screen's problem, not this widget's; it
      // keeps drawing a flat line rather than taking the composer down.
      onError: (_) => _latest = 0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _retime();
  }

  @override
  void didUpdateWidget(VoiceWave oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bars != widget.bars) _history = _emptyHistory();
    if (oldWidget.animate != widget.animate) _retime();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _levels?.cancel();
    super.dispose();
  }

  bool get _animating =>
      widget.animate ??
      !(MediaQuery.maybeOf(context)?.disableAnimations ?? false);

  void _retime() {
    _timer?.cancel();
    if (!_animating) return;
    _timer = Timer.periodic(_beat, (_) => _shift());
  }

  void _shift() {
    if (!mounted) return;
    setState(() {
      _history
        ..removeAt(0)
        ..add(_latest);
      // Decay rather than hold: with nothing arriving the row falls quiet
      // over about a second instead of standing at the last shout.
      _latest *= 0.82;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: CustomPaint(
        painter: _WavePainter(
          levels: _history,
          colour: scheme.primary,
          quiet: scheme.primary.withValues(alpha: 0.35),
        ),
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  const _WavePainter({
    required this.levels,
    required this.colour,
    required this.quiet,
  });

  final List<double> levels;
  final Color colour;
  final Color quiet;

  @override
  void paint(Canvas canvas, Size size) {
    if (levels.isEmpty) return;

    final slot = size.width / levels.length;
    // Bars take two thirds of their slot, so the gap between them scales
    // with the width instead of being a number that only suits one phone.
    final width = (slot * 0.62).clamp(1.5, 5.0);
    final middle = size.height / 2;
    final radius = Radius.circular(width / 2);

    for (var i = 0; i < levels.length; i++) {
      final level = levels[i].clamp(0.0, 1.0);
      final height = (2 + level * (size.height - 2)).clamp(2.0, size.height);
      final x = slot * i + (slot - width) / 2;

      // The row fades out towards the left, so the newest bars read as the
      // live edge rather than the whole thing reading as one block.
      final age = levels.length == 1 ? 1.0 : i / (levels.length - 1);
      final paint = Paint()
        ..color = Color.lerp(quiet, colour, 0.25 + age * 0.75)!;

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, middle - height / 2, width, height),
          radius,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.colour != colour || !_same(old.levels, levels);

  static bool _same(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
