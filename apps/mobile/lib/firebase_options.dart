// Firebase settings for the team's project (classplus-0707).
// Android: the "com.classplus.app" app registered in that project (values from its
// google-services.json; Firebase API keys identify the project and are not secrets).
// iOS isn't registered yet: run `flutterfire configure` with access to the project to add it.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) return android;
    throw UnsupportedError(
      'Firebase is only configured for Android so far. Run `flutterfire configure` to add this platform.',
    );
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDzq4qweQ_A7t8bqEl1BlNl_X2DVS1XWKw',
    appId: '1:14744157960:android:2eefc0ba2a0c4fd38776bd',
    messagingSenderId: '14744157960',
    projectId: 'classplus-0707',
    storageBucket: 'classplus-0707.firebasestorage.app',
  );
}
