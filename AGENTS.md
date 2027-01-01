# Agent Guidelines for Open Rain

## Verification & Pre-Flight Gate
Before marking any task complete or notifying the user:
- Run `tool/check.sh` (Gradle config, `flutter analyze --fatal-infos`, all tests). It must end with `All checks passed`.
- For changes to the UI, map, location or plugins, also run `tool/smoke.sh ios` and look at the screenshots in `build/screenshots/`. Use `tool/smoke.sh android` for Android changes.

## Setup and Testing
- Run `tool/setup.sh` first in a fresh checkout or worktree. It is safe to repeat. T3 Code runs it in every new worktree, on the MacBook and on Omarchy.
- Use `tool/flutter` instead of `flutter`. The project needs the Flutter version in `pubspec.yaml`; if the installed one is older, the wrapper downloads the right one to `~/.cache/open-rain`.
- **Use the test dataset, not the live services.** `CannedWeather` in `test/support/canned_weather.dart` has 21 kinds of weather: every kind of precipitation, every warning, every air quality level, and each way KNMI or Open-Meteo can fail. `CannedServer(CannedWeather.snow).client()` is an `http.Client` that answers like Open-Meteo, its place search and KNMI, for any service that takes one. The radar images, the rain series, hours, days and weather codes all follow from one rain series, so they agree.
- `CannedServer` refuses what the real services refuse or answer wrong. If a test fails with `CannedServer: Add ...`, the app asks for something new: look at the real answer once, then add it to `test/support/canned_server.dart`. Do not work around it. `test/canned_weather_test.dart` checks the dataset itself; a new kind of weather needs its line there.
- Tests cannot reach the network (`test/flutter_test_config.dart`).
- To see a UI change in seconds, without a device: `tool/flutter test test/screens_test.dart`. It runs the whole app on the dataset and saves each full page to `build/screens/`: every `CannedWeather`, plus rain in the dark theme, on a wide screen, and in German at 2x text. For one: `--plain-name snow`. Use the smoke test only when the change is ready.
- Take the time from `clock.now()` (`package:clock`), never `DateTime.now()`: then a test can move it. `test/passing_time_test.dart` leaves the whole app open for an hour in every weather and checks what must always be true, such as: a snow page never says rain, and no text lies over another. When you fix a bug, add the rule it broke there, so it holds for every weather.
- `tool/smoke.sh` runs `integration_test/app_test.dart`: the real app on the dataset's rain, on a simulator or emulator, with location set to Utrecht. It starts and picks the device itself.
- `SMOKE_WEATHER=snow tool/smoke.sh ios` runs it on other weather, by its `CannedWeather` name. To check several, name them in one run (`SMOKE_WEATHER=rain,snow`): that builds and installs once, and each gets its own folder in `build/screenshots/`. Use `SMOKE_WEATHER=live` only when you change how the app talks to Open-Meteo or KNMI: live, the radar is empty in dry weather and when KNMI's shared quota is used up. The background map is always live.
- A screenshot waits until the map (`BasemapLayer.isIdle`), the radar and the rain are there, for at most 10 seconds. If you add something to the dashboard that loads later, add it to `isLoading` in `integration_test/is_loading.dart`. Do not add fixed waits.
- The smoke test prints only its steps. The full log is `build/smoke.log`, and `build/screenshots.previous/` has the run before, to compare.
- Another session may be using the running simulator. If you did not start it, pass the name or id of another one: `tool/smoke.sh ios "iPhone Air"`.
- `tool/smoke.sh phone` does the same on a real Android phone over wireless adb, with its real location. It installs a separate "Open Rain Test" app. Never uninstall `com.casteleijn.openrain` from a phone: that is the user's own Google Play version with their settings. Do not publish the screenshots: they show where the user is.
- The first start of the app shows the system's notification prompt and waits for an answer. The smoke test skips it, so test that prompt by hand.
- KNMI's anonymous server can be slow or return errors. The dashboard does not wait for it: it shows as soon as Open-Meteo answers, and the radar and the KNMI rain series follow, which can take up to a minute. With `SMOKE_WEATHER=live`, check the KNMI errors in the log before you look for a bug.
- `flutter test` does not draw the background map: it is plain grey in `build/screens/`. Only the smoke test shows whether the background map works.
- CI runs `tool/check.sh` in the time zone of India, with exactly the Flutter version in `pubspec.yaml`. To upgrade Flutter, raise that version in its own PR.
- PR CI builds Android, Linux and web. A release publishes to Google Play only if all of them build.
- **macOS and iOS are built on the user's MacBook, never on GitHub runners** (hosted or self-hosted). Do not add `macos-*` runners or a self-hosted runner to any workflow: the repo is public and macOS runners are often unavailable. For macOS/iOS changes, build and test locally (`tool/flutter build macos`, `tool/smoke.sh ios`).
- Merging a new `version:` to `main` publishes to Google Play production, to everybody at once: the app has few users. When it has enough, set `STEPS` in `tool/play.py` to `GRADUAL` (20%, 50% after a day, everybody after three; `rollout.yml`). Is the release bad? Halt it in Play Console, then fix it with a new version. During a gradual rollout, `gh workflow run rollout.yml -f action=halt` halts it. After the release workflow has created the GitHub release, run `tool/release_macos.sh` on the MacBook to build the macOS app and attach `open-rain-<version>-macos.zip` to it (`--dry-run` builds without uploading).

