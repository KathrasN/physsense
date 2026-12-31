import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_platform.dart';
import '../../core/controller/telemetry_controller.dart';
import '../../core/models/models.dart';
import '../../core/physics/physics.dart';
import '../../core/services/service_interfaces.dart';
import '../permission_flow.dart';
import '../widgets/controller_selector.dart';
import '../widgets/web_link.dart';
import 'compliance_disclaimer_screen.dart';

/// Reads a typed number. A comma is a decimal separator unless it groups
/// thousands ("1,500"). Returns null for anything that is not a finite number.
double? parseUserNumber(String input) {
  var s = input.trim().replaceAll('\u2212', '-');
  if (RegExp(r'^[+-]?[1-9]\d{0,2}(,\d{3})+(\.\d+)?$').hasMatch(s)) {
    s = s.replaceAll(',', '');
  } else {
    s = s.replaceAll(',', '.');
  }
  if (!RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)$').hasMatch(s)) return null;
  final v = double.parse(s);
  return v.isFinite ? v : null;
}

/// Sea-level pressure in the user's unit.
String formatQnh(double hPa, UnitSystem system) {
  final shown = convertForDisplay(hPa, 'hPa', system);
  return '${shown.value.toStringAsFixed(2)} ${shown.unit}';
}

// A signed layout is asked for even where only positive numbers make sense:
// the iOS unsigned pad has no return key and no minus.
const TextInputType _numberKeyboard = TextInputType.numberWithOptions(
  signed: true,
  decimal: true,
);

String _signed(double v) {
  final s = v.toStringAsFixed(1);
  return double.parse(s) == 0
      ? '0.0'
      : v > 0
      ? '+$s'
      : s;
}

/// Calibration and settings.
class CalibrationScreen extends StatefulWidget {
  const CalibrationScreen({super.key, required this.controller});
  final TelemetryController controller;

  @override
  State<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends State<CalibrationScreen> {
  /// Part of the sections' keys: a reset also discards half-typed entries.
  int _resets = 0;

  TelemetryController get _controller => widget.controller;

  Future<void> _confirmReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Reset all settings?'),
        content: const Text(
          'Microphone trim, accelerometer calibration, sea-level pressure, '
          'units and the camera light estimate go back to their defaults, and '
          'the quick setup is offered again. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _controller.resetCalibration();
    if (!mounted) return;
    setState(() => _resets++);
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Settings reset')));
  }

  @override
  Widget build(BuildContext context) {
    // Browsers do not share camera exposure.
    final hasCameraLight =
        !isWebApp && Theme.of(context).platform == TargetPlatform.iOS;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      // Not a lazy list: that would drop half-typed entries when scrolled away.
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Section(
              title: 'Microphone trim',
              child: _MicTrimSection(
                key: ValueKey(('mic', _resets)),
                controller: _controller,
              ),
            ),
            _Section(
              title: 'Accelerometer',
              child: MotionCalibration(controller: _controller),
            ),
            _Section(
              title: 'Sea-level pressure (QNH)',
              child: _QnhSection(
                key: ValueKey(('qnh', _resets)),
                controller: _controller,
              ),
            ),
            _Section(
              title: 'Units',
              padded: false,
              child: _UnitsSection(controller: _controller),
            ),
            if (hasCameraLight)
              _Section(
                title: 'Light',
                padded: false,
                child: _CameraLightSection(controller: _controller),
              ),
            _Section(
              title: 'About',
              padded: false,
              child: _AboutSection(controller: _controller),
            ),
            // AppShell shows the setup in place of the tabs.
            OutlinedButton.icon(
              onPressed: () => unawaited(
                _controller.updateCalibration(
                  _controller.calibration.copyWith(setupDone: false),
                ),
              ),
              icon: const Icon(Icons.checklist),
              label: const Text('Run quick setup'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _confirmReset,
              icon: const Icon(Icons.restart_alt),
              label: const Text('Reset all settings'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.child,
    this.padded = true,
  });
  final String title;
  final Widget child;
  final bool padded;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: EdgeInsets.all(padded ? 16 : 0),
            child: child,
          ),
        ),
      ],
    ),
  );
}

