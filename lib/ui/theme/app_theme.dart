import 'package:material_ui/material_ui.dart';

import '../../core/models/quantity.dart';

/// The look is that of bench instruments: meter yellow on graphite in the dark,
/// green engineering paper and ink in the light. Yellow marks what is live and
/// what can be pressed; red marks recording, clipping and errors.
@immutable
class ProvenancePalette extends ThemeExtension<ProvenancePalette> {
  const ProvenancePalette({
    required this.onDevice,
    required this.estimate,
    required this.external,
  });

  static const dark = ProvenancePalette(
    onDevice: Color(0xFFF6C915),
    estimate: Color(0xFFC9CABB),
    external: Color(0xFF8DB8E6),
  );
  static const light = ProvenancePalette(
    onDevice: Color(0xFF6B5300),
    estimate: Color(0xFF4B5145),
    external: Color(0xFF1D5A96),
  );

  final Color onDevice;
  final Color estimate;
  final Color external;

  Color of(ProvenanceTier t) => switch (t) {
    ProvenanceTier.onDeviceHardware => onDevice,
    ProvenanceTier.platformProxy => estimate,
    ProvenanceTier.externalApi => external,
  };

  @override
  ProvenancePalette copyWith({
    Color? onDevice,
    Color? estimate,
    Color? external,
  }) => ProvenancePalette(
    onDevice: onDevice ?? this.onDevice,
    estimate: estimate ?? this.estimate,
    external: external ?? this.external,
  );

  @override
  ProvenancePalette lerp(ProvenancePalette? other, double t) => other == null
      ? this
      : ProvenancePalette(
          onDevice: Color.lerp(onDevice, other.onDevice, t)!,
          estimate: Color.lerp(estimate, other.estimate, t)!,
          external: Color.lerp(external, other.external, t)!,
        );
}

extension ProvenanceColors on BuildContext {
  Color provenanceColor(ProvenanceTier t) {
    final theme = Theme.of(this);
    final palette =
        theme.extension<ProvenancePalette>() ??
        (theme.brightness == Brightness.dark
            ? ProvenancePalette.dark
            : ProvenancePalette.light);
    return palette.of(t);
  }
}

ThemeData buildDarkTheme() => _build(
  const ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFF6C915),
    onPrimary: Color(0xFF1A1700),
    primaryContainer: Color(0xFF3B3308),
    onPrimaryContainer: Color(0xFFFFE98A),
    secondary: Color(0xFFC9CABB),
    onSecondary: Color(0xFF1B1C18),
    secondaryContainer: Color(0xFF33352C),
    onSecondaryContainer: Color(0xFFF1F0E6),
    tertiary: Color(0xFF8DB8E6),
    onTertiary: Color(0xFF0B2238),
    error: Color(0xFFFF7A66),
    onError: Color(0xFF330700),
    errorContainer: Color(0xFF54190F),
    onErrorContainer: Color(0xFFFFDAD3),
    surface: Color(0xFF141512),
    onSurface: Color(0xFFF1F0E6),
    onSurfaceVariant: Color(0xFFABAC9E),
    surfaceContainerLowest: Color(0xFF0D0E0B),
    surfaceContainerLow: Color(0xFF1B1D18),
    surfaceContainer: Color(0xFF20221C),
    surfaceContainerHigh: Color(0xFF282A23),
    surfaceContainerHighest: Color(0xFF33352C),
    outline: Color(0xFF7E8072),
    outlineVariant: Color(0xFF34372D),
    inverseSurface: Color(0xFFF1F0E6),
    onInverseSurface: Color(0xFF1B1D18),
    inversePrimary: Color(0xFF6F5600),
    surfaceTint: Colors.transparent,
  ),
  ProvenancePalette.dark,
);

