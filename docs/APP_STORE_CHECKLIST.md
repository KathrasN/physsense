# App Store release checklist

Nothing here is ticked because the iOS app has only been built on GitHub's servers, unsigned, and never run on an iPhone. Tick an item only after checking it on the build you will submit. Store rules change, so confirm them in App Store Connect.

## 1. Required before release

- [ ] Check that [PRIVACY_POLICY.md](PRIVACY_POLICY.md) is still true. After any change, run `python3 tool/build_server.py` and deploy `server/worker.js` again.
- [ ] Set `STATION_SERVER` in `release.json`. The policy is then at `<server>/privacy`, and the app links to it from Settings and from Limits and privacy. Enter that address in the store's console too.
- [ ] On an iPhone, check that the app's own permission dialogs offer only "Continue", which leads to the system prompt (guideline 5.1.1(iv)). Android also shows "Not now".
- [ ] Deploy the station server ([server/README.md](../server/README.md)) and check that the app shows a station through it. The key must never be in the app.
- [ ] Logs are turned off for the station server in Cloudflare.
- [ ] Check that the app stays within [Open-Meteo's terms](https://open-meteo.com/en/terms). The free service is non-commercial and limited to 10,000 calls a day; each refresh makes two calls. Ads, subscriptions or other commercial use need a paid plan.
- [ ] Meet [Open-Meteo's attribution rules](https://open-meteo.com/en/licence), which ask for a link next to the data. The app has a button that opens Open-Meteo's site; the licence address is plain text.

## 2. Release build

- [ ] Xcode 26 or later with the iOS 26 SDK or later, which App Store Connect has required since 28 April 2026. Check [Apple's upcoming requirements](https://developer.apple.com/news/upcoming-requirements/) for later changes.
- [ ] Development team and distribution signing set up in Xcode. The project has no team set.
- [ ] Bundle ID `com.physsense.physSense` registered.
- [ ] Build number in `pubspec.yaml` increased for each upload.
- [ ] Clean build made from the project folder with both variables set:

  ```bash
  flutter clean
  rm -rf ~/Library/Developer/Xcode/DerivedData
  export PERMISSION_NOTIFICATIONS=0
  export BYPASS_PERMISSION_LOCATION_ALWAYS=1
  flutter build ipa --release
  ```

  The second command deletes the build cache of every Xcode project on the Mac. It is needed because Swift Package Manager caches the values of these variables.

What the variables do:

| Variable | Read by | Effect |
|---|---|---|
| `PERMISSION_NOTIFICATIONS=0` | `permission_handler_apple` | Leaves out its notification code, which is included by default. The app sends no notifications |
| `BYPASS_PERMISSION_LOCATION_ALWAYS=1` | `geolocator_apple` | Leaves out its call to `requestAlwaysAuthorization`. With that call present, Apple may reject the upload (ITMS-90683) because `Info.plist` has no "always" location text |

**Building from the Xcode app.** `permission_handler_apple` decides which permissions to include by reading `Info.plist`, which it finds only when the build starts in the project folder. In a build started from the Xcode app it includes none, and every request it handles is denied. If you must build there, set the values for your login session, clear DerivedData and restart Xcode:

```bash
launchctl setenv PERMISSION_HANDLER_INFO_PLIST "<project>/ios/Runner/Info.plist"
launchctl setenv PERMISSION_NOTIFICATIONS 0
launchctl setenv BYPASS_PERMISSION_LOCATION_ALWAYS 1
```

- [ ] In the release build, location, microphone, motion and camera prompts all appear when requested.
- [ ] The release binary does not contain the "always" request. This should print nothing:

  ```bash
  find build/ios -path '*Release-iphoneos/Runner.app/*' -type f -exec grep -l requestAlwaysAuthorization {} +
  ```

## 3. Permissions and Info.plist

- [ ] These four texts are present and accurate: `NSLocationWhenInUseUsageDescription`, `NSMicrophoneUsageDescription`, `NSMotionUsageDescription`, `NSCameraUsageDescription`.
- [ ] These are absent: `NSLocationAlwaysAndWhenInUseUsageDescription`, `NSLocationAlwaysUsageDescription`, `NSUserTrackingUsageDescription`, `UIBackgroundModes`.
- [ ] No system prompt appears at launch.
- [ ] Refusing any permission leaves the rest of the app working.
- [ ] `ITSAppUsesNonExemptEncryption` is `false`. The app uses only the standard HTTPS provided by its platform and libraries; confirm that this answer still holds.

## 4. Private APIs (guideline 2.5.1)

The app's own code uses AVFoundation, CoreMotion and `ProcessInfo.thermalState`. It reports light, battery temperature and signal strength as unavailable on iOS instead of using private APIs.

- [ ] Validating the archive in Xcode or Transporter reports no private API use.

## 5. Privacy answers

`ios/Runner/PrivacyInfo.xcprivacy` declares coarse location (not linked, not used for tracking, for app functionality) and `UserDefaults` access with reason `CA92.1`. The App Store Connect answers must match:

| Data type | Collected | Notes |
|---|---|---|
| Coarse location | Yes | Not linked to identity, not used for tracking, for app functionality |
| Precise location | No | Apple draws the line at three decimals; the app sends two |
| Audio, photos and video, fitness, identifiers, usage, diagnostics | No | Processed on the phone or not used |

Coarse location counts as collected because Open-Meteo's logs may hold coordinates for up to 90 days. Google draws the line differently, so the Play answers are not the same.

- [ ] App Privacy answers entered as above.
- [ ] The Xcode privacy report for the archive shows nothing unexpected from plugins.

## 6. Notes for App Review

Suggested text:

> PhysSense shows readings from the phone's sensors for education. All sensors, the microphone, the camera and location are used only while the app is on screen; there are no background modes.
>
> Motion permission is needed for the barometer and step cadence. The microphone is used to show sound level and spectrum; audio is analysed in memory and never saved or sent. The camera is optional: turn on Settings > Light > "Estimate light with the camera". It reads exposure settings only and saves no images.
>
> With location permission, coordinates rounded to two decimals are sent to Open-Meteo, and rounded to one decimal to our server, which asks OpenAQ, to get outdoor weather and air quality.
>
> Please review on an iPhone, because the simulator has no barometer or motion sensors. No account is needed.

- [ ] Review notes and contact details entered.

## 7. Claims (guideline 1.4.1)

- [ ] The first-run notice appears, and "Limits and privacy" opens from Settings.
- [ ] No medical, hearing-safety, workplace-noise, navigation or certified-accuracy claims in the listing or screenshots.
- [ ] The listing says that air quality and weather come from Open-Meteo and OpenAQ and are not measured by the phone.
- [ ] The listing does not promise light sensor, battery temperature or signal readings on iPhone.

## 8. Tests

- [ ] `flutter analyze` and `flutter test` pass on the release commit.
- [ ] CI builds the iOS app.
- [ ] The `RunnerTests` tests pass in Xcode.
- [ ] On at least one real iPhone running a release build:
  - [ ] Pressure and steps start after motion permission is given.
  - [ ] A phone at rest, face up, reads about +9.81 m/s² on z, and tilt near 0°.
  - [ ] Heading agrees with a compass outdoors.
  - [ ] Sound level is compared with a meter.
  - [ ] The microphone recovers after a phone call, and after headphones are connected and removed.
  - [ ] The microphone and camera indicators go away when those features stop or the app goes to the background.
  - [ ] Outdoor data loads, and a refresh in aeroplane mode shows earlier values as out of date.
  - [ ] CSV and JSON export open the share sheet, and the files open correctly.
- [ ] Layout and the share sheet checked on an iPad, or iPad support removed. The project currently targets both.
