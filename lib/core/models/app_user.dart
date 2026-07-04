import '../util/date_util.dart';
import '../util/parse.dart';

/// The two roles in the system. `admin` uses the web dashboard and can see all
/// users; `user` (employee) is tracked and sees only their own data.
enum UserRole { admin, user }

UserRole userRoleFromString(String? value) =>
    value == 'admin' ? UserRole.admin : UserRole.user;

String userRoleToString(UserRole role) =>
    role == UserRole.admin ? 'admin' : 'user';

/// A user profile stored at `users/{uid}`.
///
/// `role` here mirrors the Firebase Auth custom claim (the security-critical
/// copy). This field is convenient for UI reads; rules must not trust it for
/// privilege decisions where a claim is available.
class AppUser {
  final String uid;
  final String name;
  final String email;
  final UserRole role;
  final String? fcmToken;
  final bool active;

  /// Peer-model privacy switch: when false the user has paused location
  /// sharing, so the People map hides them and their app won't stream.
  /// Defaults to true (sharing on) when the field is absent.
  final bool shareLocation;
  final DateTime? createdAt;

  const AppUser({
    required this.uid,
    required this.name,
    required this.email,
    required this.role,
    this.fcmToken,
    this.active = true,
    this.shareLocation = true,
    this.createdAt,
  });

  bool get isAdmin => role == UserRole.admin;

  /// Fields written to Firestore. `createdAt` is set by the service layer with a
  /// server timestamp on first write, so it is intentionally omitted here.
  Map<String, dynamic> toMap() => {
    'name': name,
    'email': email,
    'role': userRoleToString(role),
    'fcmToken': fcmToken,
    'active': active,
    'shareLocation': shareLocation,
  };

  factory AppUser.fromMap(String uid, Map<String, dynamic> map) => AppUser(
    uid: uid,
    name: asString(map['name']),
    email: asString(map['email']),
    role: userRoleFromString(map['role'] as String?),
    fcmToken: map['fcmToken'] as String?,
    active: asBool(map['active'], true),
    shareLocation: asBool(map['shareLocation'], true),
    createdAt: parseTimestamp(map['createdAt']),
  );

  AppUser copyWith({
    String? name,
    String? email,
    UserRole? role,
    String? fcmToken,
    bool? active,
    bool? shareLocation,
    DateTime? createdAt,
  }) => AppUser(
    uid: uid,
    name: name ?? this.name,
    email: email ?? this.email,
    role: role ?? this.role,
    fcmToken: fcmToken ?? this.fcmToken,
    active: active ?? this.active,
    shareLocation: shareLocation ?? this.shareLocation,
    createdAt: createdAt ?? this.createdAt,
  );
}
