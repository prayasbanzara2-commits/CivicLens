import 'package:cloud_firestore/cloud_firestore.dart';

abstract final class UserRole {
  static const String user = 'User';
  static const String admin = 'Admin';
}

class AppUser {
  const AppUser({
    required this.uid,
    required this.fullName,
    required this.email,
    required this.role,
    required this.rewardPoints,
    required this.accountStatus,
  });

  final String uid;
  final String fullName;
  final String email;
  final String role;
  final int rewardPoints;
  final String accountStatus;

  factory AppUser.newCommuter({
    required String uid,
    required String fullName,
    required String email,
  }) {
    return AppUser(
      uid: uid,
      fullName: fullName,
      email: email,
      role: UserRole.user,
      rewardPoints: 0,
      accountStatus: 'active',
    );
  }

  factory AppUser.fromFirestore(String uid, Map<String, dynamic> data) {
    final rawPoints = data['reward_points'];
    return AppUser(
      uid: uid,
      fullName: data['full_name'] as String? ?? '',
      email: data['email'] as String? ?? '',
      role: data['role'] as String? ?? UserRole.user,
      rewardPoints: rawPoints is num ? rawPoints.toInt() : 0,
      accountStatus: data['account_status'] as String? ?? 'active',
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'full_name': fullName,
      'email': email,
      'role': role,
      'reward_points': rewardPoints,
      'account_status': accountStatus,
      'created_at': FieldValue.serverTimestamp(),
    };
  }
}
