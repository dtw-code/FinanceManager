/// Speech to text on the device, through `speech_to_text`.
///
/// Nothing here reaches the network on purpose, and no audio is written
/// anywhere: the platform recogniser hears the microphone and hands back
/// words. That is the whole reason this is the first implementation — it
/// keeps the privacy screen's promises true without a new one to make.
///
/// The plugin and the permission check are both behind small ports, so the
/// mapping from a platform's error strings to something a person can act
/// on is testable without a device.
library;

import 'dart:async';

import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';

import 'package:expense_tracker/services/speech/speech_transcriber.dart';

/// What this needs from a speech plugin, in this app's own terms.
///
/// Deliberately not the plugin's own interface: a fake in a test should not
/// have to know about `SpeechRecognitionResult`, and the one method that
/// matters here — the difference between stopping and cancelling — is
/// clearer when it is the only pair on offer.
abstract class SpeechEngine {
  /// Reaches the recogniser. False means there is none to be had.
  Future<bool> initialize({
    required void Function(String errorMsg, bool permanent) onError,
    required void Function(String status) onStatus,
  });

  Future<void> listen({
    required void Function(String words, bool isFinal) onResult,
    void Function(double level)? onSoundLevel,
    List<String> contextualPhrases,
  });

  /// Ends the session and lets the engine return what it heard.
  Future<void> stop();

  /// Ends the session and throws it away.
  Future<void> cancel();
}

/// How the microphone permission stands.
enum MicPermissionStatus { granted, denied, permanentlyDenied }

abstract class MicPermission {
  Future<MicPermissionStatus> request();

  /// Opens the system settings page for the app. The only way back from
  /// [MicPermissionStatus.permanentlyDenied].
  Future<void> openSettings();
}

/// The real plugin.
class PluginSpeechEngine implements SpeechEngine {
  PluginSpeechEngine({SpeechToText? speech}) : _speech = speech ?? SpeechToText();

  final SpeechToText _speech;

  @override
  Future<bool> initialize({
    required void Function(String errorMsg, bool permanent) onError,
    required void Function(String status) onStatus,
  }) {
    return _speech.initialize(
      onError: (SpeechRecognitionError e) => onError(e.errorMsg, e.permanent),
      onStatus: onStatus,
    );
  }

  @override
  Future<void> listen({
    required void Function(String words, bool isFinal) onResult,
    void Function(double level)? onSoundLevel,
    List<String> contextualPhrases = const [],
  }) {
    return _speech.listen(
      onResult: (SpeechRecognitionResult r) =>
          onResult(r.recognizedWords, r.finalResult),
      onSoundLevelChange: onSoundLevel,
      listenOptions: SpeechListenOptions(
        partialResults: true,
        // False on purpose: a permanent error is reported and this class
        // ends the session itself, so there is one place that decides what
        // happens when something goes wrong.
        cancelOnError: false,
        listenMode: ListenMode.dictation,
        contextualPhrases: contextualPhrases,
        // Generous, because the user's finger decides when this ends, not
        // a silence. Android still imposes a pause of one to three seconds
        // that cannot be overridden, so a long think mid-sentence can
        // still cut the session short — which is why a release collects
        // what was heard rather than assuming the session is still open.
        pauseFor: const Duration(seconds: 10),
        listenFor: const Duration(minutes: 2),
      ),
    );
  }

  @override
  Future<void> stop() => _speech.stop();

  @override
  Future<void> cancel() => _speech.cancel();
}

/// The real permission check.
class HandlerMicPermission implements MicPermission {
  const HandlerMicPermission();

  @override
  Future<MicPermissionStatus> request() async {
    final status = await Permission.microphone.request();
    if (status.isGranted || status.isLimited) return MicPermissionStatus.granted;
    if (status.isPermanentlyDenied || status.isRestricted) {
      return MicPermissionStatus.permanentlyDenied;
    }
    return MicPermissionStatus.denied;
  }

  @override
  Future<void> openSettings() => openAppSettings();
}

/// Speech to text through whatever the platform provides.
class DeviceSpeechTranscriber implements SpeechTranscriber {
  DeviceSpeechTranscriber({SpeechEngine? engine, MicPermission? permission})
    : _engine = engine ?? PluginSpeechEngine(),
      _permission = permission ?? const HandlerMicPermission();

  final SpeechEngine _engine;
  final MicPermission _permission;

  final _results = StreamController<SpeechResult>.broadcast();
  final _levels = StreamController<double>.broadcast();

  bool _initialised = false;
  bool _listening = false;
  bool _disposed = false;

  /// Finals, joined. Android can report more than one in a long session,
  /// and each arrives as the words of that fragment rather than of the
  /// whole session.
  String _committed = '';

  /// The fragment still being revised.
  String _partial = '';

  /// Which session the results arriving belong to.
  ///
  /// Each `listen()` gets a closure carrying the number the session had,
  /// and a result stamped with a number that is no longer current is
  /// dropped. That covers a result still in flight when a new session
  /// opens, and anything arriving after disposal.
  ///
  /// It is **not** a complete answer to the engine's last word arriving
  /// late, and nothing here should be read as one: the plugin holds a
  /// single handler, so a straggler from one session that arrives after
  /// the next has begun is delivered through the new session's closure and
  /// carries its number. What stops that reaching the field is the screen,
  /// which only writes what it hears while a dictation is open — see
  /// `AskPage._onHeard`. Here the guarantee is narrower and worth having
  /// on its own: a session always begins with nothing committed.
  int _session = 0;

