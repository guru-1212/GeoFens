import 'package:firebase_core/firebase_core.dart';

import '../../firebase_options.dart';

/// Initializes Firebase for the current platform. Call once, early in `main()`,
/// after `WidgetsFlutterBinding.ensureInitialized()`.
Future<void> initializeFirebase() async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}
