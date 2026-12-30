import 'package:material_ui/material_ui.dart';

import '../../core/models/models.dart';
import '../../core/physics/physics.dart';
import '../quantity_presentation.dart';
import '../theme/app_theme.dart';
import 'provenance_badge.dart' show provenanceLabel;
import 'sparkline.dart';

/// Age in words, coarse enough not to change every frame.
String formatAge(Duration age) {
  if (age.inMinutes < 1) return 'just now';
  if (age.inHours < 1) return '${age.inMinutes} min ago';
  if (age.inDays < 1) return '${age.inHours} h ago';
  return '${age.inDays} d ago';
}

/// One quantity on a ruled line: name, recent trend, value.
class ReadingRow extends StatelessWidget {
  const ReadingRow({
    super.key,
    required this.reading,
    required this.history,
    required this.units,
    required this.onOpen,
    this.message,
    this.staleAge,
    this.caption,
    this.footer,
    this.actionLabel,
    this.onAction,
  });

  final QuantityReading reading;
  final List<HistoryPoint> history;
  final UnitSystem units;
  final VoidCallback onOpen;

  /// Shown in place of the value when there is none.
  final String? message;

  /// Set for saved external data that could not be refreshed.
  final String? staleAge;

  /// A few words under the name.
  final String? caption;

  /// Drawn across the full width, under the value.
  final Widget? footer;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Converted as a difference, because °C to °F also has an offset.
  String? _uncertainty() {
    final value = reading.value;
    final u = reading.uncertaintyEstimate;
    if (value == null || u == null || !u.isFinite || u <= 0) return null;
    final a = convertForDisplay(value, reading.unit, units);
    final b = convertForDisplay(value + u, reading.unit, units);
    final text = (b.value - a.value).abs().toStringAsFixed(
      a.unit == 'inHg' ? 2 : QuantityPresentation.of(reading.kind).decimals,
    );
    return double.parse(text) == 0 ? null : '± $text ${a.unit}'.trimRight();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final p = QuantityPresentation.of(reading.kind);
    final shown = formatReading(reading, units);
    final color = context.provenanceColor(reading.provenance);
    final uncertainty = _uncertainty();
    final notes = [
      if (reading.isClipped)
        'Too loud for the microphone. Real level is higher.',
      if (staleAge != null) 'Outdated, from $staleAge',
    ];
    final label = [
      p.title,
      if (reading.hasValue) '${shown.value} ${shown.unit}'.trimRight(),
      if (uncertainty != null) uncertainty.replaceFirst('±', 'plus or minus'),
      if (reading.hasValue && caption != null) caption!,
      if (!reading.hasValue && message != null) message!,
      'Source: ${provenanceLabel(reading.provenance)}',
      ...notes,
    ].join(', ');

    // Side by side needs room for a name and a number of up to six digits.
    final isStacked = MediaQuery.textScalerOf(context).scale(16) > 21;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final hasSideAction = !isStacked && !reading.hasValue;

    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(p.title, style: theme.textTheme.titleSmall),
        if (uncertainty != null) Text(uncertainty, style: muted),
        if (!reading.hasValue && message != null) Text(message!, style: muted),
        if (reading.hasValue && caption != null) Text(caption!, style: muted),
      ],
    );
    final value = Opacity(
      opacity: staleAge == null ? 1 : 0.6,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: isStacked
            ? AlignmentDirectional.centerStart
            : AlignmentDirectional.centerEnd,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              shown.value,
              maxLines: 1,
              style: theme.textTheme.headlineLarge,
            ),
            if (shown.unit.isNotEmpty) ...[
              const SizedBox(width: 4),
              Text(
                shown.unit,
                maxLines: 1,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
    final trend = history.length < 2
        ? null
        : Sparkline(points: history, color: color, height: 34);

    final action = actionLabel == null
        ? null
        : OutlinedButton(
            onPressed: onAction,
            child: Text(actionLabel!, textAlign: TextAlign.center),
          );
    final main = Semantics(
      container: true,
      button: true,
      label: label,
      hint: 'Opens details',
      onTap: onOpen,
      excludeSemantics: true,
      child: InkWell(
        onTap: onOpen,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isStacked || !reading.hasValue) ...[
                  name,
                  if (reading.hasValue) ...[value, ?trend],
                ] else
                  Row(
                    children: [
                      Expanded(flex: 10, child: name),
                      const SizedBox(width: 8),
                      Expanded(flex: 7, child: trend ?? const SizedBox()),
                      const SizedBox(width: 8),
                      Expanded(flex: 10, child: value),
                    ],
                  ),
                if (reading.hasValue && footer != null) ...[
                  const SizedBox(height: 8),
                  footer!,
                ],
                for (final note in notes)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      note,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: action == null
            ? main
            : hasSideAction
            ? Row(
                children: [
                  Expanded(child: main),
                  const SizedBox(width: 12),
                  action,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  main,
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: action,
                  ),
                ],
              ),
      ),
    );
  }
}
