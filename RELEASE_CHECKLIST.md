# Pofuduk — Release Checklist

Status as of 2026-11-19. ✅ done · ⛔ blocker · ☐ to do.

## Blockers (must be resolved before App Store submission)
- ✅ **Weather data licence:** resolved 2026-11-19 by making Apple Weather (WeatherKit) the primary forecast source (commercial use allowed). Open-Meteo is only the last fallback when WeatherKit fails; the release is free, ad-free and has no in-app purchases. Earlier notes on Open-Meteo:
  - **Free, ad-free release without in-app purchases:** the free API (`api.open-meteo.com/v1/forecast`, already used) qualifies as non-commercial use: confirmed by Open-Meteo (owner, 2026-12-02). Open-Meteo's terms name apps with subscriptions or ads as commercial. CC BY 4.0 attribution is already shown in the app.
  - **If ads, subscriptions or a paid version are added:** switch to the paid "API Standard" plan (a separate endpoint plus an API key). The provider is its own layer in the code, so the change is small.
  - **Rate limits:** apply per IP. Each user's phone uses its own IP, and forecasts are cached for 30 minutes, so normal use is fine.
- ☐ **WeatherAPI (optional):** not needed for an Open-Meteo-only release. If used, its key must not ship in the binary: use the backend proxy (ASP.NET Core, NOTIFICATIONS.md / spec §22).
- ☐ **WeatherAPI disclaimer (only if WeatherAPI is used):** check the exact end-user disclaimer wording WeatherAPI's terms require, and replace the generic footer text with it.
- ⛔ **MGM warnings:** live data needs written permission and a feed. Until then the app shows "unavailable" plus the official link, which is acceptable to ship.
- ✅ Apple Developer account, unique bundle ID, App Store Connect API key (Admin) and GitHub secrets. Builds are signed and uploaded by `.github/workflows/testflight.yml` (manual run; see DEVICE_TESTING.md, Yol B).

## Quality (Phase 12)
- ✅ Unit tests: core engines (Windows + macOS CI). Integration tests: provider → briefing → subtitles, conversation, notifications/morning (fixtures). Live provider test is opt-in (`POFUDUK_LIVE_TESTS=1`).
- ✅ App tests: view models (location, speech, conversation, clothing, notifications, morning, travel, MGM, personalization). UI tests: home, typed question, settings, clothing/travel screens.
- ✅ Accessibility: automated `performAccessibilityAudit` on home; VoiceOver labels on the character, hourly items, banner, buttons; Dynamic Type (subtitles, hero temperature); Reduce Motion; warning severity shown with text + shape, not only colour; full transcript; app fully usable with sound off.
- ☐ Manual VoiceOver walkthrough on a device (all screens), largest accessibility text sizes, Bold Text, Increase Contrast.
- ✅ **Security review:**
  - no secrets in the repo
  - HTTPS only
  - API key read from the Keychain at request time, never logged
  - URLs with keys never logged; errors carry no URLs
  - no undocumented MGM endpoints or scraping
- ✅ **Performance review:**
  - character animation 30 fps, paused with Reduce Motion
  - weather effects are lightweight Canvas drawing
  - forecast cached for 30 minutes; one network retry
  - background refresh at most hourly (iOS decides)
- ✅ **Error handling review:** network, rate limit, missing key, bad response, no data, out of range, stale forecast, no location, permission denied (location, microphone, notifications), no Turkish voice. Each has an honest Turkish message and a fallback. `try?` is used only for best-effort work: cache I/O, audio session, sleeps, optional origin forecast, geocoding.
- ✅ **Privacy review:** PRIVACY.md is current. `PrivacyInfo.xcprivacy` declares no tracking, no collected data, and UserDefaults with reason CA92.1. Location is never stored except as the coarsened last place used for notifications. "Verilerimi sil" is available.
- ✅ Real-device checks via TestFlight (2026-11-19, 3 internal testers; owner confirmed everything works). Original list: location permission flow, GPS + district search, microphone recognition, notification delivery, background refresh, morning notification, Turkish voices.
- ☐ Time Sensitive Notifications entitlement (only once official warnings are live).

