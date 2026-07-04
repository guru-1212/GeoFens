import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_user.dart';
import '../state/auth_controller.dart';
import '../widgets/theme_toggle_button.dart';
import 'auth_screen.dart';

/// Routes on auth state: splash while resolving, [AuthScreen] when signed out,
/// and [signedInBuilder] once the profile (role) has loaded.
///
/// Set [requireAdmin] on the web dashboard so employees who sign in there get a
/// clear "not authorized" screen instead of the admin UI.
class AuthGate extends StatelessWidget {
  const AuthGate({
    super.key,
    required this.title,
    required this.signedInBuilder,
    this.requireAdmin = false,
  });

  final String title;
  final Widget Function(BuildContext context, AppUser user) signedInBuilder;
  final bool requireAdmin;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    switch (auth.status) {
      case AuthStatus.unknown:
        return const _Splash();
      case AuthStatus.signedOut:
        return AuthScreen(title: title);
      case AuthStatus.profileError:
        return _ProfileError(
          onRetry: auth.retryProfile,
          onSignOut: auth.signOut,
        );
      case AuthStatus.signedIn:
        final profile = auth.profile;
        if (profile == null) {
          return _ProfileError(
            onRetry: auth.retryProfile,
            onSignOut: auth.signOut,
          );
        }
        if (requireAdmin && !profile.isAdmin) {
          return _AccessDenied(onSignOut: auth.signOut);
        }
        return signedInBuilder(context, profile);
    }
  }
}

class _ProfileError extends StatelessWidget {
  const _ProfileError({required this.onRetry, required this.onSignOut});

  final Future<void> Function() onRetry;
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.cloud_off_outlined, size: 56, color: scheme.error),
                const SizedBox(height: 16),
                Text(
                  "Couldn't load your profile",
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Check your connection and try again.',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
                const SizedBox(height: 8),
                TextButton(onPressed: onSignOut, child: const Text('Sign out')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

class _AccessDenied extends StatelessWidget {
  const _AccessDenied({required this.onSignOut});

  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('GeoFens Admin'),
        actions: const [ThemeToggleButton(), SizedBox(width: 8)],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_person_outlined, size: 56, color: scheme.error),
                const SizedBox(height: 16),
                Text(
                  'Admin access only',
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'This dashboard is for administrators. Your account is a '
                  'standard user — please use the mobile app.',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: onSignOut,
                  icon: const Icon(Icons.logout),
                  label: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
