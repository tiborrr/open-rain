# Agent Guidelines for Open Rain

## Verification & Pre-Flight Gate
Before marking any task complete or notifying the user:
- Run `tool/check.sh` (Gradle config, `flutter analyze --fatal-infos`, all tests). It must end with `All checks passed`.
- For changes to the UI, map, location or plugins, also run `tool/smoke.sh ios` and look at the screenshots in `build/screenshots/`. Use `tool/smoke.sh android` for Android changes.

## Setup and Testing
- Run `tool/setup.sh` first in a fresh checkout or worktree. It is safe to repeat.
- Use `tool/flutter` instead of `flutter`. The project needs the Flutter version in `pubspec.yaml`; if the installed one is older, the wrapper downloads the right one to `~/.cache/open-rain`.
- To see a UI change in seconds, without a device: `tool/flutter test test/screens_test.dart`. It runs the whole app on canned weather and saves each full page to `build/screens/`: rain, rain in the dark theme and on a wide screen, dry, no KNMI quota, offline, and German at 2x text. Add a `screen(...)` line for another state. Use the smoke test only when the change is ready.
- `tool/smoke.sh` runs `integration_test/app_test.dart`: the real app with live data on a simulator or emulator, with location set to Utrecht. It starts and picks the device itself.
- `SMOKE_WEATHER=rain tool/smoke.sh ios` runs it on the same canned weather (`test/support/canned_weather.dart`), with rain on the radar. Use it to check the radar and the map: live, the radar is empty in dry weather and when KNMI's shared quota is used up. If the app asks Open-Meteo for a new variable, add it there.
- The smoke test prints only its steps. The full log is `build/smoke.log`, and `build/screenshots.previous/` has the run before, to compare.
- Another session may be using the running simulator. If you did not start it, pass the name or id of another one: `tool/smoke.sh ios "iPhone Air"`.
- `tool/smoke.sh phone` does the same on a real Android phone over wireless adb, with its real location. It installs a separate "Open Rain Test" app. Never uninstall `com.casteleijn.openrain` from a phone: that is the user's own Google Play version with their settings. Do not publish the screenshots: they show where the user is.
- The first start of the app shows the system's notification prompt and waits for an answer. The smoke test skips it, so test that prompt by hand.
- KNMI's anonymous server can be slow or return errors. The dashboard does not wait for it: it shows as soon as Open-Meteo answers, and the radar and the KNMI rain series follow, which can take up to a minute. Check the KNMI errors in the log before you look for a bug.
- `flutter test` does not draw the background map: it is plain grey in `build/screens/`. Only the smoke test shows whether the background map works.
- PR CI builds Android, Linux and web. A release publishes to Google Play only if all of them build.
- **macOS and iOS are built on the user's MacBook, never on GitHub runners** (hosted or self-hosted). Do not add `macos-*` runners or a self-hosted runner to any workflow: the repo is public and macOS runners are often unavailable. For macOS/iOS changes, build and test locally (`tool/flutter build macos`, `tool/smoke.sh ios`).
- Merging a new `version:` to `main` publishes to Google Play production. After the release workflow has created the GitHub release, run `tool/release_macos.sh` on the MacBook to build the macOS app and attach `open-rain-<version>-macos.zip` to it (`--dry-run` builds without uploading).

## Website and Google Play Listing
- The website is `website/` (see README). `website/deploy.sh` puts it live at once; there is no staging. When you change texts, change the date that search engines get: `UPDATED` in `build.py` for the home pages, `updated:` at the top of an article. The deploy reports pages dated today to Bing.
- `buienradar-zonder-reclame` and its English version compare other apps, with prices. Check those at the source before you change the date in the text.
- When a feature changes, also check the website's texts (4 languages) and `fastlane/metadata/android/`. After changing the latter, enter it in Play Console.
- Google Play forbids naming other apps in the listing, so no "Buienalarm" or "Buienradar" in `fastlane/`. The website may name them.
- The privacy policy (`docs/privacy-policy/index.md`) promises: no cookies, analytics, visitor logs or third-party files on the website. Keep it true.

## Tool Execution Protocol
- **Chunk Replacement**: Always inspect tool responses from `multi_replace_file_content`. If any chunk reports `target content not found in file`, re-read the target file with `view_file` and resolve line mismatches before proceeding.
- **Task Boundaries**: Avoid calling `task_boundary` on single-step or trivial 1–2 line fixes.

## Architecture & Layout Invariants
- **Single Page View**: Keep weather, radar, precipitation chart, and forecast controls on the primary dashboard. Do not introduce multi-screen routing or bottom navigation bars.
- **Web Constraints**: Preserve the centered `maxWidth: 1000` layout constraint on web targets (`main.dart`).
- **Map Base Layer**: Use OpenFreeMap's Positron style through MapLibre (`lib/widgets/basemap_layer.dart`). It needs no API key. Keep its attribution in `AttributionFooter`. Do not configure public OpenStreetMap tile endpoints (`tile.openstreetmap.org`).
- **Radar Animation**: Toggle layer `Opacity` across preloaded frames. Do not unmount or recreate the radar layers during playback ticks.
- **Radar Requests**: KNMI's anonymous limit is small. Load one image of the whole radar area per frame, only the current frame at first, and the rest on play.
- **Home Screen Widget** (Android): `RainWidgetProvider.kt` only draws. All texts and chart heights come from `lib/services/rain_widget_content.dart`, which uses the same `RainOutlookText` as the headline, with a text for each moment it changes. Do not put weather rules in Kotlin.
- **Timezone Normalization**: Store and compare timestamps in UTC milliseconds. Parse Open-Meteo local strings through `WeatherData.parseTime(t, offsetSeconds)` rather than appending `'Z'`.
- **No Built-in Keys**: Do not build API keys into the app; it is public, so anyone could extract them. A KNMI key comes only from the user, in the settings.
- **Android Location**: Request approximate location only. `ACCESS_FINE_LOCATION` must stay out of the merged manifest (Google Play policy).
