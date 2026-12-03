# rideros_ai — Flutter app (Phase 3–4)

Android app for RiderOS AI. Flutter 3.47 / Dart 3.13. Architecture: `docs/SYSTEM_ARCHITECTURE.md` §2.1.
API contract: `backend/README.md`.

Status: **P3a** (design system, router + auth guard, API client with token refresh, splash, login,
register, forgot/reset password, onboarding) and **P3b** (bottom navigation, home dashboard, TrueProfit
dashboard with trend chart, income / expense / work-session lists and forms), **P3c** (Pickup Intelligence,
Shift Simulator, Profile) and **Phase 4** (end-to-end journey against the real API, reset deep link). Pickup was
removed on 2026-11-18 and the Road map that replaced its tab on 2026-11-19 (`docs/HANDOFF.md` §4.21): the app has 4 tabs,
Home, TrueProfit, Shifts and Profile, and asks for no location or camera permission.

## Run

```powershell
# repository root: backend + DB (API on http://127.0.0.1:8000/api/v1)
docker compose up --build

cd mobile
flutter pub get
flutter run                                   # Android emulator: API at http://10.0.2.2:8000/api/v1 (default)
# physical device over USB:
adb reverse tcp:8000 tcp:8000
flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1
```

- `API_BASE_URL` is a build-time define. Release builds refuse a non-`https` URL.
- Plain HTTP is allowed only in **debug** builds and only to `10.0.2.2`, `127.0.0.1` and `localhost`
  (`android/app/src/debug/res/xml/network_security_config.xml`).
- Forgot password (D5): in development the backend has no e-mail provider and writes the reset link to its log
  (`docker compose logs backend`, line `DEV ONLY password reset link`). Open it on the emulator with
  `adb shell am start -a android.intent.action.VIEW -d "'rideros://reset-password?token=...'"`, or paste the
  whole link (or the token) on the "ตั้งรหัสผ่านใหม่" screen. The link opens the reset screen signed in or out;
  after a reset the server signs out every device, so the app signs out too and shows the login screen.

## Checks

```powershell
flutter analyze                 # must report no issues
flutter test                    # unit + widget + navigation tests
flutter test --coverage         # coverage/lcov.info
dart format --set-exit-if-changed lib test
```

### End-to-end journey (Phase 4)

Needs the compose stack (`docker compose up -d` at the root, `/api/v1/ready` ok with the model) and the
emulator `emulator-5554`. One command builds, installs and drives the real app through the UI, then checks
the numbers against PostgreSQL:

```powershell
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_journey_test.dart -d emulator-5554
```

- Journey (`integration_test/app_journey_test.dart`): Register (signs in) → Onboarding → Logout → Login →
  Dashboard → add income → add expense → TrueProfit → two scenarios → Compare. It clears the stored refresh token first; the ride intro plays as in the real app.
- Host driver (`test_driver/integration_test.dart`): compares what the screens showed with SQL through
  `docker compose exec db psql` (profile, today's revenue/expenses/net/hours/
  net per hour, each compared scenario, best net), prints every check, then deletes the throwaway
  `e2e+<timestamp>@example.com` account with `DELETE /me` and checks that no rows are left.
- `$env:E2E_KEEP = "1"` keeps the account. When a check fails the account is kept for a look.
- About 40 s on the emulator after the first build.

After changing a freezed/json model or `lib/l10n/app_th.arb`:

```powershell
dart run build_runner build     # *.freezed.dart, *.g.dart
flutter gen-l10n                # lib/l10n/app_localizations*.dart (also runs on pub get / build)
```

## Layout

```
lib/
  main.dart                 ProviderScope (automatic provider retry off) + RiderOsApp
  app/                      app.dart, routes.dart, router.dart (authRedirect guard, bottom-nav shell), app_shell.dart,
                            theme/ (tokens, light/dark)
  core/
    config/                 AppConfig (API_BASE_URL)
    errors/                 AppFailure (sealed), mapToFailure (dio → failure), Thai failure messages
    network/                dio clients, AuthInterceptor (bearer + refresh-and-retry), SessionTokenManager
    storage/                RefreshTokenStore (flutter_secure_storage)
    presentation/           SubmitNotifier (one-shot form actions)
    utils/                  validators (mirror backend rules), Decimal JSON converters
    widgets/                design-system widgets: buttons, fields, banners, Loading/Error/Empty, AsyncValueView
  features/<name>/          data/ → domain/ → presentation/
    auth/                   session controller, login, register, forgot/reset, splash
    onboarding/             first rider profile
    profile/                rider profile model + repository
    dashboard/              home: today + this week (server figures), shortcuts
    profit/                 TrueProfit: summary/trends, records (income, expenses, work sessions) + forms
    vehicle/                "รถของฉัน": running cost per km from fuel records (/vehicle/summary)
  l10n/                     app_th.arb (Thai UI strings) + generated localizations
test/
  helpers/                  fakes, fake HTTP adapter, pump helpers
  unit/                     core, features, router guard
  widget/                   screens (validation + states) and navigation (whole app)
```

## TrueProfit rules in the app

- No money maths on the device: every total, net profit and per-hour value comes from `/profit/summary` and
  `/profit/trends`. After each create/update/delete `profitDataRevisionProvider` is bumped and every list and
  summary reloads. Money is shown from `Decimal` (never `double`); the chart converts only to draw bar heights.
- Work sessions are entered as start date + start/end time in the device's time zone and sent with the offset.
  An end at or before the start is the next day; equal times are rejected.
