import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import '../../core/models/models.dart';
import '../../core/physics/gravity_sign.dart';
import '../../core/services/sensor_bridge.dart';
import '../../core/services/service_interfaces.dart';
import 'web_permission_service.dart';

/// [SensorBridge] over what browsers share: motion, compass and microphone.
class WebSensorBridge implements SensorBridge {
  WebSensorBridge(this._permissions);
  final WebPermissionService _permissions;

  /// Computers accept a listener for motion but never call it with values.
  static const Duration _firstEventLimit = Duration(seconds: 3);

  /// A phone call or another app can silence the microphone without a word.
  static const Duration _silenceLimit = Duration(seconds: 3);

  /// The same estimate as for the phone apps, for want of a better one.
  static const double _nominalSplAtFullScale = 120;

  static bool get _isIos => defaultTargetPlatform == TargetPlatform.iOS;

  Future<bool> get _mayUseMotion async =>
      await _permissions.check(AppPermission.activityRecognition) ==
      PermissionOutcome.granted;

  @override
  Future<Map<SensorSource, CapabilityStatus>> capabilities() async {
    final motion = await _mayUseMotion
        ? CapabilityStatus.available
        : CapabilityStatus.permissionRequired;
    return {
      SensorSource.accelerometer: motion,
      SensorSource.gyroscope: motion,
      SensorSource.compass: motion,
      SensorSource.microphone: CapabilityStatus.permissionRequired,
      for (final source in const [
        SensorSource.pressure,
        SensorSource.magnetometer,
        SensorSource.light,
        SensorSource.cameraExposure,
        SensorSource.steps,
        SensorSource.thermal,
        SensorSource.battery,
        SensorSource.wifi,
        SensorSource.cellular,
      ])
        source: CapabilityStatus.restrictedByOs,
    };
  }

  @override
  Future<Set<SensorSource>> simulatedSources() async => const {};

  @override
  Stream<VectorSample> get accelerometer {
    final sign = GravitySign(initial: _isIos ? -1 : 1);
    return _events(
      SensorSource.accelerometer,
      const ['devicemotion', 'deviceorientation'],
      (event, now) {
        if (event.type == 'deviceorientation') {
          final angles = event as web.DeviceOrientationEvent;
          final beta = angles.beta, gamma = angles.gamma;
          if (beta != null && gamma != null) sign.setOrientation(beta, gamma);
          return null;
        }
        final a = (event as web.DeviceMotionEvent).accelerationIncludingGravity;
        final x = a?.x, y = a?.y, z = a?.z;
        if (x == null || y == null || z == null) return null;
        final s = sign.add(x, y, z);
        return VectorSample(x * s, y * s, z * s, now);
      },
    );
  }

  @override
  Stream<VectorSample> get gyroscope =>
      _events(SensorSource.gyroscope, const ['devicemotion'], (event, now) {
        // The standard names alpha for the z axis, but Safari and Chrome both
        // send x, y and z in this order.
        final r = (event as web.DeviceMotionEvent).rotationRate;
        final x = r?.alpha, y = r?.beta, z = r?.gamma;
        if (x == null || y == null || z == null) return null;
        const radians = math.pi / 180;
        return VectorSample(x * radians, y * radians, z * radians, now);
      });

  @override
  Stream<CompassSample> get compass => _events(
    SensorSource.compass,
    // iPhones add the heading to the ordinary event; Chrome has its own event.
    [_isIos ? 'deviceorientation' : 'deviceorientationabsolute'],
    (event, now) {
      if (_isIos) {
        final heading = event
            .getProperty<JSNumber?>('webkitCompassHeading'.toJS)
            ?.toDartDouble;
        final accuracy = event
            .getProperty<JSNumber?>('webkitCompassAccuracy'.toJS)
            ?.toDartDouble;
        // A negative accuracy means that there is no heading.
        if (heading == null || accuracy == null || accuracy < 0) return null;
        return CompassSample(heading, now, accuracyDeg: accuracy);
      }
      final angles = event as web.DeviceOrientationEvent;
      final alpha = angles.alpha, beta = angles.beta;
      if (alpha == null || beta == null) return null;
      final heading = headingFromAngles(alpha, beta);
      return heading == null ? null : CompassSample(heading, now);
    },
  );

