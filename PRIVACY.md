# Pofuduk — Privacy

| Data | When | Why | Stored | Shared |
|---|---|---|---|---|
| Precise location | Only when the app needs a forecast, after the user agrees to When In Use | Local forecast | Last selected place (on device) | Coordinates rounded to ~1 km sent to Apple Weather and, as a precipitation check on every refresh, to Open-Meteo (4 decimals when Open-Meteo is the fallback forecast); weather providers only |
| Approximate IP location | Only if the user picks it explicitly | Fallback when GPS is denied | Resolved city only | IP seen by the lookup provider |
| Microphone / speech | Only while the user holds the mic button (Phase 5) | Voice questions | Not stored; on-device recognition preferred | Apple, only when on-device recognition isn't available (the user is told) |
| Notifications | Only if enabled by the user | Rain/warning/morning alerts | Preferences + delivery log on device | None |
| Current-conditions check (~1 km, 2-decimal coordinates) | When the forecast came from a fallback provider | Confirm whether it is raining now | Not stored (10 min in memory) | Apple Weather (WeatherKit) |
| Last used place (~1 km, 2-decimal coordinates) + when it was last confirmed by GPS | After a forecast is shown | Background notification refresh (location is never requested in the background); if a device fix fails, the forecast for this place is shown for up to 12 h, labelled "Son bilinen konum" | On device | Sent to the weather provider only |
| Apple Watch app: the last forecast summary (place name, temperature, condition, one sentence, times, sources; no coordinates) | After each forecast, only if the Pofuduk watch app is installed | Show the weather on the watch | On the paired watch (replaced by each update; removed by "Verilerimi sil" and when the app is removed) | Only from the iPhone to the user's own paired watch (WatchConnectivity); no server. The watch has no location or network access of its own |
| Preferences, cached forecasts | Always | App function | On device (SwiftData/UserDefaults) | None |
| Long-range screen: forecast file for the place's ~0.5° grid square (~50 km) | Only when the user opens "Önümüzdeki Günlerde Hava Nasıl?" (not in demo mode) | Long-range report | Cached on device | GitHub (raw.githubusercontent.com) sees the IP address and which square is asked for; no coordinates, name or identifier are sent |
| Long-range screen: coordinates rounded to ~1 km | Same | Height of the place, to correct temperatures | Height cached on device | Open-Meteo elevation API |

- **Switched on 2026-12-01 (forecast) and 2026-12-02 (snow), table row and public pages still to be written** (`DependencyContainer.usesOpenMeteoBackup`, `usesOpenMeteoECMWF`, which also sends the same coordinates for the comparison of the two models): when the published data is missing or old (in practice always, the scheduled publishing was cancelled), the long-range screen asks Open-Meteo's ensemble API for the forecast (NOAA GEFS) and the model's status file, and, for snow, a second time for the ECMWF IFS ensemble, sending the ~1 km rounded coordinates (and the IP address) to Open-Meteo each time; cached on device. Add this row, `docs/gizlilik.html`, `docs/destek.html` and the App Store answers before a release that contains the long-range screen.
- **Apple Watch app (branch `claude/watch-app-1281c7`, not released):** the background refresh also runs when the watch app is installed, even with notifications off (same last place, same providers as above), so the watch isn't left with old data. Before a release that contains the watch app: `docs/gizlilik.html` has the matching paragraph (added on the branch); re-check the App Store privacy answers (no change expected: nothing is collected).
- Public privacy policy (Turkish, for the App Store): https://onurercan88.github.io/pofuduk/gizlilik.html (source `docs/gizlilik.html`; keep it in sync with this table).
- **Before a release with the long-range screen:** update `docs/gizlilik.html` and `docs/destek.html` (public pages; left unchanged on 2026-12-01 because 1.0.10 was in review) and re-check the App Store privacy answers.
- No accounts, no analytics, no ads, no sale of data.
- No background location, no "Always" permission, no continuous microphone.
- A "Delete my data" option clears the cache, history and saved places (Settings, Phase 11).
- Info.plist usage strings: `NSLocationWhenInUseUsageDescription`, `NSMicrophoneUsageDescription`, `NSSpeechRecognitionUsageDescription` (Turkish text in `project.yml`).
