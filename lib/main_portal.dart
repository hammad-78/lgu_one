import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lgu_one/admin/admin_home.dart';
import 'package:lgu_one/admin/share_import/share_intake.dart';
import 'package:lgu_one/esociety/esociety_portal_screen.dart';
import 'package:lgu_one/firebase_options.dart';
import 'package:lgu_one/portal/portal_notifications.dart';
import 'package:lgu_one/portal/portal_role.dart';
import 'package:lgu_one/portal/portal_signin.dart';
import 'package:lgu_one/theme.dart';

/// Portal for admins and Venture Hub society accounts, apart from the
/// student app:
///   web:     flutter build web -t lib/main_portal.dart --output build/portal
///   Android: flutter build apk --flavor portal -t lib/main_portal.dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: _portalFirebaseOptions());

  // Admins share WhatsApp posts into the Android app to publish them.
  ShareIntake.start();

  runApp(const PortalApp());
}

/// The Android portal is its own Firebase app (com.lgu.portal), so it needs
/// its own app id; everything else matches the student app's options.
FirebaseOptions _portalFirebaseOptions() {
  final base = DefaultFirebaseOptions.currentPlatform;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return base.copyWith(
      appId: '1:100691841842:android:7e00fcabcd560527117d2b',
    );
  }
  return base;
}

class PortalApp extends StatefulWidget {
  const PortalApp({super.key});

  @override
  State<PortalApp> createState() => _PortalAppState();
}

class _PortalAppState extends State<PortalApp> {
  final ThemeController _themeController = ThemeController();

  @override
  void initState() {
    super.initState();
    _themeController.load();
  }

  @override
  void dispose() {
    _themeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return InheritedThemeController(
      controller: _themeController,
      child: AnimatedBuilder(
        animation: _themeController,
        builder: (context, _) => MaterialApp(
          navigatorKey: appNavigatorKey,
          debugShowCheckedModeBanner: false,
          title: 'LGU Connect Portal',
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: _themeController.themeMode,
          home: const PortalGate(),
        ),
      ),
    );
  }
}

/// Follows the Firebase session, so a page refresh goes straight back to
/// the signed-in account's portal. Resolves the role once per account.
class PortalGate extends StatefulWidget {
  const PortalGate({super.key});

  @override
  State<PortalGate> createState() => _PortalGateState();
}

class _PortalGateState extends State<PortalGate> {
  String? _resolvedUid;
  Future<PortalRole>? _role;

  /// Why the last account was signed out, shown on the sign-in screen.
  String? _notice;

  Future<PortalRole> _roleFor(User user) {
    if (_resolvedUid != user.uid || _role == null) {
      _resolvedUid = user.uid;
      _role = PortalRoleResolver.resolve(user);
    }
    return _role!;
  }

  Future<void> _signOut() async {
    setState(() {
      _notice = null;
      _role = null;
      _resolvedUid = null;
    });
    await PortalNotifications.stop();
    await PortalSignInScreen.signOutGoogle();
    await FirebaseAuth.instance.signOut();
  }

  /// Signs out an account that has no portal, once, after this frame.
  void _deny(User user) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != user.uid) {
        return;
      }
      final who = user.email ?? 'This account';
      setState(() {
        _notice = '$who has no portal access, so it was signed out.';
        _role = null;
        _resolvedUid = null;
      });
      await PortalSignInScreen.signOutGoogle();
      await FirebaseAuth.instance.signOut();
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, auth) {
        if (auth.connectionState == ConnectionState.waiting) {
          return const _Loading();
        }
        final user = auth.data;
        if (user == null) {
          _role = null;
          _resolvedUid = null;
          return PortalSignInScreen(notice: _notice);
        }

        return FutureBuilder<PortalRole>(
          future: _roleFor(user),
          builder: (context, role) {
            if (role.hasError) {
              return _RoleError(
                error: role.error!,
                onRetry: () => setState(() => _role = null),
                onSignOut: _signOut,
              );
            }
            if (role.connectionState != ConnectionState.done) {
              return const _Loading();
            }
            return switch (role.data!) {
              final AdminRole admin => _withAlerts(
                user.uid,
                _withShares(
                  AdminHome(
                    key: ValueKey(user.uid),
                    admin: admin,
                    onSignOut: _signOut,
                  ),
                ),
              ),
              final SocietyRole society => _withAlerts(
                user.uid,
                EsocietyPortalScreen(
                  key: ValueKey(user.uid),
                  member: society.member,
                ),
              ),
              NoPortalAccess() => () {
                _deny(user);
                return const _Loading();
              }(),
            };
          },
        );
      },
    );
  }
}

/// Registers this phone for the signed-in account's push alerts.
Widget _withAlerts(String uid, Widget portal) {
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => PortalNotifications.start(uid),
  );
  return portal;
}

/// Opens any post shared into the app once an admin's portal is showing.
Widget _withShares(Widget adminHome) {
  WidgetsBinding.instance.addPostFrameCallback((_) => ShareIntake.markReady());
  return adminHome;
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}

class _RoleError extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;
  final Future<void> Function() onSignOut;

  const _RoleError({
    required this.error,
    required this.onRetry,
    required this.onSignOut,
  });

  @override
  Widget build(BuildContext context) {
    debugPrint('Portal role check failed: $error');
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48),
              const SizedBox(height: 12),
              const Text(
                'Could not check this account\'s access. '
                'Check your connection and try again.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                children: [
                  FilledButton(onPressed: onRetry, child: const Text('Retry')),
                  OutlinedButton(
                    onPressed: onSignOut,
                    child: const Text('Sign out'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
