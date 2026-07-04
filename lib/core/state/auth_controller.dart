import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../services/auth_service.dart';
import '../services/user_repository.dart';

/// High-level auth state the UI routes on.
enum AuthStatus {
  /// Still resolving the initial auth state (show a splash).
  unknown,

  /// No user signed in — show login/register.
  signedOut,

  /// Signed in and the profile (role) has loaded — show the app.
  signedIn,

  /// Signed in, but the profile doc couldn't be loaded/created (Firestore error
  /// or missing doc). Show a retry screen instead of an inescapable splash.
  profileError,
}

/// Bridges [AuthService] (Firebase auth) and [UserRepository] (the profile doc)
/// into a single listenable the app can route on.
class AuthController extends ChangeNotifier {
  AuthController({AuthService? authService, UserRepository? userRepository})
    : _auth = authService ?? AuthService(),
      _users = userRepository ?? UserRepository() {
    _authSub = _auth.authStateChanges().listen(_onAuthChanged);
  }

  final AuthService _auth;
  final UserRepository _users;

  StreamSubscription<User?>? _authSub;
  StreamSubscription<AppUser?>? _profileSub;

  /// Monotonic guard: each auth-state change bumps this so a slow, superseded
  /// handler (or its profile stream) can detect it's stale and bail out. Without
  /// it, rapid sign-out/in could leak a subscription and resurrect old state.
  int _generation = 0;

  /// Name captured during registration, consumed when the profile doc is first
  /// created (auth state fires before `updateDisplayName` completes).
  String? _pendingName;

  /// Tracks the last known role so we can force an ID-token refresh when it
  /// changes (Firestore rules read the claim, not the mirrored doc field).
  UserRole? _lastRole;

  AuthStatus _status = AuthStatus.unknown;
  AuthStatus get status => _status;

  AppUser? _profile;
  AppUser? get profile => _profile;

  bool get isAdmin => _profile?.isAdmin ?? false;

  AuthService get service => _auth;

  Future<void> _onAuthChanged(User? user) async {
    final gen = ++_generation;
    await _profileSub?.cancel();
    _profileSub = null;

    if (user == null) {
      _profile = null;
      _lastRole = null;
      _pendingName = null;
      _setStatus(AuthStatus.signedOut);
      return;
    }

    // Ensure a profile doc exists (first login after register). Failures here
    // are non-fatal: we still attach the watcher below, which surfaces a proper
    // error state rather than leaving the app stuck on a splash.
    try {
      await _users.ensureProfile(
        AppUser(
          uid: user.uid,
          name: user.displayName ?? _pendingName ?? _nameFromEmail(user.email),
          email: user.email ?? '',
          role: UserRole.user,
        ),
      );
    } catch (e) {
      debugPrint('ensureProfile failed: $e');
    }
    _pendingName = null;
    if (gen != _generation) return; // superseded by a newer auth event

    _profileSub = _users
        .watchUser(user.uid)
        .listen(
          (profile) => _onProfile(gen, profile),
          onError: (Object e) {
            if (gen != _generation) return;
            debugPrint('profile stream error: $e');
            _setStatus(AuthStatus.profileError);
          },
        );
  }

  Future<void> _onProfile(int gen, AppUser? profile) async {
    if (gen != _generation) return;
    if (profile == null) {
      _profile = null;
      _setStatus(AuthStatus.profileError);
      return;
    }
    // When the role changes (e.g. just promoted to admin), force a token refresh
    // so the custom claim Firestore rules depend on matches the doc role.
    if (_lastRole != null && _lastRole != profile.role) {
      try {
        await _auth.currentUser?.getIdToken(true);
      } catch (e) {
        debugPrint('token refresh failed: $e');
      }
      if (gen != _generation) return;
    }
    _lastRole = profile.role;
    _profile = profile;
    _setStatus(AuthStatus.signedIn);
  }

  /// Retry loading the profile after a [AuthStatus.profileError].
  Future<void> retryProfile() async {
    _setStatus(AuthStatus.unknown);
    await _onAuthChanged(_auth.currentUser);
  }

  String _nameFromEmail(String? email) {
    if (email == null || email.isEmpty) return 'User';
    return email.split('@').first;
  }

  void _setStatus(AuthStatus status) {
    _status = status;
    notifyListeners();
  }

  /// Sign in with email/password. Throws [FirebaseAuthException] on failure so
  /// the UI can surface a message.
  Future<void> signIn({required String email, required String password}) async {
    await _auth.signIn(email: email, password: password);
  }

  /// Register, set the display name, and let [_onAuthChanged] create the profile
  /// with [name] via [_pendingName]. Clears [_pendingName] if registration
  /// fails, so a stale name can't leak onto a different account later.
  Future<void> register({
    required String name,
    required String email,
    required String password,
  }) async {
    _pendingName = name.trim();
    try {
      final cred = await _auth.register(email: email, password: password);
      await cred.user?.updateDisplayName(name.trim());
    } catch (e) {
      _pendingName = null;
      rethrow;
    }
  }

  Future<void> signOut() => _auth.signOut();

  @override
  void dispose() {
    _authSub?.cancel();
    _profileSub?.cancel();
    super.dispose();
  }
}
