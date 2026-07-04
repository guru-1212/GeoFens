import {onCall, HttpsError} from "firebase-functions/v2/https";
import {
  onDocumentWritten,
  onDocumentCreated,
} from "firebase-functions/v2/firestore";
import {setGlobalOptions} from "firebase-functions/v2";
import * as admin from "firebase-admin";

admin.initializeApp();

// Match the Firestore location (asia-south1) to minimize latency and satisfy
// Firestore-trigger region constraints.
setGlobalOptions({region: "asia-south1", maxInstances: 10});

const db = admin.firestore();
const auth = admin.auth();

type Role = "admin" | "user";

/**
 * Sets a user's role as a custom claim (the security-critical copy that
 * Firestore rules trust) and mirrors it onto the user doc for UI reads.
 * The user must refresh their ID token (getIdToken(true)) or re-login to pick
 * up the new claim.
 */
async function applyRole(uid: string, role: Role): Promise<void> {
  await auth.setCustomUserClaims(uid, {role});
  await db.collection("users").doc(uid).set({role}, {merge: true});
}

/**
 * Admin-only callable to promote/demote any user.
 * data: { uid: string, role: 'admin' | 'user' }
 */
export const setUserRole = onCall(async (req) => {
  if (req.auth?.token.role !== "admin") {
    throw new HttpsError("permission-denied", "Only admins can set roles.");
  }
  const uid = req.data?.uid as string | undefined;
  const role = req.data?.role as string | undefined;
  if (!uid || (role !== "admin" && role !== "user")) {
    throw new HttpsError(
      "invalid-argument",
      "Provide { uid, role: 'admin' | 'user' }."
    );
  }

  // Validate the target exists (avoids opaque internal errors).
  let target: admin.auth.UserRecord;
  try {
    target = await auth.getUser(uid);
  } catch (_) {
    throw new HttpsError("not-found", `No user with uid '${uid}'.`);
  }

  // Never remove the last admin — that would lock everyone out of role mgmt.
  const currentRole = (target.customClaims?.role as string) || "user";
  if (currentRole === "admin" && role === "user") {
    const admins = await db
      .collection("users")
      .where("role", "==", "admin")
      .limit(2)
      .get();
    if (admins.size <= 1) {
      throw new HttpsError(
        "failed-precondition",
        "Cannot demote the last admin."
      );
    }
  }

  await applyRole(uid, role);
  return {ok: true, uid, role};
});

/**
 * Maintains the per-day attendance aggregate whenever a session changes.
 * Recomputes `aggregates/{uid}/daily/{date}` from the source sessions for that
 * user+day, so the admin dashboard can read O(1) totals at scale instead of
 * scanning raw sessions. Weekly/monthly views sum the daily docs.
 *
 * Blaze-plan only (Firestore triggers require Cloud Functions). Safe to omit on
 * the free plan — the app rolls up raw sessions client-side today.
 */
