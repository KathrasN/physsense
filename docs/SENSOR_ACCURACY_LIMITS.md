# Sensor accuracy and limits

Phone sensors are built for screen rotation, calls and brightness control, not for measurement. This page explains what limits each reading.

PhysSense has not been compared with reference instruments. Unless a source is named, the figures here are typical values or calculations, not measurements of your phone. The plus/minus values in the app are fixed rules of thumb.

PhysSense is not a medical device, noise dosimeter, altimeter, navigation aid or safety instrument.

## Summary

| Reading | Main limit | Shown in the app |
|---|---|---|
| Air pressure | Fixed offset of about 1 hPa | ±1 hPa |
| Altitude | Sea-level pressure changes with the weather, about 8.3 m per hPa | ±8 m with fresh online QNH, ±25 m if it is over an hour old, ±10 m with manual QNH, ±100 m with none |
| Sound level | Microphone sensitivity is unknown until calibrated | ±10 dB; ±5 dB matched to an iPhone or Apple Watch; ±3 dB matched to a sound level meter |
| Dominant frequency | FFT bin width | ± half a bin, about 6 Hz |
| Light (Android) | Angle and screen glass | No figure |
| Light (iOS camera) | Depends on how reflective the scene is | ±50 %, which can be too optimistic |
| Acceleration | Uncorrected fixed offset per axis | ±0.8 m/s² |
| Tilt | Only valid when not accelerating; accelerometer offset | ±4° |
| Heading | Nearby metal and magnets | ±10°, or ±45° when the field strength looks wrong |
| Outdoor data | Regional model, not a measurement | No figure |

With satellite altitude included on iOS, the altitude figure is the combined uncertainty and is smaller than the barometer's alone.

## Air pressure and altitude

### Pressure

The barometer measures pressure at the phone. It follows small changes well, often to a few hundredths of a hPa, so it can detect a single flight of stairs. The absolute value is commonly about 1 hPa off. Wind, doors, ventilation and heat from the phone add short-term errors.

### From pressure to altitude

The app uses the International Standard Atmosphere formula, valid to 11 km:

`h = 44330.8 m × (1 − (P / QNH)^(1 / 5.2559))`

QNH is the sea-level pressure. Near sea level, 1 hPa is about 8.3 m.

- **Weather.** With an assumed QNH of 1013.25 hPa, a real value of 980 hPa puts the altitude about 280 m too high, and 1035 hPa puts it about 180 m too low.
- **Time.** Pressure drifts as weather passes, so any QNH goes out of date within hours.
- **Temperature.** The formula assumes a standard temperature profile. Height above the reference level is misjudged by about 1 % for every 3 °C that the air differs from it.

QNH can come from Open-Meteo, from a value you type, or from a known altitude. Calibrating to a known altitude also cancels the sensor's own offset at that moment.

### Satellite altitude

Vertical satellite error is usually 1.5 to 3 times the horizontal error, often 10 to 30 m outdoors and worse indoors.

There are also two definitions of height. Height above the WGS84 ellipsoid (`h`) and height above mean sea level (`H`) differ by the geoid height `N`: `H = h − N`. `N` ranges from about −106 m south of India to about +85 m near New Guinea.

- **iOS** reports height above mean sea level. The app combines it with the barometric altitude, weighting each by its uncertainty.
- **Android 14 and later** can convert to height above mean sea level with a geoid model. The app does that, combines the result with the barometer, and shows the vertical accuracy that the phone reports.
- **Older Android** gives height above the ellipsoid. The app does not combine that with the barometer, and shows it only when there is no barometer reading, with an uncertainty of more than 100 m.

The app averages the heights of the last 15 seconds. That steadies the value, but does not remove an error that all of them share.

## Sound

### From digital level to dB SPL

The app computes the RMS level of the samples relative to full scale (dBFS). A full-scale sine wave is −3.01 dBFS in this convention. Then:

`dB SPL = weighted dBFS + nominal sensitivity + trim`

The nominal sensitivity is the sound pressure level that would read 0 dBFS. It depends on the capture path:

| Capture path | Nominal sensitivity | Basis |
|---|---|---|
| Android `UNPROCESSED` | 129.99 dB | Android compatibility requirement: 94 dB SPL at 1 kHz gives RMS 520 in 16-bit samples |
| Android `VOICE_RECOGNITION` | 112.35 dB | Android compatibility recommendation: 90 dB SPL at 1 kHz gives RMS 2500 |
| Android `MIC` | 112.35 dB | No published figure; the value above is reused |
| iOS measurement mode | 120 dB | Estimate; Apple publishes no figure |

