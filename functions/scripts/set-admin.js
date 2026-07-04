// Local admin role manager — works on the free (Spark) plan, no Cloud Functions
// required. Sets the `role` custom claim (which Firestore rules trust) and
// mirrors it to the user's Firestore doc.
//
// One-time setup:
//   1. Firebase console → Project settings → Service accounts →
//      "Generate new private key" → save the JSON as:
//        functions/scripts/serviceAccount.json   (git-ignored)
//   2. From the functions/ folder:  npm install   (already done)
//
// Usage (run from the functions/ folder):
//   node scripts/set-admin.js <email> [admin|user]
//
// The target user must sign out/in (or the app calls getIdToken(true)) to pick
// up the new claim.
const path = require("path");
const admin = require("firebase-admin");

const keyPath = path.join(__dirname, "serviceAccount.json");
let serviceAccount;
try {
  serviceAccount = require(keyPath);
} catch (_) {
  console.error(
    `Missing service account key at:\n  ${keyPath}\n` +
      "Download it from the Firebase console (Project settings → Service " +
      "accounts → Generate new private key)."
  );
  process.exit(1);
}

const email = process.argv[2];
const role = process.argv[3] || "admin";
if (!email) {
  console.error("Usage: node scripts/set-admin.js <email> [admin|user]");
  process.exit(1);
}
if (role !== "admin" && role !== "user") {
  console.error("role must be 'admin' or 'user'");
  process.exit(1);
}

admin.initializeApp({credential: admin.credential.cert(serviceAccount)});

(async () => {
  const user = await admin.auth().getUserByEmail(email);
  await admin.auth().setCustomUserClaims(user.uid, {role});
  await admin
    .firestore()
    .collection("users")
    .doc(user.uid)
    .set({role}, {merge: true});
  console.log(
    `OK: set role='${role}' for ${email} (uid=${user.uid}).\n` +
      "They must sign out and back in to pick up the new role."
  );
  process.exit(0);
})().catch((err) => {
  console.error("Failed:", err.message || err);
  process.exit(1);
});
