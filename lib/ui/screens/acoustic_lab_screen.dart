import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/controller/telemetry_controller.dart';
import '../../core/models/models.dart';
import '../../core/services/sensor_bridge.dart';
import '../../core/services/service_interfaces.dart';
import '../permission_flow.dart';
import '../quantity_presentation.dart';
import '../widgets/controller_selector.dart';
import '../widgets/instruments.dart';
import '../widgets/provenance_badge.dart';
import '../widgets/spectrum_chart.dart';

/// Live sound level and spectrum. The app shell stops the microphone when the
/// user moves to a tab that does not show it.
class AcousticLabScreen extends StatefulWidget {
  const AcousticLabScreen({super.key, required this.controller});
  final TelemetryController controller;

  @override
  State<AcousticLabScreen> createState() => _AcousticLabScreenState();
}

class _AcousticLabScreenState extends State<AcousticLabScreen> {
  bool _busy = false;
  bool _didNotStart = false;

  TelemetryController get _controller => widget.controller;

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _didNotStart = false;
    });
    try {
      if (!await ensurePermission(
        context,
        _controller,
        AppPermission.microphone,
      )) {
        return;
      }
      if (!mounted) return;
      await _controller.startMicrophone();
      if (!mounted) {
        if (_controller.isMicrophoneActive) await _controller.stopMicrophone();
        return;
      }
      if (!_controller.isMicrophoneActive) {
        setState(() => _didNotStart = true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    setState(() => _busy = true);
    try {
      await _controller.stopMicrophone();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const gap = SizedBox(height: 16);
    return Scaffold(
      appBar: AppBar(title: const Text('Sound')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Level(controller: _controller),
            _ClippingAlert(controller: _controller),
            gap,
            ControllerSelector<bool>(
              listenable: _controller,
              select: () => _controller.isMicrophoneActive,
              builder: (context, active) => active
                  ? OutlinedButton.icon(
                      onPressed: _busy ? null : _stop,
                      icon: const Icon(Icons.stop),
                      label: const Text('Stop microphone'),
                    )
                  : FilledButton.icon(
                      onPressed: _busy ? null : _start,
                      icon: const Icon(Icons.mic_none),
                      label: const Text('Start microphone'),
                    ),
            ),
            ControllerSelector<bool>(
              listenable: _controller,
              select: () => _hasMicrophoneFault(_controller),
              builder: (context, fault) => !fault && !_didNotStart
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          'The microphone is not running. Another app or a '
                          'call may be using it.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                    ),
            ),
            ControllerSelector<bool>(
              listenable: _controller,
              select: () => _controller.isMicrophoneSilent,
              builder: (context, silent) => silent
                  ? Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          'No sound is reaching the app. Check that microphone '
                          'access is on for the whole phone.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            gap,
            _WeightingPicker(controller: _controller),
            ControllerSelector<bool>(
              listenable: _controller,
              select: () => _controller.calibration.micTrimDb == 0,
              builder: (context, uncalibrated) => uncalibrated
                  ? const Padding(
                      padding: EdgeInsets.only(top: 16),
                      child: _Notice(
                        icon: Icons.tune,
                        title: 'Uncalibrated microphone',
                        body:
                            'Levels are typically 3 to 10 dB off. To improve '
                            'them, match a sound level meter, an iPhone or an '
                            'Apple Watch in Settings.',
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            gap,
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _Figures(controller: _controller),
              ),
            ),
            gap,
            Semantics(
              header: true,
              child: Text('Spectrum', style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: ListenableBuilder(
                  listenable: _controller,
                  builder: (context, _) =>
                      SpectrumChart(spectrum: _live(_controller)?.spectrum),
                ),
              ),
            ),
            gap,
            Text(
              'Sound is analysed in memory. It is never stored or sent.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

bool _hasMicrophoneFault(TelemetryController c) =>
    !c.isMicrophoneActive &&
    switch (c.capabilities[SensorSource.microphone]) {
      CapabilityStatus.unavailableHardware ||
      CapabilityStatus.restrictedByOs ||
      CapabilityStatus.offlineOrUnavailable => true,
      _ => false,
    };

/// A snapshot left over from before the microphone stopped is not live.
AcousticSnapshot? _live(TelemetryController c) =>
    c.isMicrophoneActive ? c.acoustic : null;

String _unit(AcousticWeighting w) => switch (w) {
  AcousticWeighting.aWeighted => 'dBA',
  AcousticWeighting.cWeighted => 'dBC',
  AcousticWeighting.zWeighted => 'dBZ',
};

String _db(double? v) => v == null || !v.isFinite ? '—' : v.toStringAsFixed(1);

class _Level extends StatelessWidget {
  const _Level({required this.controller});
  final TelemetryController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final weighting = controller.weighting;
            final level = _live(controller)?.splFor(weighting);
            return Semantics(
              label: controller.isMicrophoneSilent
                  ? 'Sound level, no sound is reaching the app'
                  : level == null
                  ? 'Sound level, microphone off'
                  : 'Sound level ${_db(level)} ${_unit(weighting)}',
              excludeSemantics: true,
              child: SoundMeter(
                level: level,
                peak: _live(controller)?.peakHoldSpl,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        _db(level),
                        style: theme.textTheme.displayLarge?.copyWith(
                          fontSize: 76,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _unit(weighting),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        ControllerSelector<ProvenanceTier>(
          listenable: controller,
          select: () =>
              controller.readingFor(QuantityKind.acousticSpl).provenance,
          builder: (context, tier) => ProvenanceBadge(tier: tier),
        ),
      ],
    );
  }
}

class _ClippingAlert extends StatefulWidget {
  const _ClippingAlert({required this.controller});
  final TelemetryController controller;

  @override
  State<_ClippingAlert> createState() => _ClippingAlertState();
}

class _ClippingAlertState extends State<_ClippingAlert> {
  // Overloads come and go within a frame; without a hold the alert flickers.
  static const _hold = Duration(seconds: 3);
  DateTime? _lastClip;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _visible = _evaluate();
    widget.controller.addListener(_onChange);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChange);
    super.dispose();
  }

  bool _evaluate() {
    final snapshot = _live(widget.controller);
    if (snapshot == null) {
      _lastClip = null;
      return false;
    }
    if (snapshot.isClipped) _lastClip = snapshot.timestamp;
    final last = _lastClip;
    return last != null && snapshot.timestamp.difference(last) < _hold;
  }

  void _onChange() {
    final visible = _evaluate();
    if (visible != _visible) setState(() => _visible = visible);
  }

  @override
  Widget build(BuildContext context) => _visible
      ? Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Semantics(
            liveRegion: true,
            child: const _Notice(
              icon: Icons.warning_amber,
              title: 'Too loud for this microphone',
              body:
                  'The true level is higher than shown. Loud sound saturates '
                  'phone microphones, at a level that differs by phone.',
              isError: true,
            ),
          ),
        )
      : const SizedBox.shrink();
}

class _WeightingPicker extends StatelessWidget {
  const _WeightingPicker({required this.controller});
  final TelemetryController controller;

  @override
  Widget build(BuildContext context) => ControllerSelector<AcousticWeighting>(
    listenable: controller,
    select: () => controller.weighting,
    builder: (context, weighting) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<AcousticWeighting>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: AcousticWeighting.aWeighted,
              label: Text('A', semanticsLabel: 'A weighting'),
            ),
            ButtonSegment(
              value: AcousticWeighting.cWeighted,
              label: Text('C', semanticsLabel: 'C weighting'),
            ),
            ButtonSegment(
              value: AcousticWeighting.zWeighted,
              label: Text('Z', semanticsLabel: 'Z weighting'),
            ),
          ],
          selected: {weighting},
          onSelectionChanged: (s) => controller.setWeighting(s.first),
        ),
        const SizedBox(height: 4),
        Text(switch (weighting) {
          AcousticWeighting.aWeighted =>
            'A weighting follows human hearing. Used for most noise limits.',
          AcousticWeighting.cWeighted =>
            'C weighting keeps more bass. Used for loud sounds and peaks.',
          AcousticWeighting.zWeighted =>
            'Z weighting is flat: every frequency counts equally.',
        }, style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );
}

class _Figures extends StatelessWidget {
  const _Figures({required this.controller});
  final TelemetryController controller;

  static String _source(String raw) => switch (raw) {
    'UNPROCESSED' => 'Unprocessed',
    'VOICE_RECOGNITION' => 'Voice recognition',
    'MIC' => 'Standard, the phone may adjust the level',
    'iOS_MEASUREMENT' => 'Measurement mode',
    'BROWSER' => 'Browser, which may adjust the level',
    _ => raw,
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final s = _live(controller);
          final hz = s?.spectrum.dominantFrequencyHz;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Figure(
                'Peak hold',
                s == null
                    ? '—'
                    : '${_db(s.peakHoldSpl)} ${_unit(controller.weighting)}',
              ),
              _Figure('Digital level', s == null ? '—' : '${_db(s.dbfs)} dBFS'),
              _Figure(
                QuantityPresentation.of(QuantityKind.dominantFrequency).title,
                s == null
                    ? '—'
                    : hz == null
                    ? 'No clear peak'
                    : '${hz.round()} Hz',
              ),
              _Figure('Capture source', s == null ? '—' : _source(s.source)),
            ],
          );
        },
      ),
      const SizedBox(height: 8),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          onPressed: controller.resetPeakHold,
          icon: const Icon(Icons.refresh),
          label: const Text('Reset peak'),
        ),
      ),
    ],
  );
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          children: [
            Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Text(value, style: theme.textTheme.titleSmall),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.title,
    required this.body,
    this.isError = false,
  });
  final IconData icon;
  final String title;
  final String body;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = isError ? scheme.onErrorContainer : scheme.onSurface;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isError ? scheme.errorContainer : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: foreground),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: foreground,
                  ),
                ),
                Text(
                  body,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: foreground,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