  Stream<T> _events<T>(
    SensorSource source,
    List<String> names,
    T? Function(web.Event event, DateTime now) read,
  ) => Stream<T>.multi((controller) {
    Timer? limit;
    var isOpen = true;
    final listener = ((web.Event event) {
      final sample = read(event, DateTime.now());
      if (sample == null || !isOpen) return;
      limit?.cancel();
      controller.add(sample);
    }).toJS;
    void close() {
      isOpen = false;
      limit?.cancel();
      for (final name in names) {
        web.window.removeEventListener(name, listener);
      }
    }

    void fail(CapabilityStatus status) {
      close();
      controller
        ..addError(SensorUnavailableException(source, status))
        ..close();
    }

    controller.onCancel = close;
    unawaited(
      _mayUseMotion.then((allowed) {
        if (!isOpen) return;
        if (!allowed) return fail(CapabilityStatus.permissionRequired);
        for (final name in names) {
          web.window.addEventListener(name, listener);
        }
        limit = Timer(
          _firstEventLimit,
          () => fail(CapabilityStatus.unavailableHardware),
        );
      }),
    );
  });

  @override
  Stream<AudioFrame> get audio => Stream<AudioFrame>.multi((controller) {
    var isOpen = true;
    web.MediaStream? stream;
    web.AudioContext? context;
    Timer? silence;

    void close() {
      isOpen = false;
      silence?.cancel();
      WebPermissionService.stopTracks(stream);
      if (context != null && context!.state != 'closed') {
        unawaited(context!.close().toDart.catchError((Object _) => null));
      }
    }

    void fail(CapabilityStatus status) {
      if (!isOpen) return;
      close();
      controller
        ..addError(SensorUnavailableException(SensorSource.microphone, status))
        ..close();
    }

    void listenForSilence() {
      silence?.cancel();
      silence = Timer(
        _silenceLimit,
        () => fail(CapabilityStatus.offlineOrUnavailable),
      );
    }

    Future<void> start() async {
      try {
        final input = stream = await _permissions.takeMicrophone();
        if (!isOpen) return WebPermissionService.stopTracks(input);
        final audio = context = web.AudioContext();
        await audio.audioWorklet.addModule('microphone.js').toDart;
        if (!isOpen) return;
        final node = web.AudioWorkletNode(audio, 'microphone');
        final rate = audio.sampleRate.round();
        node.port.onmessage = ((web.MessageEvent message) {
          if (!isOpen) return;
          listenForSilence();
          controller.add(
            AudioFrame(
              samples: (message.data! as JSFloat32Array).toDart,
              sampleRateHz: rate,
              source: 'BROWSER',
              nominalSplAtFullScale: _nominalSplAtFullScale,
              timestamp: DateTime.now(),
            ),
          );
        }).toJS;
        audio.createMediaStreamSource(input).connect(node);
        // Nothing runs unless it leads to the output. The node writes nothing
        // there, so nothing is heard.
        node.connect(audio.destination);
        listenForSilence();
        await audio.resume().toDart;
      } on Object catch (error) {
        fail(
          WebPermissionService.isRefusal(error)
              ? CapabilityStatus.permissionRequired
              : CapabilityStatus.offlineOrUnavailable,
        );
      }
    }

    controller.onCancel = close;
    unawaited(start());
  });

  static Stream<T> _blocked<T>(SensorSource source) => Stream<T>.error(
    SensorUnavailableException(source, CapabilityStatus.restrictedByOs),
  );

  @override
  Stream<PressureSample> get pressure => _blocked(SensorSource.pressure);
  @override
  Stream<VectorSample> get magnetometer => _blocked(SensorSource.magnetometer);
  @override
  Stream<LightSample> get light => _blocked(SensorSource.light);
  @override
  Stream<ExposureSample> get cameraExposure =>
      _blocked(SensorSource.cameraExposure);
  @override
  Stream<StepSample> get steps => _blocked(SensorSource.steps);
  @override
  Stream<ThermalSample> get thermal => _blocked(SensorSource.thermal);
  @override
  Stream<RadioSample> get radio => _blocked(SensorSource.wifi);
}
