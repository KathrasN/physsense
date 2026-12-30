/// Where a value comes from. Always shown to the user next to the value.
enum ProvenanceTier { onDeviceHardware, platformProxy, externalApi }

/// Every quantity the app can show.
enum QuantityKind {
  barometricPressure,
  altitude,
  acousticSpl,
  dominantFrequency,
  ambientLight,
  thermalState,
  batteryTemp,
  acceleration,
  vibration,
  gyroscope,
  tilt,
  magnetometer,
  heading,
  stepCadence,
  wifiRssi,
  cellularDbm,
  airQuality,
  localAirQuality,
  pm25,
  pm10,
  ambientTemp,
  relativeHumidity,
  uvIndex,
}

/// Why a quantity can or cannot be read right now.
///
/// The enum names double as the wire values of the native channel protocol
/// (see docs/ARCHITECTURE.md), so do not rename them.
enum CapabilityStatus {
  available,
  unavailableHardware,
  permissionRequired,
  restrictedByOs,
  offlineOrUnavailable,
}

/// Device thermal severity. Names are channel wire values.
enum ThermalSeverity {
  nominal,
  light,
  moderate,
  severe,
  critical,
  emergency,
  unknown,
}

enum AcousticWeighting { aWeighted, cWeighted, zWeighted }

enum UnitSystem { metric, imperial }

/// One displayable measurement. [value] is always in the canonical metric
/// [unit]; the UI converts for display. [value] is null exactly when nothing
/// valid is known, and [status] then says why.
class QuantityReading {
  const QuantityReading({
    required this.kind,
    required this.value,
    required this.unit,
    required this.provenance,
    required this.status,
    required this.sourceLabel,
    required this.timestamp,
    this.secondaryValues = const {},
    this.confidenceNote,
    this.uncertaintyEstimate,
    this.isClipped = false,
    this.isStale = false,
    this.thermalSeverity,
  });

  final QuantityKind kind;
  final double? value;
  final String unit;
  final ProvenanceTier provenance;
  final CapabilityStatus status;
  final String sourceLabel;
  final DateTime timestamp;
  final Map<String, double> secondaryValues;
  final String? confidenceNote;

  /// Plus/minus, in [unit].
  final double? uncertaintyEstimate;
  final bool isClipped;

  /// True for cached external data served after a failed refresh.
  final bool isStale;
  final ThermalSeverity? thermalSeverity;

  bool get hasValue => value != null || thermalSeverity != null;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'value': value,
    'unit': unit,
    'provenance': provenance.name,
    'status': status.name,
    'source': sourceLabel,
    'timestamp': timestamp.toUtc().toIso8601String(),
    if (secondaryValues.isNotEmpty) 'secondary': secondaryValues,
    if (uncertaintyEstimate != null) 'uncertainty': uncertaintyEstimate,
    if (isClipped) 'clipped': true,
    if (isStale) 'stale': true,
    if (thermalSeverity != null) 'thermalSeverity': thermalSeverity!.name,
  };
}
