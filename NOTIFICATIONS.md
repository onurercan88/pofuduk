# Pofuduk — Notifications

## What the app does today (local, on device)
1. Each time a **fresh** forecast is loaded (foreground, or a background refresh), `RainNotificationEngine` plans notifications:
   - rain/snow soon (lead time and minimum probability set by the user), heavy rain (from amounts only), thunderstorms, strong wind, a big day-to-day temperature change, and verified MGM warnings
   - only within **6 h of when the forecast was retrieved**, and never from a stale forecast
   - quiet hours are respected; only orange/red official MGM warnings break through
   - a delivery log stops anything already delivered from being sent again (a pending notification may be replaced by a newer forecast)
   - every message states its source ("Kaynak: Open-Meteo.com tahmini, saat 13.00 itibarıyla" / "Kaynak: MGM (resmi uyarı)")
2. `UNUserNotificationCenter` schedules them as local notifications. Each new plan replaces all pending Pofuduk notifications. Plans run one after the other.
3. `BGAppRefreshTask` (`com.pofuduk.app.refresh`, earliest 1 h after backgrounding) fetches a new forecast for the **last used place** (stored coarsened to ~1 km; location is never requested in the background) and replans.

## Morning notification ("Günaydın", opt-in)
- The **next 7 mornings** are scheduled at once (`MorningBriefingEngine.notifications`), because nothing guarantees that the app runs in between. Until 2026-12-25 only the next one was planned, and only if the forecast was at most 18 h old by then: who opened the app at 08.00 got nothing the next day.
- A morning whose forecast is from that day or the day before tells it, with its source and time ("dün 08.00 itibarıyla"). The later ones only say good morning and claim nothing. Every new forecast replaces them all; a week in which the app never runs (not even in the background) ends them.
- They need no forecast to be planned: changing the time replaces only the mornings and leaves the rain that is pending (the forecast at hand may be too old to plan it again).
- The time is the phone's clock, not the place's (iOS: calendar trigger). The id holds the day and the minute, so a time changed after today's notification comes today too. The delivery log is for the weather only: it knows moments, and after a flight to the west a morning would look delivered.
- iOS shows notifications also while the app is open (silent banner). The switch in the settings is on only if the notification really comes (all notifications on, permission given; Android: the category not blocked in the system settings).
- Android: a morning may be up to 3 h late (a phone that lay untouched in Doze), the others 30 min; the pending ones are stored and set again after a restart, also one whose time came while the phone was off (`RestartReceiver`), and planned anew when the time zone changes; the channel `pofuduk.good_morning` has a sound like on iOS (the first one was silent).

## Limits of local scheduling (by design, not a bug)
- iOS decides **if and when** a background refresh runs (usage patterns, battery, Low Power Mode). It can be hours late or not run at all.
- A notification scheduled at 13:00 for rain at 14:00 is based on the 13:00 forecast. If the forecast changes and no refresh runs, the notification can be wrong. The 6-hour horizon and the source/time in the message limit this.
- Turning notifications off, or a stale forecast, cancels everything pending.

## Reliable delivery: optional backend + APNs (future)
| | Local (now) | Backend + APNs (later) |
|---|---|---|
| Forecast freshness | When the app or iOS runs a refresh | Server checks every N minutes |
| Timing | Best effort | Server-controlled, near real time |
| Works if the app isn't opened for days | Rarely | Yes |
| Needs | Nothing | ASP.NET Core service, APNs key, device token, a server-side place per subscription |
| Privacy | Everything on device | Coarse location + token on the server (needs consent and a privacy update) |

The backend would reuse the same rules (thresholds, quiet hours, dedup keys), so both paths produce the same messages.