/// Follows [text] until the user types; then keeps the draft until it is
/// accepted.
class _NumberEntry extends StatefulWidget {
  const _NumberEntry({
    super.key,
    required this.label,
    required this.suffix,
    required this.text,
    required this.action,
    required this.onSubmit,
    this.helper,
  });
  final String label;
  final String suffix;
  final String text;
  final String action;
  final String? helper;

  /// Returns an error message, or null when the value was accepted.
  final String? Function(double value) onSubmit;

  @override
  State<_NumberEntry> createState() => _NumberEntryState();
}

class _NumberEntryState extends State<_NumberEntry> {
  late final TextEditingController _text = TextEditingController(
    text: widget.text,
  );
  bool _edited = false;
  String? _error;

  @override
  void didUpdateWidget(_NumberEntry old) {
    super.didUpdateWidget(old);
    if (!_edited && _text.text != widget.text) _text.text = widget.text;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final value = parseUserNumber(_text.text);
    final error = value == null
        ? 'Enter a number, for example ${widget.text.isEmpty ? '65' : widget.text}'
        : widget.onSubmit(value);
    setState(() {
      _error = error;
      if (error == null) _edited = false;
    });
    if (error == null) FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: _text,
        keyboardType: _numberKeyboard,
        textInputAction: TextInputAction.done,
        autocorrect: false,
        decoration: InputDecoration(
          labelText: widget.label,
          suffixText: widget.suffix,
          helperText: widget.helper,
          helperMaxLines: 4,
          errorText: _error,
          errorMaxLines: 6,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) {
          _edited = true;
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      const SizedBox(height: 8),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton(onPressed: _submit, child: Text(widget.action)),
      ),
    ],
  );
}

class _MicTrimSection extends StatefulWidget {
  const _MicTrimSection({super.key, required this.controller});
  final TelemetryController controller;

  @override
  State<_MicTrimSection> createState() => _MicTrimSectionState();
}

class _MicTrimSectionState extends State<_MicTrimSection> {
  double? _dragging;
  int _drags = 0;

  void _save(double trim) => unawaited(
    widget.controller.updateCalibration(
      widget.controller.calibration.copyWith(micTrimDb: trim),
    ),
  );

  @override
  Widget build(BuildContext context) {
    const min = CalibrationProfile.minMicTrimDb;
    const max = CalibrationProfile.maxMicTrimDb;
    return ControllerSelector<(double, MicReference)>(
      listenable: widget.controller,
      select: () => (
        widget.controller.calibration.micTrimDb,
        widget.controller.calibration.micReference,
      ),
      builder: (context, s) {
        final (saved, reference) = s;
        final trim = _dragging ?? saved;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              saved == 0
                  ? 'Not calibrated. Phone microphones differ by several '
                        'decibels, so match this one to a better device '
                        'below.'
                  : '${_signed(saved)} dB is added to every sound level. '
                        'Levels are good to about '
                        '±${reference.errorDb.round()} dB.',
            ),
            const SizedBox(height: 8),
            Slider(
              value: trim.clamp(min, max),
              min: min,
              max: max,
              divisions: ((max - min) * 2).round(),
              label: '${_signed(trim)} dB',
              semanticFormatterCallback: (v) =>
                  'Microphone trim ${_signed(v)} decibels',
              onChangeStart: (v) => setState(() => _drags++),
              onChanged: (v) => setState(() => _dragging = v),
              onChangeEnd: (v) {
                _save(v);
                setState(() => _dragging = null);
              },
            ),
            const SizedBox(height: 8),
            _NumberEntry(
              key: ValueKey(_drags),
              label: 'Trim',
              suffix: 'dB',
              text: _signed(trim),
              action: 'Set trim',
              helper: 'From ${min.round()} to +${max.round()} dB',
              onSubmit: (v) {
                if (v < min || v > max) {
                  return 'Enter a value from ${min.round()} to '
                      '+${max.round()} dB';
                }
                _save(v);
                return null;
              },
            ),
            const Divider(height: 32),
            MicrophoneMatch(controller: widget.controller),
          ],
        );
      },
    );
  }
}

