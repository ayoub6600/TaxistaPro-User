import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

/// The captain of «احكي مع تاكسيستا»: he blinks by himself, his mouth moves while his clip plays, and he
/// smiles wide when the order is confirmed. Seven small drawings of the same face, shown one at a time.
class VoiceMascot extends StatefulWidget {
  const VoiceMascot({super.key, required this.talking, this.happy = false, this.size = 176, this.random});

  /// the assistant's clip is playing
  final bool talking;

  /// the order is confirmed
  final bool happy;
  final double size;

  /// tests give a seeded one
  final Random? random;

  static const frames = ['base', 'blink', 'wink', 'ajar', 'wide', 'oo', 'laugh'];
  static String asset(String frame) => 'assets/voice/captain_$frame.webp';

  /// the mouth while talking, one drawing every [_beat]
  static const mouth = ['ajar', 'wide', 'ajar', 'base', 'oo', 'wide', 'ajar', 'base', 'ajar', 'oo'];

  @override
  State<VoiceMascot> createState() => _VoiceMascotState();
}

class _VoiceMascotState extends State<VoiceMascot> {
  static const _beat = Duration(milliseconds: 125);
  static const _blink = Duration(milliseconds: 140);

  late final Random _random = widget.random ?? Random();
  Timer? _eyes, _mouth;
  String _frame = 'base';
  int _step = 0;
  bool _still = false; // the phone asks for less motion
  bool _cached = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_cached) {
      _cached = true;
      for (final f in VoiceMascot.frames) {
        // decoded before they are needed: a frame that is not ready would flash
        unawaited(precacheImage(AssetImage(VoiceMascot.asset(f)), context, onError: (_, __) {}));
      }
    }
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still != _still || (_eyes == null && _mouth == null && !still)) {
      _still = still;
      _run();
    }
  }

  @override
  void didUpdateWidget(VoiceMascot old) {
    super.didUpdateWidget(old);
    if (old.talking != widget.talking || old.happy != widget.happy) _run();
  }

  /// starts what the state asks for: the mouth while talking, else the eyes
  void _run() {
    _eyes?.cancel();
    _mouth?.cancel();
    _eyes = _mouth = null;
    if (widget.happy) return _face('laugh');
    if (_still) return _face(widget.talking ? 'ajar' : 'base');
    if (widget.talking) {
      _step = 0;
      _face(VoiceMascot.mouth.first);
      _mouth = Timer.periodic(_beat, (_) => _face(VoiceMascot.mouth[++_step % VoiceMascot.mouth.length]));
      return;
    }
    _face('base');
    _nextBlink();
  }

  void _nextBlink() {
    _eyes = Timer(Duration(milliseconds: 2400 + _random.nextInt(2600)), () {
      // now and then a wink instead
      _face(_random.nextInt(9) == 0 ? 'wink' : 'blink');
      _eyes = Timer(_blink, () {
        _face('base');
        _nextBlink();
      });
    });
  }

  void _face(String frame) {
    if (!mounted || frame == _frame) return;
    setState(() => _frame = frame);
  }

  @override
  void dispose() {
    _eyes?.cancel();
    _mouth?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: ClipOval(
          child: Image.asset(
            VoiceMascot.asset(_frame),
            key: ValueKey('voice-mascot-$_frame'),
            width: widget.size,
            height: widget.size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, __, ___) => Container(
              width: widget.size,
              height: widget.size,
              color: const Color(0xFFEAF2FF),
              alignment: Alignment.center,
              child: Icon(Icons.record_voice_over_rounded, size: widget.size * .45, color: const Color(0xFF1677FF)),
            ),
          ),
        ),
      );
}