## Assets & metadata
- ✅ Permission texts (Turkish): location, microphone, speech recognition (`project.yml`).
- ✅ App icon: rendered from the character by CI (`AppIcon-1024.png`, opaque) and committed to `AppIcon.appiconset`.
- ✅ App Store metadata draft and screenshot plan: APP_STORE_METADATA.md.
- ✅ Store screenshots (6.9", demo data via `store-screenshots.yml`); submitted 2026-11-19.
- ✅ Support URL https://onurercan88.github.io/pofuduk/destek.html and privacy policy URL https://onurercan88.github.io/pofuduk/gizlilik.html (GitHub Pages from `docs/`; enable Pages once).
- ✅ Release decisions (2026-11-19): version 1.0.0, free, available in Turkey only. Since 2027-01-02 also in 39 other European countries (DSA status: non-trader).

## Long-range screen (before the release that contains it)
- ✅ Open-Meteo answered positively (owner, 2026-12-02): a free, ad-free app is non-commercial use, also for the long-range data (ensemble API, twice per report since 2026-12-02: NOAA GEFS and, for snow, ECMWF IFS). Kept as is: if the free limits (per IP: 600/min, 5,000/h, 10,000/day) are ever hit, the owner buys the paid plan; the ensemble API needs "Professional" (about 99 €/month, third-party figures, not verified on the official page). Its key must not ship in the binary: a small proxy would be needed. Scheduled publishing was cancelled (it never ran, see PROJECT_STATUS.md).
- ☐ Publish the text below to `docs/`: **written into `docs/gizlilik.html` and `docs/destek.html` on 2026-12-02 (ECMWF also named for the model comparison), not pushed**. Pushing `docs/` goes live at once (GitHub Pages), so only together with the release that has the screen.
- ☐ Re-check the App Store privacy answers: the developer still receives nothing, but GitHub sees the IP address and grid square, Open-Meteo the ~1 km coordinates (up to four requests per report: GEFS when there are no published files, ECMWF, GEM, ICON; written into `docs/gizlilik.html` on 2026-12-02).
- ✅ Copernicus notice and disclaimer compared with the licence PDF (2026-12-01): art. 6(b) word for word; art. 6(c) as a translation, which the licence allows.
- ☐ Try the screen on a real device (TestFlight, needs the owner's approval): build 29 or later; the header with the four model runs at large text, the shortened reliability text, the humidity chart, Turkish voice, VoiceOver.
- ☐ Release steps for the pages: they are on the branch `release-docs` (not pushed; it carries the privacy and support pages with GEM, ICON and ECMWF). Merge it into `main` (a normal merge: `main` has moved on) and push it together with the release.
- ☐ Since 2026-12-03 a report makes up to four Open-Meteo requests (GEFS when there are no published files, ECMWF, GEM, ICON), not two: the numbers in the items above are older.
- ☐ Compare the ECCC and DWD licence texts with the licence pages (the summaries came from a helper on 2026-12-02): ECCC "Environment and Climate Change Canada Data Services End-use Licence", DWD CC BY 4.0 ("Source: Deutscher Wetterdienst", "Based on data from …").
- ✅ Open-Meteo (fallback forecast) and WeatherAPI sent 4 decimals of the location: both round to 2 decimals since 2026-12-03 (tests). App Store privacy label: the owner chose (B) on 2026-12-03 and it was published in App Store Connect the same day: **Coarse Location**, App Functionality, not linked to the user, no tracking ("Data Not Linked to You").
- ✅ 1.0.11 (build 30) submitted for review on 2026-12-03 (12:46 local), with the owner's approval: What's New and the description line pasted (APP_STORE_METADATA.md), release automatic after approval, no phased release, rating kept. App Store Connect warned "Newer Build Available" (build 31): expected, submitted anyway.
- ✅ 1.0.13 (build 33, TestFlight run 47334634960, `main` at `24a8146`) submitted for review on 2026-12-04 (afternoon, local), after the owner tried it on a phone and approved the What's New text (APP_STORE_METADATA.md): rain label shows drizzle at most under 0.1 mm, location retry and permission wait. Release automatic after approval, no phased release, rating kept; label, description, screenshots and review notes carried over unchanged. Live on the App Store by 2026-12-05.
- ✅ 1.0.14 (build 36, TestFlight run 47638428390, `main` at `55f7495`) submitted for review on 2026-12-06 (about 16:30 local; build 35 had gone in at 01:30 and was withdrawn while waiting, so the new mouth movement ships in 1.0.14), after the owner tried it on a phone and approved the What's New text (APP_STORE_METADATA.md): later rain/wind notices name a clock time instead of a stale "N dakika", the "Konum izni verilmedi" sheet no longer appears while permission is on, and a last-known place is retried by itself (plus the new mouth timing, not named in the What's New text). Release automatic after approval, no phased release, rating kept; the rest carried over unchanged. Status "Waiting for Review". When it is live: bump `MARKETING_VERSION` in `project.yml` for the next release.
- ✅ 1.0.16 (build 55, TestFlight run 48034361814, `main` at `c191bde`) submitted for review on 2026-12-08 (about 14:30 local), after the owner tried the quiz on a phone and approved the submission (texts in APP_STORE_METADATA.md). Release automatic after approval, no phased release, rating kept. Status "Waiting for Review". When it is live: bump `MARKETING_VERSION` in `project.yml` for the next release.
- ✅ 1.0.17 (build 58, TestFlight run 48140698499, `main` at `2ca1e9c`) submitted for review on 2026-12-08 (22:51 local) with the owner's approval, after 1.0.16 was removed from review unreleased; carries the quiz and the mini game (texts in APP_STORE_METADATA.md). Release automatic after approval, no phased release, rating kept. Status "Waiting for Review". When it is live: bump `MARKETING_VERSION` in `project.yml` for the next release.
- ⚠ **Select build 30, not 31, in App Store Connect.** Build 31 (TestFlight run 47073654387, 2026-12-03 09:28 UTC) was uploaded under 1.0.11 by the watch session from the branch `claude/watch-app-1281c7` (4162433): it has the Apple Watch app and lacks the later changes of `main` (two-decimal location of the fallback forecasts, shortened several-models text, each model's run in the header). Build 30 (`main`, `bfede53`) is the one the privacy answers were given for. No further TestFlight builds from the watch branch until 1.0.11 is out (its session agreed).
- ☐ Fix for the 1.0.11 review (if Apple asks for one): build from the branch `release/1.0.11` (tag `v1.0.11`, the source of build 30), e.g. `gh workflow run testflight.yml --ref release/1.0.11`, not from `main`: the Apple Watch work (branch `claude/watch-app-1281c7`: 3 new targets, `project.yml`, the privacy page) must not reach the review before the release is out. Merge the watch branch only after 1.0.11 is released.

### Draft for `docs/gizlilik.html`
Update "Son güncelleme". In the intro, "uygulamanın bir sunucusu yoktur" becomes "uygulamanın hesap ya da kayıt tutan bir sunucusu yoktur". Add to the table:

```html
<tr><td>Uzun vadeli tahmin: yerin yaklaşık 50 km'lik ızgara karesi</td><td>Yalnızca "Önümüzdeki Günlerde Hava Nasıl?" ekranını açtığında, o karenin tahmin dosyasını indirmek için</td><td>İndirilen dosya cihazında</td><td>Dosyalar GitHub'da durur; GitHub IP adresini ve istenen kareyi görür. Koordinatın, adın ya da cihaz kimliğin gönderilmez</td></tr>
<tr><td>Konum (yaklaşık 1 km, iki ondalık), tahmin ve kar için</td><td>Aynı ekranda, yayınlanmış dosya yoksa ya da eskiyse; kar bilgisi için her seferinde</td><td>Alınan tahmin cihazında</td><td>Open-Meteo'ya gönderilir (iki istek: NOAA GEFS ve ECMWF IFS); Open-Meteo IP adresini görür</td></tr>
<tr><td>Konum (yaklaşık 1 km), yükseklik için</td><td>Aynı ekranda, sıcaklığı yerin yüksekliğine göre düzeltmek için</td><td>Yükseklik değeri cihazında</td><td>Open-Meteo'ya gönderilir</td></tr>
```

Add to "Üçüncü taraf hizmetleri":

```html
<p>Uzun vadeli tahmin NOAA/NCEP GEFS ve kar için ECMWF IFS topluluk modellerinden hazırlanır; veri Open-Meteo.com ve GitHub üzerinden alınır: <a href="https://open-meteo.com/en/terms">Open-Meteo şartları</a>, <a href="https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement">GitHub gizlilik bildirimi</a>.</p>
```

### Draft for `docs/destek.html` ("Veri kaynakları", extra paragraph)

```html
<p>"Önümüzdeki Günlerde Hava Nasıl?" ekranı: NOAA/NCEP GEFS (NOAA bu uygulamayı onaylamaz); kar için © ECMWF IFS topluluk tahmini (CC BY 4.0; ECMWF bu uygulamayı onaylamaz); veriler Open-Meteo.com (CC BY 4.0) üzerinden; yer yüksekliği Copernicus DEM, Open-Meteo.com.</p>
```
