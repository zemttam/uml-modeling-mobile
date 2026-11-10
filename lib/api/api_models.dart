// Response shapes mirroring the used subset of frontend/src/lib/api.ts.

class Project {
  final String id;
  final String name;
  final String ownerId;
  final String createdAt;

  const Project({
    required this.id,
    required this.name,
    required this.ownerId,
    required this.createdAt,
  });

  factory Project.fromJson(Map<String, dynamic> json) => Project(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        ownerId: json['ownerId'] as String? ?? '',
        createdAt: json['createdAt'] as String? ?? '',
      );
}

class AuthResponse {
  final bool ok;
  final int status;
  final String? message;
  final String? username;
  final String? lastOpenedProjectId;
  final String? token;

  const AuthResponse({
    required this.ok,
    required this.status,
    this.message,
    this.username,
    this.lastOpenedProjectId,
    this.token,
  });

  factory AuthResponse.fromJson(Map<String, dynamic> json, int status) =>
      AuthResponse(
        ok: status >= 200 && status < 300,
        status: status,
        message: json['message'] as String?,
        username: json['username'] as String?,
        lastOpenedProjectId: json['lastOpenedProjectId'] as String?,
        token: json['token'] as String?,
      );
}

class ProjectResponse {
  final bool ok;
  final int status;
  final String? message;
  final String? id;
  final String? name;

  const ProjectResponse({
    required this.ok,
    required this.status,
    this.message,
    this.id,
    this.name,
  });

  factory ProjectResponse.fromJson(Map<String, dynamic> json, int status) =>
      ProjectResponse(
        ok: status >= 200 && status < 300,
        status: status,
        message: json['message'] as String?,
        id: json['id'] as String?,
        name: json['name'] as String?,
      );
}

class ProjectListResponse {
  final bool ok;
  final int status;
  final String? message;
  final List<Project> projects;

  const ProjectListResponse({
    required this.ok,
    required this.status,
    this.message,
    this.projects = const [],
  });

  factory ProjectListResponse.fromJson(Map<String, dynamic> json, int status) =>
      ProjectListResponse(
        ok: status >= 200 && status < 300,
        status: status,
        message: json['message'] as String?,
        projects: (json['projects'] as List<dynamic>? ?? const [])
            .map((p) => Project.fromJson(p as Map<String, dynamic>))
            .toList(),
      );
}