For example, on the `VOICE_RECOGNITION` path a level of −52.35 dBFS reads as 60 dB SPL. On the `UNPROCESSED` path the same 60 dB SPL sound is about −70 dBFS. A dBFS value alone therefore says nothing about loudness.

Real phones differ from these figures. Uncalibrated readings are commonly 3 to 10 dB off, and can be worse on the `MIC` path or with a case over the microphone.

### Calibration

The trim corrects one fixed offset. It is right for the capture path, position and kind of sound used when you set it. It does not correct frequency response or processing. If the phone later uses another capture path, the trim no longer applies. The app shows the path next to the reading.

A phone cannot find its own microphone error, because it has nothing to compare with. The trim can come from:

- **A sound level meter:** ±3 dB.
- **An iPhone or Apple Watch:** ±5 dB. An iPhone with the free [NIOSH Sound Level Meter app](https://www.cdc.gov/niosh/noise/about/app.html), or the Noise app on an Apple Watch. NIOSH reports its app to be within ±2 dBA of a reference meter in the laboratory. A Defense Department test found the Apple Watch about 3 dB low on pink noise (DTIC AD1165991). The app allows 4 dB for the other device and 3 dB for the comparison, which combine to 5 dB. Both show A-weighted levels, so the app compares in A weighting.
- **Another phone** that was itself matched to a meter: also ±5 dB.

Not used, because they are hardly better than no calibration: the sensitivity Android reports for the microphone, which may be missing and which we found no accuracy figures for; one offset per phone model, since units of the same model differ by several decibels; and the loudness of normal speech, which varies with the speaker, the distance and the room.

### Loud sounds

The digital signal cannot exceed full scale. With the nominal sensitivities above, a sine wave clips at about 109 dB SPL on the `VOICE_RECOGNITION` path, 117 dB on iOS and 127 dB on the `UNPROCESSED` path. Real sound has peaks well above its RMS level, often by 10 to 20 dB, so it clips at correspondingly lower readings. The microphone itself may distort first.

The app marks a reading as clipped when any sample reaches 99 % of full scale. Clipped readings are too low, and clipping adds false harmonics to the spectrum. Overload that happens in the microphone or before digital conversion can stay below that threshold and go unnoticed.

### Response time

The level uses the "fast" time weighting of sound level meters, 125 ms, so it follows speech and moves a lot. Meters set to "slow" (1 s) look steadier. Matching a reference meter in Settings averages over several seconds.

### Quiet sounds

The microphone's own noise sets a floor, typically around 25 to 35 dB(A). Quieter rooms read too high.

### Processing by the phone

The app asks for the least processed path available: `UNPROCESSED`, then `VOICE_RECOGNITION`, then `MIC` on Android, and measurement mode on iOS. Some phones still apply gain control, noise reduction or filtering, especially on `MIC`.

### Spectrum

- Each spectrum covers the latest 4096 samples with a Hann window. At 48 kHz that is 85 ms and a bin width of 11.7 Hz. Two tones closer than a few bins cannot be separated.
- Frequencies are limited to half the sample rate. Phone microphones also lose sensitivity below roughly 100 Hz.
- The dominant frequency is the strongest peak from 20 Hz up, without weighting. In music it may be an overtone rather than the note you hear.
- A tone between two bins can read up to 1.4 dB low in the spectrum. This does not affect the sound level, which comes from the samples directly.

## Light

### Android

The light sensor usually sits behind the display glass, near the top of the phone. Its reading depends on angle, on shadows and sometimes on light from the screen. Steps can be coarse in very dim or very bright light.

### iOS

iOS gives apps no access to the light sensor. If you turn it on, the app estimates light from the exposure the rear camera chose, where `N` is the aperture, `t` the exposure time in seconds and `S` the ISO:

`EV100 = log2(N² / t × 100 / S)`

`lux ≈ 2.5 × 2^EV100`

The camera sees light reflected by the scene, not light falling on the phone. The factor 2.5 corresponds to a scene that reflects about 16 % of the light. In the same light, a white wall (about 85 %) reads roughly 5 times too high and a dark carpet (about 5 %) roughly 3 times too low. The ±50 % shown in the app covers neither case. The estimate also lags while exposure settles, and stops being useful when the camera reaches its exposure limits.

## Heat state and battery temperature

- **Heat state** is a category chosen by the operating system, not a temperature. iOS has four levels: nominal, fair, serious and critical. PhysSense shows them as Normal, Warm, Very hot and Critical. Android 10 and later has seven, and the app shows the highest two as one.
- **Battery temperature** (Android only) comes from the battery's own sensor. In use it is usually several degrees above the air around the phone and changes slowly. iOS does not offer it.

Neither tells you the room temperature.

## Motion

- **Acceleration** includes gravity, so a phone at rest reads about 9.81 m/s². Phones rarely correct the sensor's offset: the test phone (OPPO CPH2639) reads about 10.5 m/s² at rest. Hard impacts can exceed the sensor's range.
- **Accelerometer calibration** in Settings measures the phone at rest on each of its six sides. It then works out the offset and scale of each axis that make all six equal to standard gravity, 9.80665 m/s². Real gravity differs from that by up to 0.3 %. Afterwards the app shows ±0.1 m/s² and ±1° of tilt instead of ±0.8 m/s² and ±4°. The offset drifts with temperature, so repeat it when it matters. If a calibrated phone lies still for five seconds and reads more than 0.3 m/s² away from gravity, the app goes back to the larger figures and asks you to calibrate again.
- **Gyroscope:** the app has no calibration step for it. Android corrects its drift before the app sees the reading.
- **Vibration** is the RMS variation of total acceleration over the last second.
  - At up to 200 samples per second, vibration above roughly 100 Hz is missed (half the sample rate; lower on phones with slower sensors) or appears at a false frequency.
  - Because it uses the total, which gravity dominates, it mostly responds to vertical vibration. Weak horizontal vibration hardly registers.
- **Tilt** assumes gravity is the only acceleration. It is wrong while the phone is speeding up, braking or turning.
- **Rotation rate** shows a small non-zero value even at rest. The app does not add it up into an angle, so it does not drift.

## Magnetic field and heading

The Earth's field is about 25 to 65 µT. Magnetic cases, chargers, speakers, steel furniture, vehicles and reinforced concrete change it easily. Indoor heading errors of 10 to 45° are common.

The app warns when the field strength is outside 25 to 65 µT. A field inside that range can still be distorted. On Android with location allowed, heading is relative to true north, using the World Magnetic Model built into the system. Otherwise it is relative to magnetic north. The app also asks for a figure-of-eight movement when Android rates the magnetometer as poorly calibrated.

## Step cadence

Android supplies a running step count, from which the app works out a rate over the last 10 seconds. iOS supplies the rate directly. Both lag by several seconds, can miss slow steps and can count other movements.

## Signal strength

Android only. Values are rounded and smoothed by the phone. When several mobile radios report at once, the app shows the strongest. Levels of 4G, 5G and older networks are defined differently and are not directly comparable.

## Outdoor data

Phones have no sensors for air quality and cannot isolate air temperature from their own heat. The app gets them online for your current position:

- **Air quality** comes from the nearest official station within 25 km that has reported in the last 6 hours, through [OpenAQ](https://openaq.org/). National networks often reach OpenAQ two to four hours late. Low-cost sensors are not used.
- **Without such a station**, it comes from the CAMS models through [Open-Meteo](https://open-meteo.com/), with cells of about 11 km in Europe and 45 km elsewhere. These can be far off for one city.
- **Weather** always comes from models, with cells of roughly 1 to 11 km, or larger for global models.
- The app rounds your position to about 1 km before asking, and shows the exact position that it used.
- Data is kept for 10 minutes. If an update fails, the app shows the earlier values and marks them as out of date.

These values describe the outdoor air. They do not reflect your room, your street, or smoke from a nearby source.

### Air quality scales

The app shows two indices for the same air. The same number means different things on different scales.

- **International:** the US AQI. No index is official worldwide; this is the one most used to compare countries.
- **Local:** the official scale of the country, chosen from the time zone of your position.

| Scale | Source of the limits | Difference from the official method |
|---|---|---|
| US AQI | 40 CFR 58, appendix G (2024) | With a station: 24-hour particle means instead of NowCast. Without: as calculated by Open-Meteo |
| India AQI | Central Pollution Control Board, as listed by the Indian Economic Service | Leaves out ammonia and lead. The slope above 400 is an assumption |
| China AQI | HJ 633-2026, hourly report | None known |
| Korea CAI | AirKorea | Plain 24-hour particle means instead of weighted ones |
| Canada AQHI | Stieb and others, 2008 | One station instead of a community average |
| UK DAQI | GOV.UK, April 2026 | Hourly instead of 15-minute sulphur dioxide |
| European AQI | As calculated by Open-Meteo | Always modelled, even where a station gives the particle values |

A pollutant that the station does not measure is filled in from the model. Other countries have scales that the app does not support yet; there it shows only the international one.
