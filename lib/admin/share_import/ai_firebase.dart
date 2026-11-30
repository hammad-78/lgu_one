import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Gemini runs in a separate, billing-free Firebase project (lgu-one-ai) so
/// it stays on the Gemini Developer API free tier. The main project is on
/// Blaze, which would put Gemini on the paid, prepaid-credit tier.
class AiFirebase {
  AiFirebase._();

  static const _name = 'gemini-ai';

  /// The LGU Portal app (com.lgu.portal) in lgu-one-ai. AI is only used by
  /// the portal; the student app has no admin screens.
  static const _android = FirebaseOptions(
    apiKey: 'AIzaSyB2kYHSP848ZCVeNSlSNF1e0RMjSA7LDzk',
    appId: '1:293340814827:android:eac956cad76d7dcfef4dae',
    messagingSenderId: '293340814827',
    projectId: 'lgu-one-ai',
    storageBucket: 'lgu-one-ai.firebasestorage.app',
  );

  static Future<FirebaseApp>? _app;

  /// App Check debug token registered for LGU Portal in lgu-one-ai (App
  /// Check > Apps > Manage debug tokens). Supplied at build time from the
  /// gitignored portal_secrets.json:
  ///   --dart-define-from-file=portal_secrets.json
  /// The portal is installed by hand, not from Play, so Play Integrity can't
  /// vouch for it.
  static const _debugToken = String.fromEnvironment(
    'PORTAL_APPCHECK_DEBUG_TOKEN',
  );

  /// The Firebase app for the AI project, with App Check active. Firebase
  /// requires App Check for AI Logic: the build's debug token when there is
  /// one, otherwise a debug token logged by debug builds, or Play Integrity.
  static Future<FirebaseApp> get app => _app ??= _init();

  static Future<FirebaseApp> _init() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw UnsupportedError('AI import is only set up for Android.');
    }
    final app = Firebase.apps.any((a) => a.name == _name)
        ? Firebase.app(_name)
        : await Firebase.initializeApp(name: _name, options: _android);
    await FirebaseAppCheck.instanceFor(app: app).activate(
      providerAndroid: _debugToken.isNotEmpty
          ? const AndroidDebugProvider(debugToken: _debugToken)
          : kDebugMode
          ? const AndroidDebugProvider()
          : const AndroidPlayIntegrityProvider(),
    );
    return app;
  }
}
