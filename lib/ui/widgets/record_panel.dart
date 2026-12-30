import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/controller/telemetry_controller.dart';
import '../../core/models/models.dart';
import '../../core/services/service_interfaces.dart';
import 'controller_selector.dart';

String formatElapsed(Duration d) {
  final s = d.isNegative ? 0 : d.inSeconds;
  String two(int n) => n.toString().padLeft(2, '0');
  final hours = s ~/ 3600;
  return '${hours > 0 ? '$hours:' : ''}${two(s ~/ 60 % 60)}:${two(s % 60)}';
}

String _samples(int n) => n == 1 ? '1 sample' : '$n samples';

/// Starts and stops a recording, and exports the last one.
class RecordPanel extends StatelessWidget {
  const RecordPanel({super.key, required this.controller});
  final TelemetryController controller;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border.symmetric(
        horizontal: BorderSide(
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: ControllerSelector<(TelemetrySession?, TelemetrySession?)>(
        listenable: controller,
        select: () => (controller.activeSession, controller.lastSession),
        builder: (context, s) {
          final (active, last) = s;
          if (active != null) {
            return _Recording(
              key: ValueKey(active.sessionId),
              controller: controller,
              session: active,
            );
          }
          return _Idle(controller: controller, last: last);
        },
      ),
    ),
  );
}

/// Text with its button at the end, or below it when there is little room.
class _TextAndButton extends StatelessWidget {
  const _TextAndButton({required this.text, required this.button});
  final Widget text;
  final Widget button;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(16) > 21 ||
          MediaQuery.sizeOf(context).width < 340
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [text, const SizedBox(height: 8), button],
        )
      : Row(
          children: [
            Expanded(child: text),
            const SizedBox(width: 12),
            button,
          ],
        );
}

class _Recording extends StatefulWidget {
  const _Recording({
    super.key,
    required this.controller,
    required this.session,
  });
  final TelemetryController controller;
  final TelemetrySession session;

  @override
  State<_Recording> createState() => _RecordingState();
}

class _RecordingState extends State<_Recording> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    // Sample count and time refresh once a second, not at the sensor rate.
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = widget.session;
    final elapsed = formatElapsed(DateTime.now().difference(s.startedAt));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _TextAndButton(
          text: Semantics(
            container: true,
            label: 'Recording, $elapsed, ${_samples(s.sampleCount)}',
            excludeSemantics: true,
            child: Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(Icons.fiber_manual_record, size: 16, color: scheme.error),
                Text(elapsed, style: theme.textTheme.titleLarge),
                Text(
                  _samples(s.sampleCount),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          button: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(48, 48),
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: widget.controller.stopRecording,
            icon: const Icon(Icons.stop),
            label: const Text('Stop recording'),
          ),
        ),
        if (s.droppedSamples > 0)
          Text(
            'Recording is full. New samples are not being kept.',
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
          ),
      ],
    );
  }
}

class _Idle extends StatefulWidget {
  const _Idle({required this.controller, required this.last});
  final TelemetryController controller;
  final TelemetrySession? last;

  @override
  State<_Idle> createState() => _IdleState();
}

class _IdleState extends State<_Idle> {
  bool _exporting = false;

  Future<void> _export(ExportFormat format) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _exporting = true);
    try {
      await widget.controller.exportLastSession(format);
    } on Object {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Export failed. The recording is still here.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final last = widget.last;
    final end = last?.endedAt;
    final canExport = last != null && last.sampleCount > 0 && !_exporting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _TextAndButton(
          text: Text(
            last == null
                ? 'Keeps readings in memory while the app is open.'
                : 'A new recording replaces the last one.',
            style: muted,
          ),
          button: FilledButton.icon(
            onPressed: widget.controller.startRecording,
            icon: const Icon(Icons.fiber_manual_record, size: 18),
            label: const Text('Record'),
          ),
        ),
        if (last != null) ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Divider(),
          ),
          Text('Last recording', style: theme.textTheme.titleSmall),
          Text(
            last.sampleCount == 0
                ? 'No samples were recorded.'
                : '${_samples(last.sampleCount)}'
                      '${end == null ? '' : ' in '
                                '${formatElapsed(end.difference(last.startedAt))}'}',
            style: muted,
          ),
          if (last.droppedSamples > 0)
            Text(
              '${_samples(last.droppedSamples)} did not fit and were not kept.',
              style: muted,
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: canExport ? () => _export(ExportFormat.csv) : null,
                child: const Text('Export CSV'),
              ),
              OutlinedButton(
                onPressed: canExport ? () => _export(ExportFormat.json) : null,
                child: const Text('Export JSON'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
