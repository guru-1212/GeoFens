# Live tracking & radius alerts

Two features for the 2–3 person, all-Android setup:

- **Person 1** = the watcher (admin app).
- **Person 2** = the tracked user (employee app).

---

## Feature 2 — Radius alert (Person 2 enters/leaves a site → Person 1 notified)

Event-driven and reliable: it works even when **both** apps are closed, because
geofence entry is detected by the Android OS and delivery is server-driven.

```
Person 2 crosses a site radius
  → OS fires geofence (works when app is killed)
  → app writes events/{id}   [geofence_callback.dart / tracking_controller.dart]
  → Cloud Function onGeofenceEvent          [functions/src/index.ts]
  → FCM push to every admin's device        [notifyAdmins()]
  → Person 1's phone shows the notification [messaging_service.dart]
```

No tab needs to be open on Person 1's side.

## Feature 1 — On-demand live location (Person 1 opens Users tab → Person 2 streams)

Battery-light: Person 2's phone only streams GPS **while Person 1 is watching**.

```
Person 1 opens the Users tab (admin app)
  → writes liveShare/{uid} = {active:true, watchedBy, expiresAt}   [UsersScreen]
  → refreshes expiresAt every 20s (heartbeat)
  → (optional) Cloud Function onLiveShareWrite sends a wake FCM     [functions]
Person 2's app is listening on liveShare/{uid}                      [LiveShareService]
  → starts a foreground-service GPS stream, writes userLocations/{uid} every ~2s
Person 1's map streams userLocations and glides the marker smoothly [interpolation]

Person 1 leaves the tab → active:false (+ expiry lapses) → Person 2 stops GPS.
```

**Known limit (Android):** geolocator's foreground notification keeps streaming
reliably while Person 2's app is open or backgrounded. If Person 2 **force-kills**
the app, the wake FCM is not guaranteed to restart streaming. For always-on
wake-from-killed, add a dedicated background-service plugin
(`flutter_foreground_task`) — deliberately deferred.

---

## Deploy (one time)

Firestore rules, Cloud Functions, and both apps must all be updated together.

```bash
# 1. Firestore security rules (adds liveShare/{uid})
firebase deploy --only firestore:rules

# 2. Cloud Functions (adds onGeofenceEvent + onLiveShareWrite). Requires Blaze.
cd functions
npm run build
firebase deploy --only functions
cd ..

# 3. Build the two APKs (see below) and install on the right phones.
```

## Build the APKs

Both entrypoints share one Android applicationId, so install them on **different
phones** (Person 1 and Person 2), not the same one.

Build them one at a time (both write the same `app-release.apk`, so copy each
out before building the next — running two Flutter builds at once corrupts the
shared `build/` dir):

```bash
# Person 2 — tracked user (employee)
flutter build apk --release -t lib/main.dart
cp build/app/outputs/flutter-apk/app-release.apk dist/geofens-employee.apk

# Person 1 — watcher (admin)
flutter build apk --release -t lib/main_admin.dart
cp build/app/outputs/flutter-apk/app-release.apk dist/geofens-admin.apk
```

Pre-built, verified (zip-OK, v2-signed) APKs are already in `dist/`.

Person 1's account must be an **admin** (set once via `functions/scripts/set-admin.js`).

---

## Two-device test protocol

Prereqs: rules + functions deployed; Person 1 promoted to admin; both phones
signed in; Person 2 granted **Location: Allow all the time** + **Notifications**;
Person 2 has at least one active site (geofence) defined.

### Test A — Radius alert (Feature 2)
1. Person 1: keep the admin app installed (can be closed).
2. Person 2: walk **into** a site radius (or use a mock-location app).
3. Expect: within ~30 s Person 1's phone shows **"<name> entered <site>"**.
4. Walk **out**. Expect **"<name> left <site>"**.
5. If nothing arrives, check: Person 1's `users/{uid}.fcmToken` is set, Person 1
   is `role:admin`, and `firebase functions:log` shows `onGeofenceEvent` ran.

### Test B — On-demand live location (Feature 1)
1. Person 2: keep the app **open or backgrounded** (not force-killed).
2. Person 1: open the admin app → **Users** tab.
3. Person 2's phone should show the ongoing **"Live location on"** notification
   within a few seconds (foreground service started).
4. Person 2: move. Person 1's marker should **glide** and show a green **LIVE**
   ring; `userLocations/{uid}.live == true`, `updatedAt` advancing.
5. Person 1: leave the Users tab. Within ~45 s Person 2's foreground
   notification disappears and streaming stops (`live` clears).

### What you can't verify without the two phones
GPS movement, cross-device FCM delivery, and the foreground service are physical
— they can't be exercised from a dev machine. The code compiles clean
(`flutter analyze`, `tsc`) and both APKs build; the steps above are the runtime
acceptance test.
