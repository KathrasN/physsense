# Google Play release checklist

The Android app runs on one phone (Android 16), but nothing here is ticked because no store build exists yet. Tick an item only after checking it on the build you will submit. Store rules change, so confirm them in Play Console.

## 1. Required before release

- [ ] Check that [PRIVACY_POLICY.md](PRIVACY_POLICY.md) is still true. After any change, run `python3 tool/build_server.py` and deploy `server/worker.js` again.
- [ ] Set `STATION_SERVER` in `release.json`. The policy is then at `<server>/privacy`, and the app links to it from Settings and from Limits and privacy. Enter that address in the store's console too.
- [ ] Deploy the station server ([server/README.md](../server/README.md)) and check that the app shows a station through it. The key must never be in the app.
- [ ] Logs are turned off for the station server in Cloudflare.
- [ ] Check that the app stays within [Open-Meteo's terms](https://open-meteo.com/en/terms). The free service is non-commercial and limited to 10,000 calls a day; each refresh makes two calls. Ads, subscriptions or other commercial use need a paid plan.
- [ ] Meet [Open-Meteo's attribution rules](https://open-meteo.com/en/licence), which ask for a link next to the data. The app has a button that opens Open-Meteo's site; the licence address is plain text.

## 2. Signing

Without `android/key.properties`, release builds use the debug key and Play rejects them.

- [ ] Run `tool/make_signing_key.sh` once. It makes the key in your home folder and `android/key.properties` with its password. Keep a backup of both elsewhere.
- [ ] Confirm that neither file is tracked by git.
- [ ] Enrol in Play App Signing.
- [ ] Increase the build number in `pubspec.yaml` for each upload.
- [ ] Build with `tool/build_android.sh appbundle`, which also keeps this Mac's user name out of the app, then confirm the certificate is not the debug one:

  ```bash
  keytool -printcert -jarfile build/release/app-release.aab
  ```

## 3. Permissions

The source manifest declares `INTERNET`, `ACCESS_COARSE_LOCATION`, `ACCESS_FINE_LOCATION`, `RECORD_AUDIO`, `ACCESS_WIFI_STATE` and `ACTIVITY_RECOGNITION`. Check the merged manifest of the release build (Android Studio, or `apkanalyzer manifest print` on a release APK):

- [ ] No permissions beyond those six, apart from any app-private one added by AndroidX.
- [ ] In particular, none of these: `ACCESS_BACKGROUND_LOCATION`, `FOREGROUND_SERVICE*`, `CAMERA`, `READ_PHONE_STATE`, `HIGH_SAMPLING_RATE_SENSORS`, `AD_ID`, storage or media permissions.
- [ ] `geolocator` declares a location foreground service, `GeolocatorLocationService`. The app never starts it and removes its permissions. If Play Console asks for a foreground service declaration, remove the service from the merged manifest.
- [ ] `usesCleartextTraffic` and `allowBackup` are `false`.
- [ ] `targetSdk` is 36 or higher, which Play has required for new apps and updates since 31 August 2026. The project uses Flutter's default, 36.
- [ ] Native libraries support 16 KB memory pages.

## 4. Disclosure and consent

The app shows its own dialog before each system prompt, with "Not now" and "Continue". Check on a phone:

- [ ] No system prompt appears without that dialog first, and none at launch.
- [ ] The location dialog says that rounded coordinates go to Open-Meteo and to our server, why, and that location is used only while the app is open.
- [ ] After "Not now" or a refusal, the rest of the app works and does not ask again by itself.
- [ ] After a permanent refusal, the app offers to open Settings.
- [ ] Outdoor data works with approximate location only.

## 5. Data safety form

Suggested answers, based on the code. Confirm them against [Google's definitions](https://support.google.com/googleplay/android-developer/answer/10787469).

| Question | Answer | Reason |
|---|---|---|
| Does the app collect or share user data? | Yes | Coordinates are sent to Open-Meteo, and a coarser area to our server |
| Is data encrypted in transit? | Yes | HTTPS only |
| Can users ask for deletion? | No | The publisher's server stores nothing about users. Open-Meteo deletes its logs after 90 days |
| Can users create an account? | No | |

| Data type | Collected | Notes |
|---|---|---|
| Approximate location | Yes | |
| Precise location | Yes | See below |
| Voice or sound recordings | No | Analysed on the phone, never sent |
| Fitness info (steps) | No | Never sent |
| Photos and videos | No | The Android app does not use the camera |
| App activity, diagnostics, device identifiers | No | No analytics, crash reporting or advertising SDK |

For both location types:

- **Precise or approximate.** Google calls a location precise when the area is smaller than 3 km². Coordinates rounded to two decimals describe a cell of about 1.2 km² at the equator, and less further away. Declare precise location even though the app rounds.
- **Processed ephemerally: No.** Open-Meteo's logs may hold coordinates for up to 90 days.
- **Required or optional: Optional.** The app works without location.
- **Purpose: App functionality.**
- **Shared.** Open-Meteo is a third party, and our server passes the area to OpenAQ. Google exempts transfers made after a prominent disclosure and consent. Decide whether the app's dialog meets that standard; if unsure, answer Yes.

- [ ] Data safety form completed and checked against the network traffic of the release build.

## 6. Other declarations

- [ ] Advertising ID: not used.
- [ ] Ads: none.
- [ ] Health apps declaration completed. The app reads step cadence and makes no health claims.
- [ ] Content rating and target audience completed.

## 7. Store listing

- [ ] No medical, hearing-safety, workplace-noise, navigation or certified-accuracy claims in text or screenshots.
- [ ] The listing says that air quality and weather come from Open-Meteo and OpenAQ and are not measured by the phone.
- [ ] The listing says that some sensors are missing on some phones.
- [ ] Screenshots come from the real app on a real phone.

## 8. Tests

- [ ] `flutter analyze` and `flutter test` pass on the release commit.
- [ ] CI builds the Android app.
- [ ] On at least one real phone running a release build:
  - [ ] Every sensor listed as available gives plausible values.
  - [ ] A phone at rest, face up, reads about +9.81 m/s² on z, and tilt near 0°.
  - [ ] Heading agrees with a compass outdoors.
  - [ ] Sound level is compared with a meter, and the capture path shown is noted.
  - [ ] The microphone indicator goes away when the microphone is stopped, the tab changes or the app goes to the background.
  - [ ] Turning off microphone or location access in Quick Settings does not crash the app.
  - [ ] Outdoor data loads, and a refresh in aeroplane mode shows earlier values as out of date.
  - [ ] CSV and JSON export open the share sheet, and the files open correctly.
- [ ] Tested on Android 9 or earlier and on Android 10 or later, because heat state, steps and mobile signal work differently.
