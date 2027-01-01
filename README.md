# Open Rain — Flutter Weather App

**[Website](https://open-rain.casteleijn.com/en/)** · **[Google Play](https://play.google.com/store/apps/details?id=com.casteleijn.openrain)** · **[Web version](https://tiborrr.github.io/open-rain/)**

**Version:** see `pubspec.yaml`.

> [!NOTE]
> This project began as an experiment with **Google Stitch** and **Antigravity**. It is now developed in **[Cursor](https://cursor.com/)**, primarily through pair-programming with **Opus 4.7**, to keep exploring agentic coding and automated UI design.

A Flutter weather app focused on precipitation, featuring an animated radar map and minute-by-minute nowcasting. The web build uses the **Open Rain** document title; iOS, Android, macOS, and web are supported targets.

## Legal

- **Privacy Policy**: `https://tiborrr.github.io/open-rain/privacy-policy/`

## Features

- **Rain in words first**: "Light rain from 11:05", "Dry until at least 11:55", or that there is no current forecast
- **Live radar map** with animated KNMI radar (Royal Netherlands Meteorological Institute) for the Netherlands and surroundings, and EUMETNET OPERA radar (rendered by [radar-worker](radar-worker/)) for the United Kingdom and Ireland, including London — both with a 2-hour radar forecast. The map says so when the radar is not available
- **Rain chart** for the next two hours, synced to the KNMI radar
- **Official weather warnings** for the Netherlands (KNMI) and the United Kingdom (Met Office & Environment Agency) via EUMETNET MeteoAlarm, plus local severe weather alerts for freezing rain, thunderstorms, heavy rain and heat
- **Home screen widget** (Android): when it will rain and how warm it is, with a small chart, without opening the app. Its text changes by itself when the rain starts or stops. Hold it to give it a background, as opaque as you like, or to turn off the shadow behind its text. Add it from the settings, or from the home screen's own list of widgets
- **Rain alerts**: a notification shortly before it rains (usually 15 to 30 minutes), based on KNMI's radar, or on Open-Meteo where the radar has no answer. The alerts are for your last known location (it moves along while the app is open), or stay at a city you choose. You can turn them off for the night. The app asks for permission only after you turn them on. **iOS & Android:** periodic background checks (subject to OS scheduling). **Web:** checks while the tab is open
- **Current conditions**: temperature, feels-like, wind, gusts, rain intensity, humidity, UV index, sunrise and sunset, and the phase of the moon with the dates of the next new, half and full moon
- **Hourly and 14-day forecast** with the chance and amount of rain. Tap a day for its night, morning, afternoon and evening, wind, humidity, UV index, sunrise and sunset
- **Air quality index** (European AQI, PM2.5, ozone)
- **Your location or any city**, with recent places
- **Your own page**: hide the parts you do not need and put the rest in your own order, in the settings
- Metric or US units; light and dark theme; English, Dutch, German and French
- Works without an API key via anonymous KNMI access

## Getting Started

```bash
git clone https://github.com/tiborrr/open-rain.git
cd open-rain
tool/setup.sh        # gets the right Flutter version, the packages and the Gradle wrapper
tool/flutter run     # same as `flutter`, with the version this project needs
```

No API keys are needed. The radar uses KNMI's anonymous access. If you hit its rate limits, request your own [KNMI Data Platform](https://developer.dataplatform.knmi.nl/) WMS key and enter it in the app's settings. Keys are never built into the app.

### Testing

| Command | What it does |
| --- | --- |
| `tool/check.sh` | Gradle config, analyzer and all unit and widget tests |
| `tool/flutter test test/screens_test.dart` | Saves the whole page in different weather in `build/screens/`, without a device |
| `tool/smoke.sh ios` | Runs the real app on an iPhone simulator on the test dataset (`SMOKE_WEATHER=rain,snow` for other weather, `live` for live data), saves screenshots in `build/screenshots/` |
| `tool/smoke.sh android` | The same on an Android emulator |
| `tool/smoke.sh phone` | The same on an Android phone over USB or wireless adb, as a separate "Open Rain Test" app |

## Logo & icons

Every logo and app icon (SVG, PNG and Android vector, all platforms) is generated from one script. To change the design, edit the shapes or colours in `tool/generate_icons.py` and run:

```bash
python3 tool/generate_icons.py   # needs rsvg-convert and ImageMagick 7
```

The source SVGs for reuse elsewhere are in `branding/`.

## Website and store listing

The website <https://open-rain.casteleijn.com> is in `website/`: texts per language in `content/`, articles in `pages/`, one Python script that builds plain HTML, and the same pages as Markdown for AI agents (`/llms.txt`, `index.md`). The only JavaScript is `static/rain.js`, the rain and the umbrella on the home pages; `nginx.conf` allows no other script. The Google Play texts and pictures are in `fastlane/metadata/android/`.

```bash
tool/store_screenshots.sh     # screenshots of the app on canned rain, in all four languages
python3 website/graphics.py   # makes the website's images, and those of the Play listing
website/deploy.sh             # builds the website and puts it live
```

`store_screenshots.sh` makes its own emulator the first time, and needs the Android 37 system image for that. The app fixes its time at 15:10 and checks each screen before the picture is taken: a wrong language, time or map stops the script with the reason.

Run the **Play Listings** workflow (`gh workflow run listings.yml`) to upload the texts and pictures in `fastlane/metadata/android/` to Google Play. It replaces only what changed.

## Releasing

Merge a new `version:` in `pubspec.yaml` to `main`. `release.yml` then runs CI, publishes the signed bundle to Google Play (the open and internal testing tracks, and all production users), and creates the tag and GitHub release. The build number after `+` is ignored; CI assigns it.

Everybody gets a release at once, as the app has few users. To start small again, set `STEPS` in `tool/play.py` to `GRADUAL`: a release then starts with 20% of the production users. The **Rollout** workflow then gives it to 50% of the users from the first morning that it is a day old, and to everybody from the first morning that it is three days old. Run it by hand to `halt` a bad release, `resume` it, or `complete` an urgent fix at once. Halting stops new downloads; it takes the update away from nobody. A release that everybody has can only be halted in Play Console. The steps are in `tool/play.py`.

macOS and iOS are built on a Mac, not in GitHub Actions. Once the GitHub release exists, run `tool/release_macos.sh` on a Mac to build the macOS app from the release tag and attach `open-rain-<version>-macos.zip` to the release.

To rehearse, run the **Release** workflow by hand with the `internal` track, or with `dry_run` to let Google check a production release without publishing it. Google Play access is keyless (Workload Identity Federation), and the signing key lives in the `playstore-release` environment.

## Attribution

This app uses data from the following providers, in compliance with their respective licences:

### Open-Meteo
Weather forecast, air quality, place search and **minutely precipitation** (used for rain-ahead alerts) are provided by **[Open-Meteo.com](https://open-meteo.com/)** under the [Creative Commons Attribution 4.0 International Licence (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/).

> You are free to share and adapt the data, provided you give appropriate credit and link to the licence.

Place names come from [GeoNames](https://www.geonames.org/) (CC BY 4.0).

Open-Meteo is open-source. Source code is available on [GitHub](https://github.com/open-meteo/open-meteo) under the GNU AGPL v3 licence.

### KNMI Data Platform
Precipitation radar data (nowcasting) is provided by the **[Royal Netherlands Meteorological Institute (KNMI)](https://dataplatform.knmi.nl/)** via their open WMS API.

- [KNMI Data Policy](https://www.knmi.nl/kennis-en-datacentrum/uitleg/knmi-open-data)
- [API Documentation](https://developer.dataplatform.knmi.nl/)

### EUMETNET OPERA
Precipitation radar data for the United Kingdom and Ireland (including London) is derived from **[EUMETNET OPERA](https://www.eumetnet.eu/observations/opera-radar-animation/)** open 5-minute radar composites under the [Creative Commons Attribution 4.0 International Licence (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/), reprojected and advected to static Web Mercator PNGs by [radar-worker](radar-worker/).

### MeteoAlarm (EUMETNET)
Official weather warnings for the Netherlands (KNMI) and the United Kingdom (Met Office and Environment Agency) are retrieved via **[MeteoAlarm](https://meteoalarm.org/)** public CAP Atom feeds.

### OpenFreeMap
The background map is **[OpenFreeMap](https://openfreemap.org/)** © [OpenMapTiles](https://www.openmaptiles.org/), data from [OpenStreetMap](https://www.openstreetmap.org/copyright). It is open source and needs no API key. [MapLibre](https://maplibre.org/) draws it.

## Licence

This project's source code is released under the [MIT Licence](LICENSE).
