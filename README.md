# GeoFens — Geofencing Attendance & Time Tracking

Workforce attendance built on **Flutter + Firebase**. Employees run an **Android
app** that auto clocks-in/out as they enter and leave admin-defined work sites
(OS geofencing). Admins use a **Flutter Web dashboard** to define sites, watch
everyone on a live map, and review daily/weekly/monthly attendance.

- **Firebase project:** `geofens-8f7fe125` · Firestore region **asia-south1**
- **Live admin dashboard:** https://geofens-8f7fe125.web.app
- **Roles:** `admin` (web dashboard) and `user` (mobile, tracked)

---

## Architecture

One Flutter project, two entrypoints sharing `lib/core`:

| Entrypoint | Target | Run |
|---|---|---|
| `lib/main.dart` | Android employee app | `flutter run -t lib/main.dart` |
| `lib/main_admin.dart` | Admin web dashboard | `flutter run -d chrome -t lib/main_admin.dart` |

```
lib/
  core/            shared: models, services, state, theme, widgets
    models/        AppUser, Geofence, WorkSession, UserLocation
    services/      auth, users, geofences, sessions, reports, notifications, messaging, firebase bootstrap
    state/         AuthController (auth + role routing)
    theme/         Material 3 light/dark
    auth/          AuthScreen (login/register), AuthGate (role-gated routing)
  mobile/          employee app UI + geofencing + tracking state
    geofencing/    geofence_sync_service, geofence_callback (background isolate), tracking_permissions
    screens/       employee_home, my_hours
    state/         TrackingController
  admin/           web dashboard
    admin_shell.dart   NavigationRail (Sites / Users / Reports)
    screens/           sites, users (live map), reports (CSV export)
functions/         Cloud Functions (TypeScript) — setUserRole + local admin script
firestore.rules    security rules (claim-based roles)
```

**Tech:** `firebase_core/auth/cloud_firestore/messaging`, `provider`,
`flutter_map` + OpenStreetMap (no billing needed), `native_geofence`
(battery-efficient OS geofencing), `permission_handler`,
`flutter_local_notifications`, `fl_chart`-ready reporting, `intl`.

---

## Data model (Firestore)

```
users/{uid}            name, email, role('admin'|'user'), fcmToken, active, createdAt
geofences/{id}         name, lat, lng, radius(m), color, active, createdBy, createdAt
sessions/{id}          uid, geofenceId, geofenceName, clockIn, clockOut|null,
                       durationSeconds, date('yyyy-MM-dd'), source('auto'|'manual')
userLocations/{uid}    lat, lng, inGeofenceId|null, updatedAt   (admin live map)
events/{id}            uid, geofenceId, type, ts, lat, lng      (optional audit log)
aggregates/{uid}/...   daily|weekly|monthly rollups (Cloud-Function maintained; optional)
```

Invariant: at most **one open session** (`clockOut == null`) per user.
Reports read raw `sessions` over a date range and roll up client-side
(`ReportService`).

---

## Security & roles

- The role lives in a Firebase Auth **custom claim** (`role`). Firestore rules
  trust the claim, **never** the mutable `users.role` field.
- Employees read/write only their own `sessions`/`events`/`userLocations`;
  everyone reads `geofences`; only admins write `geofences` and read all data.
- Rules in `firestore.rules`; deploy with `firebase deploy --only firestore`.

### Make someone an admin (free plan)

```bash
# One-time: Firebase console → Project settings → Service accounts →
#   Generate new private key → save as functions/scripts/serviceAccount.json
cd functions && npm install
node scripts/set-admin.js <email> admin      # promote
node scripts/set-admin.js <email> user       # demote
```
The user must sign out/in to pick up the new claim.

*(On the Blaze plan you can instead deploy the `setUserRole` callable in
`functions/src/index.ts` and call it from an admin UI.)*

---

## Setup from scratch

**Prereqs:** Flutter SDK, Android SDK (API 34+/36), JDK 17, Node 20, Firebase
CLI, FlutterFire CLI. `flutter doctor` should be clean for Android + Chrome.

```bash
# 1. Firebase wiring (regenerates lib/firebase_options.dart + android google-services.json)
firebase login
flutterfire configure --project=<your-project> --platforms=android,web

# 2. In the Firebase console
#    - Authentication → enable Email/Password
#    - Firestore → create database (choose your region)

# 3. Deploy rules
firebase deploy --only firestore

# 4. Run
flutter pub get
flutter run -t lib/main.dart                 # employee app (device/emulator)
flutter run -d chrome -t lib/main_admin.dart # admin dashboard
```

### Deploy the admin dashboard

```bash
flutter build web -t lib/main_admin.dart
firebase deploy --only hosting               # → https://<project>.web.app
```

---

## Geofencing & battery

- Uses the **Android OS Geofencing API** via `native_geofence` — event-driven,
  so it sleeps until you cross a boundary (battery-efficient, no continuous GPS).
- Enter/exit fire a **background isolate** (`lib/mobile/geofencing/geofence_callback.dart`)
  that re-initializes Firebase, restores the signed-in user, and writes the
  clock-in/out — even when the app is terminated.
- `minSdk = 23`. Permissions requested in a staged flow with rationale:
  fine location → **"Allow all the time"** (background) → notifications → battery
  exemption.
- **Aggressive-OEM note (vivo/Xiaomi/Oppo/etc.):** grant "Allow all the time",
  disable battery optimization for GeoFens, and allow auto-start / background
  activity in the OEM settings, or the OS may kill background geofencing.
- Radius ≥ 100 m recommended to avoid GPS-jitter false triggers.

**Manual fallback:** the employee home has per-site "Clock in" and a "Clock out"
button (source `manual`) for when auto-tracking hasn't fired yet.

---

## Testing

```bash
flutter analyze          # static analysis (kept clean)
flutter test             # unit tests: models, date utils, report grouping
```

**On-device (verified):** render, staged permissions, manual clock-in/out with
live timer, Firestore session writes, background-location grant, local
clock-in/out notifications.

**Physical geofence walk-test:** create a site at your real location (admin →
Sites → tap the map), grant "Allow all the time", then walk ~200 m out and back;
watch sessions appear/close in Firestore and notifications fire.

Emulators can't reliably trigger real geofence transitions — use a real phone.

---

## Test accounts (dev)

| Account | Role | Password |
|---|---|---|
| admin@geofens.app | admin | GeoFens123! |
| employee1@geofens.app | user | GeoFens123! |

---

## Roadmap / known limitations

- **Notifications:** local clock-in/out confirmations work on the free plan.
  FCM token storage is wired; sending pushes (reminders / admin broadcasts)
  needs a Cloud Function on the **Blaze** plan.
- **Reporting:** client-side rollups today; add a scheduled Cloud Function to
  maintain `aggregates/*` for O(1) dashboard reads at scale.
- **Hardening:** enable **Firebase App Check** before production; add signed
  release keys; consider server-timestamp clock-in to reduce device-clock trust.
- A session spanning midnight is bucketed to its clock-in day.