- Income may link to a work session that started on the same date; a linked record sends `working_hours: null`
  (the backend counts the session's hours instead).
- Week view only: the "เทียบกับสัปดาห์ก่อน" card (`weeklyChangeProvider`, `GET /profit/weekly-change` for the week
  on screen) shows the server's split of the change and the gaps. "เพิ่มรายได้" lists the sessions without income;
  a tap opens `/income/new?session=<id>`, which loads the session and starts the form linked to it (no skip
  button, unlike the form right after the timer).

## Vehicle cost ("รถของฉัน")

- The expense form on fuel adds two optional fields: quantity (litres, or kWh for an EV) and the odometer, with
  the latest reading as a hint (one `GET /vehicle/summary`, only on fuel). A bicycle has no such fields. Hidden
  fields are sent as `null`, so a record moved off fuel drops its readings. A reading out of date order is
  shown as `odometer_out_of_order`.
- Profile → "รถของฉัน" (`/profile/vehicle`) shows the server's cost per km and "งานที่ได้ต่ำกว่า ฿X/กม. ไม่พอค่ารถ",
  the fuel and depreciation parts with their source, and the measured km per litre (estimate badge) or how many
  fills / km are still missing. "ใช้ค่านี้ในโปรไฟล์" writes the measured km per litre to the profile only when the
  rider taps it (not for an EV: the profile field is per litre). Profit figures do not change.

## Offline queue (new records only)

- Every create carries an `id` made on the phone (`core/utils/uuid.dart`). The backend stores the record under
  that id, and the same id again returns the stored record (200), so a resend after a lost response is safe.
- A create that fails with no connection (or 502/503/504) goes to `pendingSyncProvider`
  (`features/profit/presentation/pending_sync_controller.dart`), stored per account with `shared_preferences`
  (`pending_records.<userId>`). The form closes with "บันทึกไว้ในเครื่องแล้ว". A record linked to a work session
  that is still queued is queued behind it without trying the server.
- The queue is sent in order, one at a time: when the app starts or comes back to the foreground, after any
  online save, on pull-to-refresh, from "ส่งตอนนี้", and on a retry timer (15 s, 30 s, 1 min, then every 2 min)
  while records wait and the app is open. Nothing is sent while the app is closed.
- A temporary failure (no connection, 429, 5xx, expired session) stops the run and keeps everything. Any other
  4xx marks the record "ส่งไม่สำเร็จ" with the reason; records linked to a refused session are marked too. The
  rider can delete queued records (a session takes its linked records along); queued records cannot be edited.
- Queued records are not in the lists or the figures (the server computes those): Home and TrueProfit show
  "รอส่ง N รายการ · ตัวเลขยังไม่รวมรายการเหล่านี้". Logout keeps the queue for the next login of the same account
  and warns first; deleting the account drops it. Edits and deletes still need a connection.

## Home-screen widget (Android)

- `android/app/src/main/kotlin/.../widget/`: a 4×2 RemoteViews widget (`ShiftWidgetProvider`) with four faces:
  signed out ("เข้าสู่ระบบก่อน"), idle, running (a `Chronometer` the system ticks with the app closed) and
  stopped but not saved. No `home_widget` package: a `rideros/widget` MethodChannel in `MainActivity` and
  `lib/core/platform/widget_storage.dart` are the whole bridge.
- The Home timer has one store on Android: the native SharedPreferences file `rideros_widget`, key
  `shift_timer.<userId>`, text `"<start>|<stop>"` in UTC ISO-8601 (`WidgetShiftTimerStore`). A timer kept by an
  older version in `shared_preferences` moves there on first read. Other platforms keep `shared_preferences`.
- The app writes `widget.user_id` once signed in with a rider profile and removes it on logout, before
  onboarding and on account deletion (`homeWidgetSyncProvider`). While the session is being restored the widget
  keeps what it had.
- "▶ เริ่มงาน" is a non-exported `BroadcastReceiver`: it starts the timer at the tap without opening the app.
  "■ หยุด" stops the timer in `MainActivity` at the tap, then opens the app; "บันทึกช่วงทำงาน" and "+ รายได้"
  only open it. The links (`rideros://widget/stop|save-timer|income`) are explicit intents with no
  intent-filter, mapped by `widgetLinkLocation` to `/home?widget=<action>`; Home runs the action once
  (`WidgetActionHandler`): the same save flow as the Home card (session form, then the income form), or the
  income form over Home. Signed out, a link goes to login and is dropped. A link that arrives before the router
  exists is kept by `EarlyLinkCatcher` (`lib/app/early_links.dart`).
- Back in the foreground the app reloads the timer, since the widget may have changed it.
- Kotlin logic (timer text, `Chronometer` base) has JVM tests: `cd android; .\gradlew.bat :app:testDebugUnitTest`
  (run by `scripts/regression.ps1`, not by CI).

## Session and tokens

- Access token (15 min) in memory only; refresh token (30 days, rotated) in Android Keystore-backed secure
  storage. Android auto backup is off so the encrypted value is never restored to another device.
- A 401 with `token_expired` / `invalid_token` / `not_authenticated` triggers one shared refresh
  (single flight, so a rotated refresh token is never sent twice) and a retry. A rejected refresh token clears
  the session and returns to login with "เซสชันหมดอายุ".
- Start-up: stored refresh token → refresh → `GET /me` → `GET /me/rider-profile`. `is_configured: false` opens
  onboarding. Offline at start keeps the token and shows a retry.
- Money and other decimals use `Decimal` and travel as JSON strings, never `double`.
