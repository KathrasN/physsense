import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../core/services/service_interfaces.dart';

@JS('DeviceMotionEvent')
external JSObject? get _motionEvent;
@JS('DeviceOrientationEvent')
external JSObject? get _orientationEvent;

/// Permissions as browsers know them.
///
/// Safari often answers "prompt" even after the user has agreed, so an
/// agreement is also remembered here until the page closes.
class WebPermissionService implements PermissionService {
  final Map<AppPermission, PermissionOutcome> _answers = {};
  web.MediaStream? _microphone;
  Timer? _releaseMicrophone;

  /// Processing meant for calls would change the sound level.
  static web.MediaStreamConstraints get _audioOnly =>
      web.MediaStreamConstraints(
        audio: web.MediaTrackConstraints(
          echoCancellation: false.toJS,
          noiseSuppression: false.toJS,
          autoGainControl: false.toJS,
          channelCount: 1.toJS,
        ),
      );

  @override
  Future<PermissionOutcome> check(AppPermission permission) async {
    if (permission == AppPermission.activityRecognition) return _checkMotion();
    if (permission == AppPermission.camera) return PermissionOutcome.denied;
    final name = permission == AppPermission.location
        ? 'geolocation'
        : 'microphone';
    var state = 'prompt';
    try {
      final query = JSObject()..['name'] = name.toJS;
      state =
          (await web.window.navigator.permissions.query(query).toDart).state;
    } on Object {
      // Older browsers cannot be asked without prompting.
    }
    return switch (state) {
      'granted' => _answers[permission] = PermissionOutcome.granted,
      'denied' => _answers[permission] = PermissionOutcome.permanentlyDenied,
      _ => _answers[permission] ?? PermissionOutcome.denied,
    };
  }

  @override
  Future<PermissionOutcome> request(AppPermission permission) async {
    final outcome = switch (permission) {
      AppPermission.activityRecognition => await _requestMotion(),
      AppPermission.location => await _requestLocation(),
      AppPermission.microphone => await _requestMicrophone(),
      AppPermission.camera => PermissionOutcome.denied,
    };
    return _answers[permission] = outcome;
  }

  /// Web pages cannot open a browser's settings.
  @override
  Future<bool> openSettings() async => false;

  // Motion

  /// Safari asks before it shares motion; other browsers just share it.
  static bool _asks(JSObject? event) =>
      event != null && event.has('requestPermission');

  Future<PermissionOutcome> _checkMotion() async {
    const permission = AppPermission.activityRecognition;
    if (!_asks(_motionEvent)) return PermissionOutcome.granted;
    if (_answers[permission] case final known?) return known;
    try {
      // Outside a tap this cannot prompt: it answers from memory or fails.
      final answer = await _askMotion();
      if (_motionOutcome(answer) case final outcome?) {
        return _answers[permission] = outcome;
      }
    } on Object {
      // Not asked yet.
    }
    return PermissionOutcome.denied;
  }

  static PermissionOutcome? _motionOutcome(String answer) => switch (answer) {
    'granted' => PermissionOutcome.granted,
    'denied' => PermissionOutcome.permanentlyDenied,
    _ => null,
  };

  static Future<String> _askMotion() async {
    // Both at once, because both must start within the same tap. Safari shows
    // one prompt for the two.
    final asked = [
      for (final event in [_motionEvent, _orientationEvent])
        if (_asks(event))
          event!
              .callMethod<JSPromise<JSString>>('requestPermission'.toJS)
              .toDart,
    ];
    final answers = await Future.wait(asked);
    return answers.every((a) => a.toDart == 'granted') ? 'granted' : 'denied';
  }

  Future<PermissionOutcome> _requestMotion() async {
    if (!_asks(_motionEvent)) return PermissionOutcome.granted;
    final answer = await _duringTap(_askMotion);
    return _motionOutcome(answer ?? '') ?? PermissionOutcome.denied;
  }

  /// Flutter handles a tap when the finger lifts, which Safari does not count
  /// as a tap yet; the `touchend` and `click` right after it do count. So a
  /// refused attempt is made again on those. Null if none was accepted.
  static Future<String?> _duringTap(Future<String> Function() ask) {
    final result = Completer<String?>();
    var isAsking = false;
    var isLate = false;
    void attempt() {
      if (isAsking || result.isCompleted) return;
      isAsking = true;
      ask().then(
        (answer) {
          if (!result.isCompleted) result.complete(answer);
        },
        onError: (Object _) {
          isAsking = false;
          if (isLate && !result.isCompleted) result.complete(null);
        },
      );
    }

    final listener = ((web.Event _) => attempt()).toJS;
    const events = ['touchend', 'click'];
    for (final name in events) {
      web.window.addEventListener(name, listener, true.toJS);
    }
    final limit = Timer(const Duration(seconds: 2), () {
      isLate = true;
      // While the prompt is open there is no limit.
      if (!isAsking && !result.isCompleted) result.complete(null);
    });
    attempt();
    return result.future.whenComplete(() {
      limit.cancel();
      for (final name in events) {
        web.window.removeEventListener(name, listener, true.toJS);
      }
    });
  }

  // Location

  Future<PermissionOutcome> _requestLocation() {
    final result = Completer<PermissionOutcome>();
    void finish(PermissionOutcome outcome) {
      if (!result.isCompleted) result.complete(outcome);
    }

    web.window.navigator.geolocation.getCurrentPosition(
      ((web.GeolocationPosition _) => finish(PermissionOutcome.granted)).toJS,
      ((web.GeolocationPositionError error) => finish(
        error.code == web.GeolocationPositionError.PERMISSION_DENIED
            ? PermissionOutcome.permanentlyDenied
            // Allowed, but there is no position yet.
            : PermissionOutcome.granted,
      )).toJS,
      web.PositionOptions(maximumAge: 600000, timeout: 10000),
    );
    return result.future;
  }

  // Microphone

  Future<PermissionOutcome> _requestMicrophone() async {
    try {
      final stream = await _openMicrophone();
      // Kept for the measurement that follows, or Safari may ask twice.
      _microphone = stream;
      _releaseMicrophone = Timer(const Duration(seconds: 5), () {
        stopTracks(_microphone);
        _microphone = null;
      });
      return PermissionOutcome.granted;
    } on Object catch (error) {
      return isRefusal(error)
          ? PermissionOutcome.permanentlyDenied
          // No microphone, or it is busy: the measurement will say so.
          : PermissionOutcome.granted;
    }
  }

  static Future<web.MediaStream> _openMicrophone() =>
      web.window.navigator.mediaDevices.getUserMedia(_audioOnly).toDart;

  /// The stream from a request made just now, or a new one.
  Future<web.MediaStream> takeMicrophone() async {
    _releaseMicrophone?.cancel();
    final ready = _microphone;
    _microphone = null;
    return ready ?? await _openMicrophone();
  }

  static bool isRefusal(Object error) =>
      '$error'.contains('NotAllowedError') ||
      '$error'.contains('SecurityError');

  static void stopTracks(web.MediaStream? stream) {
    for (final track
        in stream?.getTracks().toDart ?? const <web.MediaStreamTrack>[]) {
      track.stop();
    }
  }
}