export const onSessionWritten = onDocumentWritten(
  "sessions/{id}",
  async (event) => {
    const doc = event.data?.after.data() ?? event.data?.before.data();
    const uid = doc?.uid as string | undefined;
    const date = doc?.date as string | undefined;
    if (!uid || !date) return;

    const snap = await db
      .collection("sessions")
      .where("uid", "==", uid)
      .where("date", "==", date)
      .get();

    const perGeofence: Record<string, number> = {};
    let total = 0;
    const now = Date.now();
    snap.forEach((d) => {
      const s = d.data();
      const inMs = s.clockIn?.toMillis?.() ?? 0;
      const outMs = s.clockOut?.toMillis?.() ?? now;
      const secs = Math.max(0, Math.round((outMs - inMs) / 1000));
      const gid = (s.geofenceId as string) || "unknown";
      perGeofence[gid] = (perGeofence[gid] ?? 0) + secs;
      total += secs;
    });

    await db.doc(`aggregates/${uid}/daily/${date}`).set({
      perGeofence,
      totalSeconds: total,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  }
);

interface TokenRef { token: string; uid: string }

/** Multicast to a set of tokens, pruning any FCM reports as invalid. */
async function sendToTokens(
  refs: TokenRef[],
  title: string,
  body: string,
  data: Record<string, string>
): Promise<void> {
  if (refs.length === 0) return;
  const res = await admin.messaging().sendEachForMulticast({
    tokens: refs.map((r) => r.token),
    notification: {title, body},
    data,
    android: {priority: "high", notification: {channelId: "clock_events"}},
  });
  const stale: Promise<unknown>[] = [];
  res.responses.forEach((r, i) => {
    const code = r.error?.code;
    if (
      code === "messaging/registration-token-not-registered" ||
      code === "messaging/invalid-registration-token"
    ) {
      stale.push(
        db.collection("users").doc(refs[i].uid).set({fcmToken: null},
          {merge: true})
      );
    }
  });
  await Promise.all(stale);
}

/** Look up one user's device token and push to it. */
async function sendToUid(
  uid: string,
  title: string,
  body: string,
  data: Record<string, string>
): Promise<void> {
  const u = await db.collection("users").doc(uid).get();
  const token = u.data()?.fcmToken as string | undefined;
  if (token) await sendToTokens([{token, uid}], title, body, data);
}

/** Push to everyone who has an ACCEPTED share to view [ownerUid]. */
async function notifyAcceptedViewers(
  ownerUid: string,
  title: string,
  body: string,
  data: Record<string, string>
): Promise<void> {
  const viewers = await db
    .collection("shares").doc(ownerUid).collection("viewers")
    .where("status", "==", "accepted").get();
  const refs: TokenRef[] = [];
  await Promise.all(viewers.docs.map(async (d) => {
    const viewerUid = d.data().viewerUid as string | undefined;
    if (!viewerUid) return;
    const u = await db.collection("users").doc(viewerUid).get();
    const token = u.data()?.fcmToken as string | undefined;
    if (token) refs.push({token, uid: viewerUid});
  }));
  await sendToTokens(refs, title, body, data);
}

/**
 * Feature 2 — radius alerts (consent model). On every new `events/{id}` (an
 * enter/exit written by the tracked user's app, even when it was killed), push
 * "<name> entered/left <site>" only to people that user has ACCEPTED sharing
 * with. Suppressed when the actor has paused location sharing.
 */
export const onGeofenceEvent = onDocumentCreated(
  "events/{id}",
  async (event) => {
    const e = event.data?.data();
    if (!e) return;
    const uid = e.uid as string | undefined;
    const type = e.type as string | undefined;
    const site = (e.geofenceName as string) || "a site";
    const kind = e.kind as string | undefined;
    if (!uid || (type !== "enter" && type !== "exit")) return;

    // Resolve the actor's name, and respect their "share location" switch.
    let name = "Someone";
    try {
      const u = await db.collection("users").doc(uid).get();
      const data = u.data();
      if (data?.shareLocation === false) return; // sharing paused → no broadcast
      name = (data?.name as string) || name;
    } catch (_) {
      // fall back to the default name
    }

    const verb = type === "enter" ? "entered" : "left";

    // Viewer-defined alert zone → notify only the one viewer who set it.
    if (kind === "watchZone") {
      const viewerUid = e.viewerUid as string | undefined;
      if (!viewerUid) return;
      await sendToUid(viewerUid, "GeoFens", `${name} ${verb} ${site}`,
        {kind: "watchZone", type, uid});
      return;
    }

    // Own place → notify everyone that person accepted sharing with.
    await notifyAcceptedViewers(
      uid,
      "GeoFens",
      `${name} ${verb} ${site}`,
      {kind: "geofence", type, uid, geofenceId: (e.geofenceId as string) || ""}
    );
  }
);

/**
 * Consent flow notifications. On a new pending invite, tell the viewer someone
 * wants to share their location; when it flips to accepted, tell the owner.
 */
export const onShareWrite = onDocumentWritten(
  "shares/{owner}/viewers/{viewer}",
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!after) return; // deleted
    const status = after.status as string | undefined;
    const ownerUid = after.ownerUid as string | undefined;
    const viewerUid = after.viewerUid as string | undefined;
    if (!ownerUid || !viewerUid) return;

    // New pending invite → notify the viewer.
    if (!before && status === "pending") {
      const ownerName = (after.ownerName as string) || "Someone";
      await sendToUid(
        viewerUid,
        "GeoFens",
        `${ownerName} wants to share their location with you`,
        {kind: "share_request", ownerUid}
      );
      return;
    }

    // Became accepted → notify the owner.
    if (before?.status !== "accepted" && status === "accepted") {
      let viewerName = (after.viewerEmail as string) || "Someone";
      try {
        const v = await db.collection("users").doc(viewerUid).get();
        viewerName = (v.data()?.name as string) || viewerName;
      } catch (_) {
        // keep the email fallback
      }
      await sendToUid(
        ownerUid,
        "GeoFens",
        `${viewerName} accepted your location share`,
        {kind: "share_accepted", viewerUid}
      );
    }
  }
);

/**
 * Feature 1 — live-share wake. Wakes the tracked phone so it pushes ONE fresh
 * GPS fix even when its app is backgrounded or terminated. Fires when:
 *   - the watcher opens the live map (share goes active), or
 *   - the watcher taps Refresh (`refreshAt` advances).
 * Sends a high-priority DATA message (`kind: live_refresh`); the device's
 * background FCM handler grabs a position and writes `userLocations/{uid}`.
 *
 * A share going inactive needs no push — an app that's listening stops on its
 * own, and a killed app has nothing to stop. (On Android a force-stopped or
 * OEM-"restricted" app still won't wake; a backgrounded/recently-swiped app is
 * the reliable case.)
 */
export const onLiveShareWrite = onDocumentWritten(
  "liveShare/{uid}",
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();

    const wasActive = before?.active === true;
    const isActive = after?.active === true;
    const beforeRefresh = before?.refreshAt?.toMillis?.() ?? 0;
    const afterRefresh = after?.refreshAt?.toMillis?.() ?? 0;

    const wake = (isActive && !wasActive) || afterRefresh > beforeRefresh;
    if (!wake) return;

    const uid = event.params.uid as string;
    let token: string | undefined;
    try {
      const u = await db.collection("users").doc(uid).get();
      token = u.data()?.fcmToken as string | undefined;
    } catch (_) {
      return;
    }
    if (!token) return;

    await admin.messaging().send({
      token,
      data: {kind: "live_refresh", uid},
      android: {priority: "high"},
    });
  }
);

// NOTE: There is intentionally no self-service `bootstrapAdmin` callable.
// A runtime "first caller becomes admin" function is a fails-open privilege
// path (its guard would have to trust the mutable users.role mirror, which can
// diverge from the Auth custom claim). The FIRST admin is provisioned instead
// by the deploy-time script `functions/scripts/set-admin.js`, which sets the
// claim directly with admin credentials. After that, admins use `setUserRole`.