## Website and Google Play Listing
- The website is `website/` (see README). `website/deploy.sh` puts it live at once; there is no staging. When you change texts, change the date that search engines get: `UPDATED` in `build.py` for the home pages, `updated:` at the top of an article. The deploy reports pages dated today to Bing.
- `buienradar-zonder-reclame` and its English version compare other apps, with prices. Check those at the source before you change the date in the text.
- When a feature changes, also check the website's texts (4 languages) and `fastlane/metadata/android/`. After changing the latter (texts or pictures), run `gh workflow run listings.yml`, first with `-f dry_run=true`.
- Google Play forbids naming other apps in the listing, so no "Buienalarm" or "Buienradar" in `fastlane/`. The website may name them.
- The privacy policy (`docs/privacy-policy/index.md`) promises: no cookies, analytics, visitor logs or third-party files on the website. Keep it true.

## Tool Execution Protocol
- **Chunk Replacement**: Always inspect tool responses from `multi_replace_file_content`. If any chunk reports `target content not found in file`, re-read the target file with `view_file` and resolve line mismatches before proceeding.
- **Task Boundaries**: Avoid calling `task_boundary` on single-step or trivial 1–2 line fixes.

## Architecture & Layout Invariants
- **Single Page View**: Keep weather, radar, precipitation chart, and forecast controls on the primary dashboard. Do not introduce multi-screen routing or bottom navigation bars. The order is the rain (the headline, the chart, then the radar map), the forecast (24 hours, 14 days), and then the rest. That is the order everybody starts with: the user can hide and move each part in the settings (`DashboardLayout`), but not the headline and the warnings. A new part gets a `DashboardSection`; its name is saved on the device, so never rename one. `RadarControls` are on the card that the map is on: the chart's when the map is right below it, or else the map's own.
- **Web Constraints**: Preserve the centered `maxWidth: 1000` layout constraint on web targets (`main.dart`).
- **Web Build**: `tool/build_web.sh` is how the web version ships: WebAssembly with JavaScript as fallback, hashed file names, and Flutter's own files from our server instead of Google's (the privacy policy names who gets a request; only a script that Roboto lacks still loads a font from Google). Conditional imports for the web test `dart.library.js_interop`; `dart.library.html` is false in WebAssembly.
- **Apple Plugins**: Only Swift Package Manager, no CocoaPods. A new plugin must support it.
- **Headings**: Use `SectionHeader`, or `Semantics(headingLevel: ...)`. Phones ignore `header: true`.
- **Map Base Layer**: Use OpenFreeMap's Positron style through MapLibre (`lib/widgets/basemap_layer.dart`). It needs no API key. Keep its attribution in `AttributionFooter`. Do not configure public OpenStreetMap tile endpoints (`tile.openstreetmap.org`).
- **Radar Animation**: Toggle layer `Opacity` across preloaded frames. Do not unmount or recreate the radar layers during playback ticks.
- **Moving Pictures**: The sky, the wind and the sun are painted by `LivingBackground` from only the seconds passed. It stops off the screen and with reduced motion: check both `disableAnimations` (Android) and `reduceMotion` (iOS), as iOS sets only the second. They never settle, so a test that uses `pumpAndSettle` sets `disableAnimations: true`. A few drops (0.1 to 0.4 mm/h) fall in the sky too, but sparsely. The umbrella of the headline is open exactly when it rains now, so not for drops (`OpenUmbrella`; the home screen widget has the same picture). The clouds and the moon are images from `tool/sky_images.py`, tinted in `SkyBackdrop`; a test that must see them awaits `SkyImages.load()` in `setUpAll`.
- **Radar Requests**: KNMI's anonymous limit is small. Load one image of the whole radar area per frame, only the current frame at first, and the rest on play.
- **Home Screen Widget** (Android): `RainWidgetProvider.kt` only draws. All texts and chart heights come from `lib/services/rain_widget_content.dart`, which uses the same `RainOutlookText` as the headline, with a text for each moment it changes. Do not put weather rules in Kotlin.
- **Timezone Normalization**: Store and compare timestamps in UTC milliseconds. Parse Open-Meteo local strings through `WeatherData.parseTime(t, offsetSeconds)` rather than appending `'Z'`.
- **No Built-in Keys**: Do not build API keys into the app; it is public, so anyone could extract them. A KNMI key comes only from the user, in the settings.
- **Android Location**: Request approximate location only. `ACCESS_FINE_LOCATION` must stay out of the merged manifest (Google Play policy).
