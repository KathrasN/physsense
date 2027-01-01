# PhysSense

**Turn a phone into a set of physics instruments.** PhysSense shows live readings from the phone's own sensors: tilt, heading, acceleration, sound level and spectrum, light, magnetic field, air pressure and more. It adds local weather and air quality from online services, and labels every value with its source.

[**Try it in your browser**](https://kathrasn.github.io/physsense/) · [**Download for Android**](https://github.com/KathrasN/physsense/releases/latest) · [Architecture](docs/ARCHITECTURE.md) · [Accuracy limits](docs/SENSOR_ACCURACY_LIMITS.md) · [Report a problem](https://github.com/KathrasN/physsense/issues/new/choose)

[![CI](https://github.com/KathrasN/physsense/actions/workflows/ci.yml/badge.svg)](https://github.com/KathrasN/physsense/actions/workflows/ci.yml)

<img src="docs/media/demo.gif" width="320" alt="The dashboard with a spirit level and compass, then the sound level meter">

*The web version, running on simulated motion and a test tone.*

## How it works

- **Sound level.** A, C and Z weighting filters follow the IEC 61672-1 curves, and an FFT finds the dominant frequency. See [acoustic_dsp.dart](lib/core/physics/acoustic_dsp.dart).
- **Accelerometer calibration.** Resting the phone on its six sides gives points on an ellipsoid. A least-squares fit turns it into a sphere of radius *g*, which removes offset and scale errors. See [accelerometer_calibration.dart](lib/core/physics/accelerometer_calibration.dart).
- **Altitude.** Barometer and satellite altitudes are combined, each weighted by how certain it is. See [barometric_math.dart](lib/core/physics/barometric_math.dart).
- **Air quality.** The nearest OpenAQ station is used if there is one, otherwise a model. The app shows the US index and the local scale. A small [Cloudflare Worker](server) keeps the API key out of the app.
- **Native code.** Kotlin and Swift read the sensors and stream them to Dart. The physics is plain Dart with no Flutter imports, so it can be tested without a phone.

It is an educational tool, not a certified instrument. Do not use it for medical, safety, navigation or legal purposes.

## Download

**Android 7.0 or later:** get the APK from [Releases](https://github.com/KathrasN/physsense/releases/latest) and open it on the phone. Android asks you to allow installs from your browser or file manager first. The app is not on Google Play, so the phone may warn that it does not know the developer.

**iPhone or computer:** open the [web version](https://kathrasn.github.io/physsense/). It has fewer readings, because browsers do not share every sensor. There is no iPhone app to download.

## Status

- The Dart code passes static analysis, and its unit and widget tests pass. They use simulated sensor data.
- Android: builds, and runs on one phone (OPPO CPH2639, Android 16, no barometer). Light, motion,
  magnetic field, heading, satellite altitude, sound level, battery temperature, heat state, Wi-Fi and
  mobile signal, and the outdoor data all gave live values there. CSV export
  opened the share sheet, and the microphone was released when the app left the screen. Not yet confirmed on a phone:
  the barometer and step cadence while walking.
- The iOS app builds on GitHub's servers and passes its tests in the iPhone Simulator. It has never run on an iPhone.
- No reading has been compared with a reference instrument.

## What it measures

| Quantity | Android | iOS |
|---|---|---|
| Air pressure | Barometer, if fitted | Barometer, if fitted; needs motion permission |
| Altitude | Barometer and satellite altitude, combined. Before Android 14, satellite height only if there is no barometer reading | Barometer and satellite altitude, combined |
| Sound level, dominant frequency, spectrum | Microphone, with permission | Microphone, with permission |
| Light | Light sensor, if fitted | Not offered by iOS. Optional rough estimate from camera exposure, with permission |
| Acceleration, vibration, tilt | Accelerometer | Accelerometer |
| Rotation rate | Gyroscope, if fitted. If the phone only simulates one, it is labelled a phone estimate | Gyroscope |
| Magnetic field, heading | Magnetometer, if fitted. True north with location permission | Magnetometer |
| Step cadence | Step counter; needs activity permission on Android 10 and later | Pedometer; needs motion permission |
| Phone heat state | Android 10 and later | Yes, four levels |
| Battery temperature | Yes | Not offered by iOS |
| Wi-Fi signal | Yes, when connected | Not offered by iOS |
| Mobile signal | Yes, with a SIM and coverage; Android 9 and earlier also need precise location permission | Not offered by iOS |
| Outdoor temperature, humidity, UV index | Open-Meteo, with location permission | Same |
| Air quality on the international (US) and local scale, PM2.5, PM10 | OpenAQ station or Open-Meteo model, with location permission | Same |

The Sensors tab shows what the current phone offers, and why anything is missing.

## Accuracy and calibration

Plus/minus figures in the app are rules of thumb built into the code, not results of measuring your phone. See [docs/SENSOR_ACCURACY_LIMITS.md](docs/SENSOR_ACCURACY_LIMITS.md) for the reasons behind them.

**Quick setup.** On first launch the app shows which sensors the device shares, then offers to use your location for altitude and outdoor data, and to calibrate the accelerometer, compass and microphone. Every step can be skipped, and Settings can run the setup again.

**Sound.** The app converts the digital level to dB SPL with a nominal sensitivity for the capture path in use, plus your trim:

`dB SPL = weighted dBFS + nominal sensitivity + trim`

The trim starts at 0, which means uncalibrated; the app then shows ±10 dB. To calibrate, play steady noise at about 60 to 80 dB, hold a better device next to the phone, and enter its reading in Settings. With a sound level meter the app then shows ±3 dB. With an iPhone running the free NIOSH Sound Level Meter app, or an Apple Watch, it shows ±5 dB. A, C and Z weighting are available.

**Acceleration, tilt and heading.** The accelerometer calibration in Settings removes the sensor's constant error. It takes about a minute: hold the phone still on each of its six sides. The app asks you to repeat it if the sensor drifts.

**Altitude.** Pressure becomes altitude only with a sea-level reference pressure (QNH). The app takes it from Open-Meteo, from a value you type, or from a known altitude that you enter. With none of these it assumes 1013.25 hPa and warns that the result can be off by 100 m or more.

**Light on iOS.** The camera estimate assumes an average scene. A white wall reads several times too high and a dark surface several times too low.

## Speed

Motion sensors are read at up to 200 Hz on Android and 100 Hz on iOS, sound about 23 times a second on Android, and radio signal and location once a second. Many phones have slower sensors than that. The screen shows new readings 20 times a second, and the dials move smoothly in between.

## Recording

A recording takes each quantity at most five times a second and holds up to 250,000 samples in memory. It ends when the app goes to the background and is lost when the app closes, unless you export it as CSV or JSON through the share sheet. Recordings contain readings only, never audio or coordinates.

## Layout

```
lib/core/models      plain data, always in metric units
lib/core/physics     formulas and signal processing, no Flutter imports
lib/core/services    sensors, location, permissions, Open-Meteo, storage, export
lib/core/controller  turns samples into readings for the UI
lib/ui               screens and widgets
server               the station server, which also hosts the privacy policy
tool                 build scripts
android/app/src/main/kotlin   Android sensor code
ios/Runner                    iOS sensor code
assets/fonts         Roboto Condensed, Apache License 2.0
test                 unit, widget and integration tests
```

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) describes the native channel protocol and conventions.

## Develop

Use Flutter 3.50.1 (Dart 3.14), the version CI is pinned to.

```bash
flutter pub get
dart format lib test
flutter analyze
flutter test
flutter run
```

### Station server

Station readings come from OpenAQ through a small server, because OpenAQ does not allow its key to be shared and anything inside an app can be read. [server/README.md](server/README.md) explains how to set it up for free. Put its address in `release.json`:

```json
{"STATION_SERVER": "https://physsense.<your name>.workers.dev"}
```

Then add `--dart-define-from-file=release.json` to `flutter run` or `flutter build`. Without it the app works with modelled air quality only.

To make an Android app for other people, run `tool/build_android.sh apk` or `tool/build_android.sh appbundle`. It keeps the Mac's user name out of the app and checks that no key is inside.

### Android

Runs on Android 7.0 (API 24) and later. Building needs:

- JDK 17. If Flutter picks another one, run `flutter config --jdk-dir=<path>`.
- The Android SDK with platform 37 (`platforms;android-37.0`). `permission_handler_android` requires it. The app still targets API 36, Flutter's default.
- An NDK and CMake, because a dependency (`jni`) has native code. Gradle normally downloads them once the licences are accepted.

```bash
flutter doctor --android-licenses
flutter build apk --debug
```

Release builds are signed with the key described by `android/key.properties`. Make one with `tool/make_signing_key.sh`. Without that file they use the debug key, which Google Play rejects. See the [Play Store checklist](docs/PLAY_STORE_CHECKLIST.md).

### Web

```bash
tool/build_web.sh
```

puts a website in `build/web`. For a site in a subfolder, give its path: `tool/build_web.sh /physsense/`. Browsers share motion, location and the microphone only with `https` pages and `localhost`.

It shows sound, motion, tilt, heading, altitude and outdoor conditions. Browsers do not share air pressure, light, magnetic field, steps, heat, battery temperature or signal strength, and the app says so. The browser code is in `lib/platform/web`. Station data needs the current `server/worker.js` on the server, because browsers refuse answers from servers that do not allow them.

### iOS

Runs on iOS 15 and later. Building needs a Mac with the full Xcode; the Command Line Tools are not enough. Plugins come through Swift Package Manager, so there is no Podfile.

```bash
PERMISSION_NOTIFICATIONS=0 BYPASS_PERMISSION_LOCATION_ALWAYS=1 flutter build ios
```

The two variables leave out plugin code that the app does not use. Start builds with `flutter` from the project folder. In builds started from the Xcode app, `permission_handler` cannot find `Info.plist` and leaves out every permission. The [App Store checklist](docs/APP_STORE_CHECKLIST.md) has the details and a workaround.

## Privacy

- Sensors, microphone, camera and location are used only while the app is open on screen.
- Sound is analysed in memory. It is never saved or sent.
- With location permission, the app sends coordinates rounded to two decimals (about 1 km) to Open-Meteo, and to one decimal (about 11 km) to the project's server, which asks OpenAQ. Both see your IP address, like any server.
- There are no accounts, ads or analytics.

See the [privacy policy](docs/PRIVACY_POLICY.md).

## Data attribution

[Weather and air quality data by Open-Meteo.com](https://open-meteo.com/), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The app may convert units and round values. The air quality data comes from CAMS, the Copernicus Atmosphere Monitoring Service (CAMS ENSEMBLE for Europe).

Station data comes through [OpenAQ](https://openaq.org/). The app names the original provider next to it.

Open-Meteo's free service is for [non-commercial use](https://open-meteo.com/en/terms) and has call limits. A version with ads, subscriptions or another commercial purpose needs a paid plan.

## Licence

[MIT](LICENSE)