/// Works out the microphone trim from a device that shows the right level.
class MicrophoneMatch extends StatefulWidget {
  const MicrophoneMatch({super.key, required this.controller});
  final TelemetryController controller;

  @override
  State<MicrophoneMatch> createState() => _MicrophoneMatchState();
}

typedef _LevelSample = ({DateTime time, double untrimmedDb, bool clipped});

class _MicrophoneMatchState extends State<MicrophoneMatch> {
  static const _window = Duration(seconds: 3);

  final List<_LevelSample> _samples = [];
  AcousticSnapshot? _lastSnapshot;
  AcousticWeighting? _weighting;
  bool _startedHere = false;

  /// Starts as the one with the larger error, so that a user who overlooks the
  /// choice is not promised too much.
  MicReference _reference = MicReference.phoneOrWatch;
  bool _starting = false;
  bool _wasActive = false;

  TelemetryController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _wasActive = _controller.isMicrophoneActive;
    _collect();
    _controller.addListener(_onChange);
  }

  @override
  void dispose() {
    final controller = _controller;
    controller.removeListener(_onChange);
    if (_startedHere) {
      // Deferred: stopping notifies listeners, which may not rebuild while
      // the tree is being torn down.
      scheduleMicrotask(() {
        if (controller.isMicrophoneActive) {
          unawaited(controller.stopMicrophone());
        }
      });
    }
    super.dispose();
  }

  void _onChange() {
    final active = _controller.isMicrophoneActive;
    final changed = _collect();
    if (changed || active != _wasActive) setState(() => _wasActive = active);
  }

  /// Stores levels without the trim, so that changing it does not mix scales.
  bool _collect() {
    if (!_controller.isMicrophoneActive) {
      final had = _samples.isNotEmpty;
      _samples.clear();
      _lastSnapshot = null;
      return had;
    }
    final weighting = _controller.weighting;
    if (weighting != _weighting) {
      _samples.clear();
      _lastSnapshot = null;
      _weighting = weighting;
    }
    final snapshot = _controller.acoustic;
    // By time, because a new trim or peak reissues the same frame.
    if (snapshot == null || snapshot.timestamp == _lastSnapshot?.timestamp) {
      return false;
    }
    _lastSnapshot = snapshot;
    final level = snapshot.splFor(weighting);
    if (!level.isFinite) return false;
    _samples
      ..add((
        time: snapshot.timestamp,
        untrimmedDb: level - _controller.calibration.micTrimDb,
        clipped: snapshot.isClipped,
      ))
      ..removeWhere((s) => snapshot.timestamp.difference(s.time) > _window);
    return true;
  }

  /// Energy average over the window, before trim.
  double? get _untrimmedLevel {
    if (_samples.isEmpty) return null;
    final energy = _samples.fold<double>(
      0,
      (sum, s) => sum + math.pow(10, s.untrimmedDb / 10),
    );
    return 10 * math.log(energy / _samples.length) / math.ln10;
  }

  /// Phone apps and watches show A-weighted levels.
  void _useTheirWeighting() {
    if (_reference == MicReference.phoneOrWatch &&
        _controller.weighting != AcousticWeighting.aWeighted) {
      _controller.setWeighting(AcousticWeighting.aWeighted);
    }
  }

  Future<void> _start() async {
    setState(() => _starting = true);
    _useTheirWeighting();
    try {
      if (!await ensurePermission(
        context,
        _controller,
        AppPermission.microphone,
      )) {
        return;
      }
      if (!mounted) return;
      _startedHere = true;
      await _controller.startMicrophone();
      if (!mounted && _controller.isMicrophoneActive) {
        await _controller.stopMicrophone();
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  String? _apply(double reference) {
    if (reference < 20 || reference > 130) {
      return 'Enter its reading, from 20 to 130 dB';
    }
    final level = _untrimmedLevel;
    if (level == null) return 'No sound level yet. Try again in a moment.';
    if (_samples.any((s) => s.clipped)) {
      return 'The sound is too loud for the microphone. Lower it and try '
          'again.';
    }
    final trim = ((reference - level) * 10).roundToDouble() / 10;
    if (trim < CalibrationProfile.minMicTrimDb ||
        trim > CalibrationProfile.maxMicTrimDb) {
      return 'This needs a trim of ${_signed(trim)} dB, which is out of '
          'range. Check the reading and that both devices hear the same '
          'sound.';
    }
    unawaited(
      _controller.updateCalibration(
        _controller.calibration.copyWith(
          micTrimDb: trim,
          micReference: _reference,
        ),
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Microphone trim set to ${_signed(trim)} dB')),
    );
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = _controller.isMicrophoneActive;
    final letter = switch (_controller.weighting) {
      AcousticWeighting.aWeighted => 'A',
      AcousticWeighting.cWeighted => 'C',
      AcousticWeighting.zWeighted => 'Z',
    };
    final untrimmed = _untrimmedLevel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Match a better device', style: theme.textTheme.titleSmall),
        RadioGroup<MicReference>(
          groupValue: _reference,
          onChanged: (r) {
            setState(() => _reference = r!);
            _useTheirWeighting();
          },
          child: Column(
            children: [
              RadioListTile(
                contentPadding: EdgeInsets.zero,
                value: MicReference.phoneOrWatch,
                title: const Text('iPhone or Apple Watch (±5 dB)'),
                subtitle: Text(
                  'An iPhone with the free NIOSH Sound Level Meter app, the '
                  'Noise app on an Apple Watch, or a phone that was matched to '
                  'a sound level meter. Other phone apps are no better than '
                  'this one.'
                  // Only one app at a time gets the microphone.
                  '${theme.platform == TargetPlatform.iOS ? ' The NIOSH app can also run on this iPhone: note its '
                            'reading, then come back and start the microphone '
                            'while the same noise plays.' : ''}',
                ),
              ),
              const RadioListTile(
                contentPadding: EdgeInsets.zero,
                value: MicReference.meter,
                title: Text('Sound level meter (±3 dB)'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '1. Play steady noise at a moderate level, about 60 to 80 dB.\n'
          "2. Hold the other device's microphone next to this one's. "
          '${_reference == MicReference.meter ? 'Set it to $letter weighting' : 'Read its level in dBA'}.\n'
          '3. Type its reading. The app works out the trim.',
        ),
        const SizedBox(height: 12),
        if (active) ...[
          Text(
            untrimmed == null
                ? 'Listening'
                : 'This device reads '
                      '${(untrimmed + _controller.calibration.micTrimDb).toStringAsFixed(1)} '
                      'dB$letter (3 s average)',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          _NumberEntry(
            label: 'Its reading',
            suffix: 'dB$letter',
            text: '',
            action: 'Match',
            onSubmit: _apply,
          ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => unawaited(_controller.stopMicrophone()),
              icon: const Icon(Icons.stop),
              label: const Text('Stop microphone'),
            ),
          ),
        ] else
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: _starting ? null : _start,
              icon: const Icon(Icons.mic_none),
              label: const Text('Start microphone'),
            ),
          ),
      ],
    );
  }
}

/// Measures the phone at rest on its six sides.
class MotionCalibration extends StatefulWidget {
  const MotionCalibration({super.key, required this.controller});
  final TelemetryController controller;

  @override
  State<MotionCalibration> createState() => _MotionCalibrationState();
}

class _MotionCalibrationState extends State<MotionCalibration> {
  int _captured = 0;
  bool _running = false;

  TelemetryController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_onChange);
  }

  @override
  void dispose() {
    final controller = _c..removeListener(_onChange);
    if (controller.motionCalibration != null) {
      // Deferred: it notifies, and the tree is being torn down.
      scheduleMicrotask(controller.cancelMotionCalibration);
    }
    super.dispose();
  }

  /// The screen cannot be seen in every position, so each step is felt.
  void _onChange() {
    final sides = _c.motionCalibration;
    final finished =
        _running && sides == null && _captured == PhoneSide.values.length - 1;
    if (finished) {
      unawaited(HapticFeedback.heavyImpact());
    } else if ((sides?.length ?? 0) > _captured) {
      unawaited(HapticFeedback.mediumImpact());
    }
    _running = sides != null;
    _captured = sides?.length ?? 0;
  }

  static String _name(PhoneSide side) => switch (side) {
    PhoneSide.screen => 'Flat, screen up',
    PhoneSide.back => 'Flat, screen down',
    PhoneSide.top => 'Upright',
    PhoneSide.bottom => 'Upside down',
    PhoneSide.right => 'On its left edge',
    PhoneSide.left => 'On its right edge',
  };

  @override
  Widget build(BuildContext context) => ControllerSelector(
    listenable: _c,
    // A string, because sets are compared by identity.
    select: () => (
      _c.motionCalibration?.map((s) => s.name).join(','),
      _c.motionCalibrationFailed,
      _c.calibration.accelerometer != null,
      _c.motionCalibrationDrifted,
    ),
    builder: (context, s) {
      final (_, failed, calibrated, drifted) = s;
      final sides = _c.motionCalibration;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            sides != null
                ? 'Hold the phone still in each position for about two '
                      'seconds, in any order. Lean it against something for '
                      'the upright ones. '
                      // iPhone browsers cannot vibrate.
                      '${isWebApp ? 'Finished positions are ticked below.' : 'It vibrates when a position is done.'}'
                : failed
                ? 'That did not work: the readings did not fit together. '
                      'Keep the phone still in each position and try again.'
                : drifted
                ? 'The sensor has drifted since you calibrated it. Calibrate '
                      'it again.'
                : calibrated
                ? 'Calibrated. Acceleration, tilt and heading use the '
                      'correction.'
                : 'Not calibrated. Removing the constant error of the sensor '
                      'improves acceleration, tilt and heading. It takes '
                      'about a minute.',
          ),
          const SizedBox(height: 12),
          if (sides != null)
            for (final side in PhoneSide.values)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      sides.contains(side)
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      semanticLabel: sides.contains(side) ? 'Done' : 'To do',
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(_name(side))),
                  ],
                ),
              ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: sides == null
                  ? _c.startMotionCalibration
                  : _c.cancelMotionCalibration,
              child: Text(
                sides != null
                    ? 'Cancel'
                    : calibrated
                    ? 'Calibrate again'
                    : 'Calibrate accelerometer',
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _QnhSection extends StatelessWidget {
  const _QnhSection({super.key, required this.controller});
  final TelemetryController controller;

  static final double _hPaPerInHg =
      1 / convertForDisplay(1, 'hPa', UnitSystem.imperial).value;

  String? _setManual(double typed, UnitSystem system) {
    final imperial = system == UnitSystem.imperial;
    final hPa = imperial ? typed * _hPaPerInHg : typed;
    const min = CalibrationProfile.minQnhHpa;
    const max = CalibrationProfile.maxQnhHpa;
    if (hPa < min || hPa > max) {
      // Rounded inwards so that both quoted limits are accepted.
      final range = imperial
          ? '${((min / _hPaPerInHg * 100).ceil() / 100).toStringAsFixed(2)} to '
                '${((max / _hPaPerInHg * 100).floor() / 100).toStringAsFixed(2)} inHg'
          : '${min.round()} to ${max.round()} hPa';
      return 'Enter a pressure from $range';
    }
    unawaited(
      controller.updateCalibration(
        controller.calibration.copyWith(qnhPressureHpa: hPa, useAutoQnh: false),
      ),
    );
    return null;
  }

  void _setAutomatic(bool on) {
    final profile = controller.calibration;
    unawaited(
      controller.updateCalibration(
        on
            ? profile.copyWith(useAutoQnh: true)
            // Start from the value in use so that altitude does not jump.
            : profile.copyWith(
                useAutoQnh: false,
                qnhPressureHpa: controller.effectiveQnhHpa.clamp(
                  CalibrationProfile.minQnhHpa,
                  CalibrationProfile.maxQnhHpa,
                ),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ControllerSelector(
    listenable: controller,
    select: () => (
      wantsAuto: controller.calibration.useAutoQnh,
      isAuto: controller.isQnhAutomatic,
      inUse: controller.effectiveQnhHpa,
      manual: controller.calibration.qnhPressureHpa,
      units: controller.calibration.unitSystem,
    ),
    builder: (context, s) {
      final manual = convertForDisplay(s.manual, 'hPa', s.units);
      final origin = s.isAuto
          ? 'from Open-Meteo'
          : s.wantsAuto
          ? 'no online value yet'
          : 'set by you';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Used to turn air pressure into altitude. Weather changes it '
            'from day to day.',
          ),
          const SizedBox(height: 8),
          Text(
            'In use: ${formatQnh(s.inUse, s.units)}, $origin',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Automatic'),
            subtitle: const Text('Get it from Open-Meteo for your area'),
            value: s.wantsAuto,
            onChanged: _setAutomatic,
          ),
          if (!s.wantsAuto) ...[
            const SizedBox(height: 8),
            _NumberEntry(
              key: ValueKey(s.units),
              label: 'Sea-level pressure',
              suffix: manual.unit,
              text: manual.value.toStringAsFixed(2),
              action: 'Set pressure',
              onSubmit: (v) => _setManual(v, s.units),
            ),
          ],
        ],
      );
    },
  );
}

class _UnitsSection extends StatelessWidget {
  const _UnitsSection({required this.controller});
  final TelemetryController controller;

  @override
  Widget build(BuildContext context) => ControllerSelector<UnitSystem>(
    listenable: controller,
    select: () => controller.calibration.unitSystem,
    builder: (context, units) => RadioGroup<UnitSystem>(
      groupValue: units,
      onChanged: (v) {
        if (v == null) return;
        unawaited(
          controller.updateCalibration(
            controller.calibration.copyWith(unitSystem: v),
          ),
        );
      },
      child: const Column(
        children: [
          RadioListTile<UnitSystem>(
            value: UnitSystem.metric,
            title: Text('Metric'),
            subtitle: Text('hPa, m, °C, m/s²'),
          ),
          RadioListTile<UnitSystem>(
            value: UnitSystem.imperial,
            title: Text('Imperial'),
            subtitle: Text('inHg, ft, °F, ft/s²'),
          ),
        ],
      ),
    ),
  );
}

class _CameraLightSection extends StatelessWidget {
  const _CameraLightSection({required this.controller});
  final TelemetryController controller;

  Future<void> _set(BuildContext context, bool on) async {
    if (on &&
        !await ensurePermission(context, controller, AppPermission.camera)) {
      return;
    }
    await controller.updateCalibration(
      controller.calibration.copyWith(enableCameraLuxProxy: on),
    );
  }

  @override
  Widget build(BuildContext context) => ControllerSelector<bool>(
    listenable: controller,
    select: () => controller.calibration.enableCameraLuxProxy,
    builder: (context, enabled) => SwitchListTile(
      title: const Text('Estimate light with the camera'),
      subtitle: const Text(
        'iPhones do not share their light sensor with apps. This reads the '
        "camera's exposure settings instead. It is a rough estimate, and no "
        'picture is taken.',
      ),
      value: enabled,
      onChanged: (v) => unawaited(_set(context, v)),
    ),
  );
}

class _AboutSection extends StatelessWidget {
  const _AboutSection({required this.controller});
  final TelemetryController controller;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Padding(
        padding: EdgeInsets.all(16),
        child: Text(
          "PhysSense shows what your phone's sensors measure, and says where "
          'each value comes from. Weather and air quality data by '
          'Open-Meteo.com, licensed under CC BY 4.0.',
        ),
      ),
      const OpenMeteoLink(),
      if (isWebApp) ...[
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            'This is the web version. Browsers do not share air pressure, '
            'light, magnetic field, steps, phone heat or signal strength. The '
            'Android app has them.',
          ),
        ),
        const AndroidAppLink(),
      ],
      const Divider(),
      ListTile(
        leading: const Icon(Icons.shield_outlined),
        title: const Text('Limits and privacy'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  ComplianceDisclaimerScreen(controller: controller),
            ),
          ),
        ),
      ),
      const Divider(),
      PrivacyPolicyLink(),
      ListTile(
        leading: const Icon(Icons.article_outlined),
        title: const Text('Open-source licences'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () =>
            showLicensePage(context: context, applicationName: 'PhysSense'),
      ),
    ],
  );
}
