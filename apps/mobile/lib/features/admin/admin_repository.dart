import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/providers.dart';

class RunningSessionInfo {
  const RunningSessionInfo({
    required this.id,
    required this.code,
    required this.presentationTitle,
    required this.status,
    required this.lecturerName,
    required this.lecturerEmail,
    required this.participantsCount,
    required this.totalSlides,
    this.currentSlideIndex,
    this.startedAt,
  });

  final String id;
  final String code;
  final String presentationTitle;
  final String status;
  final String lecturerName;
  final String lecturerEmail;
  final int participantsCount;
  final int totalSlides;
  final int? currentSlideIndex;
  final DateTime? startedAt;

  factory RunningSessionInfo.fromJson(Map<String, dynamic> j) => RunningSessionInfo(
        id: j['id'] as String,
        code: j['code'] as String,
        presentationTitle: j['presentationTitle'] as String,
        status: j['status'] as String,
        lecturerName: j['lecturerName'] as String,
        lecturerEmail: (j['lecturerEmail'] as String?) ?? '',
        participantsCount: (j['participantsCount'] as num).toInt(),
        totalSlides: (j['totalSlides'] as num).toInt(),
        currentSlideIndex: (j['currentSlideIndex'] as num?)?.toInt(),
        startedAt: j['startedAt'] == null ? null : DateTime.tryParse(j['startedAt'] as String),
      );
}

class AdminOverview {
  const AdminOverview({
    required this.runningSessionsCount,
    required this.waitingSessionsCount,
    required this.liveSessionsCount,
    required this.totalSessionsCount,
    required this.activeStudentsCount,
    required this.totalStudentsCount,
    required this.teachersCount,
    required this.authUsersCount,
    required this.disabledAuthUsersCount,
    required this.presentationsCount,
    required this.adminsCount,
    required this.runningSessions,
  });

  final int runningSessionsCount;
  final int waitingSessionsCount;
  final int liveSessionsCount;
  final int totalSessionsCount;
  final int activeStudentsCount;
  final int totalStudentsCount;
  final int teachersCount;
  final int authUsersCount;
  final int disabledAuthUsersCount;
  final int presentationsCount;
  final int adminsCount;
  final List<RunningSessionInfo> runningSessions;

  factory AdminOverview.fromJson(Map<String, dynamic> j) => AdminOverview(
        runningSessionsCount: (j['runningSessionsCount'] as num).toInt(),
        waitingSessionsCount: (j['waitingSessionsCount'] as num).toInt(),
        liveSessionsCount: (j['liveSessionsCount'] as num).toInt(),
        totalSessionsCount: (j['totalSessionsCount'] as num).toInt(),
        activeStudentsCount: (j['activeStudentsCount'] as num).toInt(),
        totalStudentsCount: (j['totalStudentsCount'] as num).toInt(),
        teachersCount: (j['teachersCount'] as num).toInt(),
        authUsersCount: (j['authUsersCount'] as num).toInt(),
        disabledAuthUsersCount: (j['disabledAuthUsersCount'] as num?)?.toInt() ?? 0,
        presentationsCount: (j['presentationsCount'] as num).toInt(),
        adminsCount: (j['adminsCount'] as num).toInt(),
        runningSessions: (j['runningSessions'] as List<dynamic>)
            .map((e) => RunningSessionInfo.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class AdminTeacherItem {
  const AdminTeacherItem({
    required this.id,
    required this.name,
    required this.email,
    this.avatarUrl,
    required this.presentationsCount,
    required this.activeSessionsCount,
    required this.disabled,
    required this.hasLoginId,
    this.lastSignInAt,
    this.createdAt,
  });

  final String id;
  final String name;
  final String email;
  final String? avatarUrl;
  final int presentationsCount;
  final int activeSessionsCount;
  final bool disabled;
  final bool hasLoginId;
  final String? lastSignInAt;
  final DateTime? createdAt;

  factory AdminTeacherItem.fromJson(Map<String, dynamic> j) => AdminTeacherItem(
        id: j['id'] as String,
        name: j['name'] as String,
        email: j['email'] as String,
        avatarUrl: j['avatarUrl'] as String?,
        presentationsCount: (j['presentationsCount'] as num?)?.toInt() ?? 0,
        activeSessionsCount: (j['activeSessionsCount'] as num?)?.toInt() ?? 0,
        disabled: j['disabled'] == true,
        hasLoginId: j['hasLoginId'] != false,
        lastSignInAt: j['lastSignInAt'] as String?,
        createdAt: j['createdAt'] == null ? null : DateTime.tryParse(j['createdAt'] as String),
      );
}

class AdminAccountItem {
  const AdminAccountItem({
    required this.id,
    required this.name,
    required this.email,
    required this.isMainAdmin,
    this.createdAt,
  });

  final String id;
  final String name;
  final String email;
  final bool isMainAdmin;
  final DateTime? createdAt;

  factory AdminAccountItem.fromJson(Map<String, dynamic> j) => AdminAccountItem(
        id: j['id'] as String,
        name: j['name'] as String,
        email: j['email'] as String,
        isMainAdmin: j['isMainAdmin'] == true || j['role'] == 'main_admin',
        createdAt: j['createdAt'] == null ? null : DateTime.tryParse(j['createdAt'] as String),
      );
}

class AdminRepository {
  AdminRepository(this._api);
  final ApiClient _api;

  Future<AdminOverview> overview() async {
    final res = await _api.get<Map<String, dynamic>>('/admin/overview');
    return AdminOverview.fromJson(res);
  }

  Future<List<AdminTeacherItem>> teachers() async {
    final res = await _api.get<Map<String, dynamic>>('/admin/teachers');
    return (res['teachers'] as List<dynamic>)
        .map((e) => AdminTeacherItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createTeacher({required String name, required String email, required String password}) async {
    await _api.post('/admin/teachers', {'name': name.trim(), 'email': email.trim(), 'password': password});
  }

  Future<void> updateTeacher(
    String id, {
    String? name,
    String? email,
    String? password,
    bool? disabled,
  }) async {
    final body = <String, dynamic>{
      if (name != null) 'name': name.trim(),
      if (email != null) 'email': email.trim(),
      if (password != null && password.isNotEmpty) 'password': password,
      'disabled': ?disabled,
    };
    await _api.patch('/admin/teachers/$id', body);
  }

  Future<void> deleteTeacher(String id) async {
    await _api.delete('/admin/teachers/$id');
  }

  Future<void> endSession(String sessionId) async {
    await _api.post('/admin/sessions/$sessionId/end', {});
  }

  Future<List<AdminAccountItem>> admins() async {
    final res = await _api.get<Map<String, dynamic>>('/admin/admins');
    return (res['admins'] as List<dynamic>)
        .map((e) => AdminAccountItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> addAdmin({required String name, required String email, String? password}) async {
    await _api.post('/admin/admins', {
      'name': name.trim(),
      'email': email.trim(),
      if (password != null && password.isNotEmpty) 'password': password,
    });
  }

  Future<void> removeAdmin(String id) async {
    await _api.delete('/admin/admins/$id');
  }
}

final adminRepoProvider = Provider<AdminRepository>((ref) => AdminRepository(ref.watch(apiClientProvider)));
final adminOverviewProvider = FutureProvider.autoDispose<AdminOverview>((ref) => ref.watch(adminRepoProvider).overview());
final adminTeachersProvider = FutureProvider.autoDispose<List<AdminTeacherItem>>((ref) => ref.watch(adminRepoProvider).teachers());
final adminAdminsProvider = FutureProvider.autoDispose<List<AdminAccountItem>>((ref) => ref.watch(adminRepoProvider).admins());

