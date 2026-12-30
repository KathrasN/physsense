# Architecture

`native sensors -> SensorBridge -> LiveTelemetryController (uses core/physics) -> UI`

- `lib/core/models`: plain data. Values are always canonical metric; only the UI converts.
- `lib/core/physics`: pure Dart functions, no Flutter imports.
- `lib/core/services`: I/O behind interfaces (`sensor_bridge.dart`, `service_interfaces.dart`).
- `lib/core/controller`: `TelemetryController` (interface) and `LiveTelemetryController`.
- `lib/ui`: reads only `TelemetryController`.

The app is foreground only. No sensor, microphone or location use continues in the background.

## Canonical units

| Quantity | Unit | Quantity | Unit |
|---|---|---|---|
| barometricPressure | hPa | altitude | m |
| acousticSpl | dB | dominantFrequency | Hz |
| ambientLight | lx | batteryTemp, ambientTemp | °C |
| acceleration, vibration | m/s² | gyroscope | rad/s |
| tilt, heading | ° | magnetometer | µT |
| stepCadence | steps/min | wifiRssi, cellularDbm | dBm |
| pm25, pm10 | µg/m³ | relativeHumidity | % |
| airQuality | US AQI | localAirQuality | name of the country's scale |
| uvIndex, thermalState | (empty) | | |

`thermalState` has a null `value` and a `thermalSeverity`. Secondary keys: vectors use `x`,`y`,`z`;
tilt uses `pitch`,`roll` (value = angle from flat); altitude uses `barometric`,`gnss`;
acousticSpl uses `dBFS`,`dBA`,`dBC`,`dBZ`.

## Native channel protocol

Prefix: `com.physsense.phys_sense/`. Except for `location`, timestamps are not sent; Dart stamps on receipt.

MethodChannel `methods`: `getCapabilities` returns `Map<String,String>`, `SensorSource` name to
`CapabilityStatus` name. It must not prompt. `getSimulatedSources` (Android only) returns the
`SensorSource` names of sensors the phone calculates in software; the app shows those as phone
estimates.

EventChannels (each payload is a map):

| Channel | Payload | Notes |
|---|---|---|
| `pressure` | `hPa: double` | |
| `accelerometer` | `x,y,z: double` m/s² | includes gravity; flat face up = z +9.81 |
| `gyroscope` | `x,y,z` rad/s | |
| `magnetometer` | `x,y,z` µT, `accuracy: int?` 0..3 | calibrated field; accuracy is Android's own rating |
| `location` | `latitude, longitude: double`, `accuracy, altitude, verticalAccuracy: double?` m, `altitudeIsMsl: bool`, `declination: double` °, `timestamp: int` ms | Android only, about every second; iOS uses geolocator |
| `light` | `lux: double` | Android only |
| `cameraExposure` | `iso, exposureSeconds, aperture: double` | iOS only, opt-in |
| `steps` | `totalSteps: int`, `cadence: double?` steps/min | |
| `thermal` | `severity: String`, `batteryCelsius: double?` | first event sent at once, then on change |
| `radio` | `wifiRssiDbm: double?`, `cellularDbm: double?`, `wifiStatus`, `cellularStatus: String` | about every second |
| `audio` | `samples: Float32List` (mono, 2048 on Android and 4096 on iOS, -1..1), `sampleRate: int`, `source: String`, `nominalSplAtFullScale: double` | |

A source that cannot run sends an error through the event sink whose code is a `CapabilityStatus` name.
It must not throw from (Android) or return an error from (iOS) `onListen`: Dart only logs those.
Hardware starts in `onListen` and is fully released in `onCancel`. Native code never prompts for
permission. Motion streams run at up to 200 Hz on Android and 100 Hz on iOS. The controller notifies the UI at most every 50 ms. Events are delivered on the main thread.

## Sound level convention

dBFS is 20·log10(RMS) with samples in -1..1, so a full-scale sine is -3.01 dBFS.
`dB SPL = weighted dBFS + nominalSplAtFullScale + micTrimDb`.

## Physics API

```dart
// barometric_math.dart
double pressureToAltitude(double pressureHpa, {double qnhHpa = 1013.25});
double altitudeToPressure(double altitudeM, {double qnhHpa = 1013.25});
double qnhFromKnownAltitude(double pressureHpa, double altitudeM);
// Inverse-variance fusion. Null when neither input is usable.
AltitudeFusion? fuseAltitude({double? baroM, double baroSigmaM, double? gnssM, double? gnssSigmaM});
//   AltitudeFusion { double altitudeM; double sigmaM; bool usedBaro; bool usedGnss; }

// acoustic_dsp.dart
class WeightingFilter { WeightingFilter(AcousticWeighting w, int sampleRateHz);
  Float64List process(List<double> samples); void reset(); double gainDbAt(double hz); } // stateful across frames
double rmsDbfs(List<double> samples);          // floor -120
bool isClipped(List<double> samples);          // any |s| >= 0.99
SpectrumResult computeSpectrum(List<double> samples, int sampleRateHz); // Hann, radix-2, interpolated peak

// kinematics_math.dart
double magnitude(double x, double y, double z);
({double pitch, double roll, double inclination})? tiltAngles(double ax, double ay, double az); // null in free fall
double vibrationRms(List<double> magnitudes);  // RMS about the mean
double? magneticHeading({ax, ay, az, mx, my, mz}); // tilt-compensated, 0..360, null if degenerate
bool hasMagneticInterference(double microtesla); // outside 25..65
double exposureValue100({required double iso, required double exposureSeconds, required double aperture});
double illuminanceFromEv100(double ev100);     // 2.5 * 2^EV

// accelerometer_calibration.dart
class AccelerometerCorrection { apply(x, y, z); static AccelerometerCorrection? solve(resting); } // offset and scale
class AccelerometerCalibrator { PhoneSide? add(x, y, z, now); AccelerometerCorrection? solve(); }  // raw samples

// air_quality.dart
double? airQualityIndex(AirQualityScale scale, PollutantMean mean); // mean(pollutant, hours) in µg/m³
AirQualityScale scaleForTimezone(String? timezone);
String airQualityCategory(AirQualityScale scale, double index);
double kilometresBetween(double lat1, double lon1, double lat2, double lon2);

// step_cadence.dart
class StepCadenceEstimator { double? add(int totalSteps, DateTime t); double current(DateTime now); void reset(); }

// unit_converter.dart
({double value, String unit}) convertForDisplay(double value, String canonicalUnit, UnitSystem system);
```
`physics.dart` exports all of these.

- Barometric functions and `exposureValue100` throw `ArgumentError` on non-positive or non-finite
  input. `WeightingFilter` throws below 8000 Hz. Callers validate sensor values first.
- Pitch is positive with the top edge raised, roll positive with the right edge lowered, both ±90°.
- `baroSigmaM` defaults to 8 m. GNSS is ignored when its sigma is missing.
- `dominantFrequencyHz` is null when the peak is below -90 dBFS.