  @override
  bool get isAvailable => _initialised;

  @override
  bool get isListening => _listening;

  @override
  Stream<SpeechResult> get results => _results.stream;

  @override
  Stream<double> get soundLevel => _levels.stream;

  /// The permission handler, exposed so a screen can offer the one thing
  /// that helps after a permanent refusal.
  Future<void> openSettings() => _permission.openSettings();

  @override
  Future<void> start({List<String> contextualPhrases = const []}) async {
    if (_disposed) {
      throw StateError('start() on a disposed transcriber');
    }
    if (_listening) {
      throw StateError('already listening; stop() the session first');
    }

    final permission = await _permission.request();
    switch (permission) {
      case MicPermissionStatus.granted:
        break;
      case MicPermissionStatus.denied:
        throw const SpeechException(
          SpeechFailure.permissionDenied,
          'The microphone is needed to hear you. Tap and hold again to '
              'allow it.',
        );
      case MicPermissionStatus.permanentlyDenied:
        throw const SpeechException(
          SpeechFailure.permissionPermanentlyDenied,
          'The microphone is turned off for this app. Turn it on in '
              'Settings to speak instead of typing.',
        );
    }

    if (!_initialised) {
      _initialised = await _engine.initialize(
        onError: _onEngineError,
        onStatus: _onEngineStatus,
      );
    }
    if (!_initialised) {
      throw const SpeechException(
        SpeechFailure.unavailable,
        'This device has no speech recognition available. You can still '
            'type your question.',
      );
    }

    _committed = '';
    _partial = '';
    _listening = true;
    final session = ++_session;
    await _engine.listen(
      onResult: (words, isFinal) => _onResult(session, words, isFinal),
      onSoundLevel: (level) => _onSoundLevel(session, level),
      contextualPhrases: contextualPhrases,
    );
  }

  @override
  Future<void> stop() async {
    if (!_listening) return;
    _listening = false;
    // The engine stops reporting loudness the moment it is asked to stop,
    // so without this the bars would freeze at whatever was said last
    // rather than settling.
    if (!_levels.isClosed) _levels.add(0);
    // stop, never cancel: cancel throws away what was said, which to
    // somebody who just finished a sentence is indistinguishable from the
    // app losing it.
    await _engine.stop();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _session++;
    if (_listening) {
      _listening = false;
      await _engine.cancel();
    }
    await _results.close();
    await _levels.close();
  }

  void _onResult(int session, String words, bool isFinal) {
    if (_disposed || session != _session) return;

    if (isFinal) {
      _committed = _join(_committed, words);
      _partial = '';
    } else {
      _partial = words;
    }

    _emit(SpeechResult(text: _join(_committed, _partial), isFinal: isFinal));
  }

  /// Android reports the microphone's RMS in roughly [-2, 10] dB and iOS
  /// something similar; neither is documented as a range anyone can rely
  /// on. This maps that band onto 0..1 and clamps, which is all a picture
  /// of loudness needs, and leaves the number itself unused elsewhere so
  /// nothing can come to depend on the mapping being exact.
  void _onSoundLevel(int session, double level) {
    if (_disposed || session != _session) return;
    const floor = -2.0;
    const ceiling = 10.0;
    final scaled = (level - floor) / (ceiling - floor);
    if (!_levels.isClosed) _levels.add(scaled.clamp(0.0, 1.0));
  }

  void _onEngineStatus(String status) {
    // The engine ends a session on its own when it hears a long enough
    // silence. Nothing to report — a release will find the session already
    // closed, and stop() on a closed session does nothing.
    if (status == 'notListening' || status == 'done') _listening = false;
  }

  void _onEngineError(String errorMsg, bool permanent) {
    if (_disposed) return;
    _listening = false;
    _emitError(_failureFor(errorMsg, permanent));
  }

  /// Platform error strings, which are not for showing to anybody, turned
  /// into the handful of things that actually went wrong.
  SpeechException _failureFor(String errorMsg, bool permanent) {
    switch (errorMsg) {
      case 'error_no_match':
      case 'error_speech_timeout':
        return const SpeechException(
          SpeechFailure.noSpeech,
          'That did not come through. Hold the button and speak again.',
        );
      case 'error_network':
      case 'error_network_timeout':
        return const SpeechException(
          SpeechFailure.network,
          'Speech recognition needs the network right now, and it is not '
              'reachable.',
        );
      case 'error_permission':
      case 'error_audio_error':
        return const SpeechException(
          SpeechFailure.permissionDenied,
          'The microphone could not be opened. Check that nothing else is '
              'using it.',
        );
      case 'error_language_not_supported':
      case 'error_language_unavailable':
        return const SpeechException(
          SpeechFailure.unavailable,
          'This device has no language pack for speech. You can still type '
              'your question.',
        );
      default:
        return SpeechException(
          permanent ? SpeechFailure.unavailable : SpeechFailure.unknown,
          permanent
              ? 'Speech recognition is not working on this device. You can '
                  'still type your question.'
              : 'That did not work. Hold the button and try again.',
        );
    }
  }

  void _emit(SpeechResult result) {
    if (!_results.isClosed) _results.add(result);
  }

  void _emitError(Object error) {
    if (!_results.isClosed) _results.addError(error);
  }

  static String _join(String a, String b) {
    if (a.isEmpty) return b;
    if (b.isEmpty) return a;
    return '$a $b';
  }
}
