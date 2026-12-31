# PhysSense privacy policy

**Effective date:** 31 December 2026
**App:** PhysSense (Android `com.physsense.phys_sense`, iOS `com.physsense.physSense`) and its web version
**Published by:** Kathras
**Contact:** restingphilosopher@gmail.com

## Summary

- PhysSense uses sensors, the microphone, the camera and location only while it is open on your screen.
- If you allow location, it sends coordinates rounded to about 1 km to Open-Meteo, and your area (about 11 km) to PhysSense's own server, to look up outdoor conditions. It makes no other network requests unless you open a link.
- Sound is analysed in memory and never saved or sent.
- There are no accounts, ads, analytics or tracking. The server keeps no record of who asked.

## What the app uses

The app explains each permission before the system asks for it. You can refuse any of them; only the features that need it stop working.

### Location

Once you allow location, the app follows your position for as long as it is open on your screen, and stops when you leave it. It uses the position in three ways:

1. **Outdoor conditions.** Latitude and longitude are rounded to two decimals, about 1 km, and sent to Open-Meteo. They are rounded to one decimal, about 11 km, and sent to PhysSense's server. The nearest measuring station is then picked on your phone. This happens when the app opens, when you refresh, about every 10 minutes, and when you have moved more than 1 km.
2. **Altitude.** The altitude in the position fix is processed on your phone and is not sent.
3. **True north.** On Android, the phone works out the difference between magnetic and true north at your position. Nothing is sent.

Approximate location is enough for outdoor conditions. The app keeps recent positions in memory only and does not build a location history. It never asks for location in the background.

On Android 9 and earlier, the system also requires location permission before an app can read mobile signal strength.

### Microphone

The microphone runs only after you start it. It stops when you stop it, switch to another tab or leave the app. Short blocks of sound are analysed in memory to work out sound level and frequencies, and are then discarded. Sound is never written to a file or sent.

### Motion, steps and other sensors

Pressure, light, acceleration, rotation, magnetic field, step counts, heat state, battery temperature and signal strength are read on your phone and are not sent anywhere. Android asks for activity permission before the app can count steps. iOS asks for motion permission before it can count steps or read the barometer.

### Web version

The web version runs in your browser and follows this policy with these differences:

- It uses only location, the microphone and the motion sensors. Your browser asks before it shares them. iPhones always ask for motion; many other browsers share it without asking.
- It cannot read air pressure, light, magnetic field, steps, heat, battery temperature or signal strength, and does not use the camera.
- Opening the page downloads it from GitHub Pages, so GitHub sees your IP address and standard request headers, as any website does. See [GitHub's privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement). After that, the page contacts only Open-Meteo and PhysSense's server.
- It sets no cookies. Settings are kept in your browser's storage for the site. Clear the site's data in your browser to remove them.
- Exported files go to your browser's share sheet or downloads folder.

### Camera (iOS only, optional)

If you turn on the camera light estimate, the app runs the camera to read its exposure settings: ISO, shutter time and aperture. Camera frames are discarded as they arrive. No photo or video is saved or sent. The Android app does not use the camera.

## What other computers receive

### Open-Meteo

Requests go over HTTPS to `api.open-meteo.com` and `air-quality-api.open-meteo.com`. Each contains:

- latitude and longitude, rounded to two decimals
- the names of the values requested, such as temperature or PM2.5

Open-Meteo states that its server logs may contain IP addresses and coordinates and are deleted after 90 days. See [Open-Meteo's terms and privacy information](https://open-meteo.com/en/terms).

### PhysSense's server

The server runs on Cloudflare. Requests go over HTTPS and contain your area, rounded to one decimal, and the numbers of sensors at up to three stations near you. Those stations can suggest which part of a city you are in.

The server passes the area and sensor numbers to OpenAQ, without your IP address or anything else about you. It keeps OpenAQ's answers for about 30 minutes so that others nearby can use them. It does not store who asked. Cloudflare handles your IP address to deliver the answer and to protect its network; see [Cloudflare's privacy policy](https://www.cloudflare.com/privacypolicy/). See also [OpenAQ's terms](https://docs.openaq.org/about/terms).

### Both

As with any website, Open-Meteo and the server see your IP address and standard request headers. The app adds no name, account or device identifier.

## What is stored on your phone

- **Settings:** microphone trim and the kind of device it was matched to, accelerometer calibration, sea-level pressure, units, the camera light choice and whether you accepted the first-run notice and finished or skipped the setup. Android backup and device transfer are turned off for the app. On iOS, settings may be included in your device backups.
- **Outdoor data and history graphs:** in memory only, gone when the app closes.
- **Recordings:** in memory until you export them. They contain sensor readings, times and outdoor values, but no sound, coordinates or station names. Values such as altitude and weather could still hint at where you were.
- **Exported files:** when you export, the app writes a file to its temporary storage and opens the system share sheet. You choose where it goes. The app deletes earlier exports when you make a new one, so the latest file can remain until then, or until the system clears temporary files.

## Your choices

- Change permissions at any time in your phone's settings.
- Reset the app's settings on its Settings screen.
- Uninstall the app to remove everything it stored on the phone. Files you shared elsewhere, and any device backups, are not affected.

The publisher holds no data about you, so there is nothing for it to look up or delete. For the logs of Open-Meteo or Cloudflare, contact them.

## Children

PhysSense is a general-audience app. It has no accounts, ads or social features and does not knowingly collect personal information from children.

## Changes

If the app's handling of data changes, this policy and its effective date will be updated.

## Contact

- Email: restingphilosopher@gmail.com