ThemeData buildLightTheme() => _build(
  const ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF1B1E16),
    onPrimary: Color(0xFFF9D84A),
    primaryContainer: Color(0xFFF6D94F),
    onPrimaryContainer: Color(0xFF1B1E16),
    secondary: Color(0xFF4B5145),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFD8E0CA),
    onSecondaryContainer: Color(0xFF1B1E16),
    tertiary: Color(0xFF1D5A96),
    onTertiary: Color(0xFFFFFFFF),
    error: Color(0xFFB0230F),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFF8D8D0),
    onErrorContainer: Color(0xFF571004),
    surface: Color(0xFFE9EEDD),
    onSurface: Color(0xFF1B1E16),
    onSurfaceVariant: Color(0xFF4D5446),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF4F7EC),
    surfaceContainer: Color(0xFFF0F4E6),
    surfaceContainerHigh: Color(0xFFDEE5CF),
    surfaceContainerHighest: Color(0xFFD3DCC1),
    outline: Color(0xFF6B7361),
    outlineVariant: Color(0xFFBFCAAC),
    inverseSurface: Color(0xFF2A2D24),
    onInverseSurface: Color(0xFFF1F4E8),
    inversePrimary: Color(0xFFF6C915),
    surfaceTint: Colors.transparent,
  ),
  ProvenancePalette.light,
);

ThemeData _build(ColorScheme scheme, ProvenancePalette palette) {
  final base = ThemeData(colorScheme: scheme);
  final text = _instrumentText(base.textTheme);
  Color tab(Set<WidgetState> s) => s.contains(WidgetState.selected)
      ? scheme.primary
      : scheme.onSurfaceVariant;
  const minSize = WidgetStatePropertyAll(Size(48, 48));
  const shape = WidgetStatePropertyAll<OutlinedBorder>(
    RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(3))),
  );
  const buttonStyle = ButtonStyle(minimumSize: minSize, shape: shape);
  return base.copyWith(
    extensions: [palette],
    scaffoldBackgroundColor: scheme.surface,
    textTheme: text,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    appBarTheme: AppBarThemeData(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(
        color: scheme.onSurface,
        fontSize: 26,
        fontWeight: FontWeight.w700,
      ),
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLow,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(3)),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      space: 1,
      thickness: 1,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      height: 68,
      indicatorColor: Colors.transparent,
      elevation: 0,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: tab(s)),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => text.labelMedium?.copyWith(
          color: tab(s),
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w400,
        ),
      ),
    ),
    filledButtonTheme: const FilledButtonThemeData(style: buttonStyle),
    outlinedButtonTheme: const OutlinedButtonThemeData(style: buttonStyle),
    textButtonTheme: const TextButtonThemeData(style: buttonStyle),
    segmentedButtonTheme: const SegmentedButtonThemeData(style: buttonStyle),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainer,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(4)),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

/// Condensed figures and headings, so that long numbers stay large. Digits
/// have equal widths, so values do not jump while they change.
TextTheme _instrumentText(TextTheme t) {
  TextStyle? figures(TextStyle? s, [FontWeight? weight]) => s?.copyWith(
    fontFamily: 'RobotoCondensed',
    fontWeight: weight,
    letterSpacing: 0,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  TextStyle? body(TextStyle? s) =>
      s?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
  const bold = FontWeight.w700;
  return TextTheme(
    displayLarge: figures(t.displayLarge),
    displayMedium: figures(t.displayMedium),
    displaySmall: figures(t.displaySmall),
    headlineLarge: figures(t.headlineLarge),
    headlineMedium: figures(t.headlineMedium),
    headlineSmall: figures(t.headlineSmall),
    titleLarge: figures(t.titleLarge, bold),
    titleMedium: figures(t.titleMedium, bold)?.copyWith(fontSize: 20),
    titleSmall: figures(t.titleSmall, bold)?.copyWith(fontSize: 16),
    bodyLarge: body(t.bodyLarge),
    bodyMedium: body(t.bodyMedium),
    bodySmall: body(t.bodySmall),
    labelLarge: figures(t.labelLarge, bold)?.copyWith(fontSize: 16),
    labelMedium: figures(t.labelMedium)?.copyWith(fontSize: 13),
    labelSmall: figures(t.labelSmall)?.copyWith(fontSize: 12),
  );
}
