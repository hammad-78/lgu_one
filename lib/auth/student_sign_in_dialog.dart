import 'dart:ui';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:lgu_one/auth/google_sign_in_button.dart';
import 'package:lgu_one/auth/student_auth_service.dart';

/// Frosted-glass dialog asking the student to sign in with their LGU Google
/// account. Signs in itself and returns the student, or null if they close it.
Future<User?> showStudentSignInDialog(
  BuildContext context, {
  required String title,
  required String message,
}) {
  return showGeneralDialog<User?>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.25),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) =>
        _StudentSignInDialog(title: title, message: message),
    transitionBuilder: (_, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween(begin: 0.94, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _StudentSignInDialog extends StatefulWidget {
  final String title;
  final String message;

  const _StudentSignInDialog({required this.title, required this.message});

  @override
  State<_StudentSignInDialog> createState() => _StudentSignInDialogState();
}

class _StudentSignInDialogState extends State<_StudentSignInDialog> {
  bool _loading = false;
  String? _error;

  Future<void> _signIn() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Null when the student closed the account picker: stay open.
      final user = await StudentAuthService.instance.signInWithGoogle();
      if (user != null && mounted) Navigator.pop(context, user);
    } on StudentAuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not sign in. Try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // Light mode gets whiter glass and black text so it stays readable.
    final onGlass = isDark ? Colors.white : Colors.black;
    final glassTop = Colors.white.withValues(alpha: isDark ? 0.22 : 0.70);
    final glassBottom = Colors.white.withValues(alpha: isDark ? 0.08 : 0.50);
    final supported = StudentAuthService.instance.isSupported;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Material(
            type: MaterialType.transparency,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [glassTop, glassBottom],
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(
                        alpha: isDark ? 0.35 : 0.80,
                      ),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: onGlass.withValues(
                              alpha: isDark ? 0.18 : 0.06,
                            ),
                          ),
                          child: Icon(
                            Icons.lock_outline_rounded,
                            color: onGlass,
                            size: 28,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        widget.title,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: onGlass,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        widget.message,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: onGlass.withValues(alpha: 0.85),
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 24),
                      GoogleSignInButton(
                        loading: _loading,
                        onPressed: (_loading || !supported) ? null : _signIn,
                      ),
                      if (_error != null || !supported) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error ??
                              'Google sign-in is not available on this '
                                  'platform yet.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: isDark
                                ? const Color(0xFFFFB4AB)
                                : const Color(0xFFB3261E),
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                      TextButton(
                        onPressed: _loading
                            ? null
                            : () => Navigator.pop(context),
                        style: TextButton.styleFrom(
                          foregroundColor: onGlass.withValues(alpha: 0.8),
                        ),
                        child: const Text('Not now'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
