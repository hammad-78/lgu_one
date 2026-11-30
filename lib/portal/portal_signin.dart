import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:lgu_one/auth/google_client.dart';
import 'package:lgu_one/utils/web_layout.dart';

/// The one sign-in for the web portal. Admins and Venture Hub society
/// accounts use the same form; the portal gate decides where they land.
class PortalSignInScreen extends StatefulWidget {
  /// Shown above the form, e.g. after an account without access was
  /// signed out.
  final String? notice;
  const PortalSignInScreen({super.key, this.notice});

  static Future<void>? _googleInit;

  /// Forgets the Google account on the phone too, so the next Google
  /// sign-in shows the account picker again.
  static Future<void> signOutGoogle() async {
    if (kIsWeb) return;
    try {
      await (_googleInit ??= GoogleSignIn.instance.initialize(
        serverClientId: kGoogleServerClientId,
      ));
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
  }

  @override
  State<PortalSignInScreen> createState() => _PortalSignInScreenState();
}

class _PortalSignInScreenState extends State<PortalSignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() signIn) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await signIn();
      // On success the portal gate swaps this screen for the right portal.
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _authError(e.code));
    } catch (e) {
      if (mounted) setState(() => _error = 'Sign-in failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signInWithEmail() async {
    if (!_formKey.currentState!.validate()) return;
    await _run(
      () => FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _email.text.trim(),
        password: _password.text,
      ),
    );
  }

  /// Popup on the web; the phone's Google account picker in the Android app.
  Future<void> _signInWithGoogle() => _run(() async {
    if (kIsWeb) {
      final provider = GoogleAuthProvider()
        ..setCustomParameters({'prompt': 'select_account'});
      await FirebaseAuth.instance.signInWithPopup(provider);
      return;
    }
    try {
      await (PortalSignInScreen._googleInit ??= GoogleSignIn.instance
          .initialize(serverClientId: kGoogleServerClientId));
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) {
        throw FirebaseAuthException(code: 'missing-id-token');
      }
      await FirebaseAuth.instance.signInWithCredential(
        GoogleAuthProvider.credential(idToken: idToken),
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        throw FirebaseAuthException(code: 'popup-closed-by-user');
      }
      throw FirebaseAuthException(code: 'google-${e.code.name}');
    }
  });

  static String _authError(String code) => switch (code) {
    'user-not-found' ||
    'invalid-credential' ||
    'wrong-password' => 'Invalid email or password.',
    'too-many-requests' => 'Too many attempts. Try again later.',
    'popup-closed-by-user' ||
    'cancelled-popup-request' => 'Google sign-in was cancelled.',
    'unauthorized-domain' =>
      'Google sign-in is not enabled for this site yet. Use email and '
          'password, or ask an admin to authorise this domain.',
    _ => 'Sign-in failed ($code).',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = isWideWeb(context);

    final form = SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: _formKey,
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!wide) ...[
                      Icon(
                        Icons.admin_panel_settings,
                        size: 64,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(height: 12),
                    ],
                    Text(
                      'LGU Connect Portal',
                      textAlign: wide ? TextAlign.start : TextAlign.center,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'For admins and Venture Hub society accounts.',
                      textAlign: wide ? TextAlign.start : TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.7,
                        ),
                      ),
                    ),
                    if (widget.notice != null) ...[
                      const SizedBox(height: 20),
                      _Notice(text: widget.notice!),
                    ],
                    const SizedBox(height: 28),
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.email_outlined),
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Enter email'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _password,
                      obscureText: _obscure,
                      autofillHints: const [AutofillHints.password],
                      onFieldSubmitted: (_) => _signInWithEmail(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: _obscure ? 'Show password' : 'Hide password',
                          icon: Icon(
                            _obscure ? Icons.visibility : Icons.visibility_off,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) =>
                          (v == null || v.isEmpty) ? 'Enter password' : null,
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 16),
                      Text(
                        _error!,
                        style: TextStyle(
                          color: theme.colorScheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: _loading ? null : _signInWithEmail,
                        child: _loading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Sign in'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: _loading ? null : _signInWithGoogle,
                        icon: const Icon(Icons.account_circle_outlined),
                        label: const Text('Continue with Google'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return Scaffold(
      body: wide
          ? Row(
              children: [
                Expanded(flex: 5, child: _brandPanel(context)),
                Expanded(flex: 4, child: form),
              ],
            )
          : form,
    );
  }

  /// Left half of the wide sign-in screen: what the portal is for.
  Widget _brandPanel(BuildContext context) {
    final theme = Theme.of(context);
    const onHero = Colors.white;
    return Container(
      margin: const EdgeInsets.all(24),
      padding: const EdgeInsets.all(48),
      decoration: webHeroDecoration(context),
      alignment: Alignment.bottomLeft,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.admin_panel_settings, size: 64, color: onHero),
          const SizedBox(height: 24),
          Text(
            'LGU Connect Portal',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontSize: 40,
              height: 1.1,
              fontWeight: FontWeight.w800,
              color: onHero,
            ),
          ),
          const SizedBox(height: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Text(
              'Admins publish news, jobs, events and societies and review '
              'student posts. Venture Hub societies see the ideas students '
              'send and give them meeting times.',
              style: theme.textTheme.bodyLarge?.copyWith(
                fontSize: 17,
                height: 1.55,
                color: onHero.withValues(alpha: 0.85),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  final String text;
  const _Notice({required this.text});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.block, color: scheme.onErrorContainer, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(color: scheme.onErrorContainer)),
          ),
        ],
      ),
    );
  }
}
