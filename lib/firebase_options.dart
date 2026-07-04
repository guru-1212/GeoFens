// Generated/updated by `flutterfire configure` for project geofens-8f7fe125.
// Re-run that command to refresh keys or add platforms. These API keys are not
// secrets (they identify the project; access is controlled by Firestore rules
// and Firebase Auth), but this file is app-specific — do not copy across apps.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        throw UnsupportedError(
          'GeoFens targets Android + Web only. Run `flutterfire configure` to '
          'generate options for this platform.',
        );
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDXhBUhNx_orNWHAPD_XVJi7v5GZhLwQW8',
    appId: '1:962751371085:android:5931bb8bd2d94902c10904',
    messagingSenderId: '962751371085',
    projectId: 'geofens-8f7fe125',
    storageBucket: 'geofens-8f7fe125.firebasestorage.app',
  );
  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCDmdBfobWqPQ_0teav4XGCjjf4DzZcF8s',
    appId: '1:962751371085:web:1a9706914f46ae1ac10904',
    messagingSenderId: '962751371085',
    projectId: 'geofens-8f7fe125',
    authDomain: 'geofens-8f7fe125.firebaseapp.com',
    storageBucket: 'geofens-8f7fe125.firebasestorage.app',
  );
}
