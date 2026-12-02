class UserProfile {
  const UserProfile({
    required this.id,
    required this.email,
    this.firstName = '',
    this.lastName = '',
    this.phoneNumber = '',
    this.staffNumber,
    this.active = true,
    this.groups = const [],
    this.permissions = const {},
  });
  final String id;
  final String email;
  final String firstName;
  final String lastName;
  final String phoneNumber;
  final String? staffNumber;
  final bool active;
  final List<String> groups;
  final Set<String> permissions;
  String get displayName =>
      [
        firstName,
        lastName,
      ].where((part) => part.isNotEmpty).join(' ').trim().isEmpty
      ? email
      : [firstName, lastName].where((part) => part.isNotEmpty).join(' ');
  String get initials => firstName.isNotEmpty
      ? '${firstName[0]}${lastName.isEmpty ? '' : lastName[0]}'.toUpperCase()
      : email[0].toUpperCase();
  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
    id: json['id'] as String,
    email: json['email'] as String,
    firstName: json['first_name'] as String? ?? '',
    lastName: json['last_name'] as String? ?? '',
    phoneNumber: json['phone_number'] as String? ?? '',
    staffNumber: json['staff_number'] as String?,
    active: json['is_active'] as bool? ?? false,
    groups: List<String>.unmodifiable(json['groups'] as List? ?? []),
    permissions: Set<String>.unmodifiable(
      List<String>.from(json['permissions'] as List? ?? []),
    ),
  );
}

class WorkspaceAccess {
  const WorkspaceAccess({
    required this.user,
    this.sections = const {},
    this.capabilities = const {},
    this.explicitSensitivePermissions = const {},
    this.apiVersion = '1.0.0',
  });
  final UserProfile user;
  final Set<String> sections;
  final Map<String, bool> capabilities;
  final Set<String> explicitSensitivePermissions;
  final String apiVersion;
  bool has(String permission) =>
      user.active && user.permissions.contains(permission);
  bool hasAll(Iterable<String> permissions) => permissions.every(has);
  bool can(String capability) =>
      user.active && capabilities[capability] == true;
  bool permitsAction(Iterable<String> permittedActions, String action) =>
      user.active && permittedActions.contains(action);
  factory WorkspaceAccess.fromJson(Map<String, dynamic> json) =>
      WorkspaceAccess(
        user: UserProfile.fromJson(json['user'] as Map<String, dynamic>),
        sections: Set<String>.unmodifiable(
          List<String>.from(json['effective_sections'] as List? ?? []),
        ),
        capabilities: Map<String, bool>.unmodifiable(
          Map<String, bool>.from(json['capabilities'] as Map? ?? {}),
        ),
        explicitSensitivePermissions: Set<String>.unmodifiable(
          List<String>.from(
            json['explicit_sensitive_permissions'] as List? ?? [],
          ),
        ),
        apiVersion: json['api_version'] as String? ?? '1.0.0',
      );
  WorkspaceAccess withUser(UserProfile user) => WorkspaceAccess(
    user: user,
    sections: sections,
    capabilities: capabilities,
    explicitSensitivePermissions: explicitSensitivePermissions,
    apiVersion: apiVersion,
  );
}
