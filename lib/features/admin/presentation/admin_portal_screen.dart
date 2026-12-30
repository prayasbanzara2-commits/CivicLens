import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../account/data/user_repository.dart';
import '../../auth/data/auth_service.dart';
import '../../auth/models/app_user.dart';

class AdminPortalScreen extends StatefulWidget {
  const AdminPortalScreen({
    super.key,
    required this.profile,
    this.userRepository,
    this.authService,
  });

  final AppUser profile;
  final UserRepository? userRepository;
  final AuthService? authService;

  @override
  State<AdminPortalScreen> createState() => _AdminPortalScreenState();
}

class _AdminPortalScreenState extends State<AdminPortalScreen> {
  late final UserRepository _userRepository =
      widget.userRepository ?? UserRepository();
  late final AuthService _authService = widget.authService ?? AuthService();

  late final Stream<List<AppUser>> _usersStream;
  late final Stream<int> _pendingCountStream;

  @override
  void initState() {
    super.initState();
    _usersStream = _userRepository.watchAllUsers();
    _pendingCountStream = _userRepository.watchPendingReportCount();
  }

  Future<void> _handleSignOut() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _authService.signOut();
    } catch (_) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            "Couldn't log out. Please try again.",
            style: TextStyle(color: AppColors.error, fontSize: 13),
          ),
        ),
      );
    }
  }

  Future<void> _handleChangeRole(AppUser user) async {
    final messenger = ScaffoldMessenger.of(context);
    final promoting = user.role != UserRole.admin;
    final nextRole = promoting ? UserRole.admin : UserRole.user;
    final displayName =
        user.fullName.trim().isEmpty ? user.email : user.fullName.trim();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.border),
        ),
        title: Text(
          promoting ? 'Make admin?' : 'Remove admin access?',
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          promoting
              ? '$displayName will be able to access the Admin Console and manage accounts.'
              : '$displayName will be changed back to a regular commuter account.',
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 13,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  promoting ? AppColors.primary : AppColors.surfaceRaised,
              foregroundColor:
                  promoting ? AppColors.onPrimary : AppColors.textPrimary,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: Text(
              promoting ? 'Make admin' : 'Remove admin',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await _userRepository.setRole(user.uid, nextRole);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            promoting
                ? '$displayName is now an admin.'
                : '$displayName is now a commuter.',
          ),
        ),
      );
    } catch (_) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            "Couldn't update the user role. Please try again.",
            style: TextStyle(color: AppColors.error, fontSize: 13),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: StreamBuilder<List<AppUser>>(
          stream: _usersStream,
          builder: (context, usersSnapshot) {
            final users = usersSnapshot.data ?? const <AppUser>[];
            final adminCount =
                users.where((u) => u.role == UserRole.admin).length;

            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _AdminHeader(
                        fullName: widget.profile.fullName,
                        onSignOut: _handleSignOut,
                      ),
                      const SizedBox(height: 18),
                      StreamBuilder<int>(
                        stream: _pendingCountStream,
                        builder: (context, pendingSnapshot) {
                          final hasUsers = usersSnapshot.hasData;
                          final pending = pendingSnapshot.hasData
                              ? '${pendingSnapshot.data}'
                              : '–';

                          return Row(
                            children: [
                              Expanded(
                                child: _MetricCard(
                                  label: 'Total Users',
                                  value: hasUsers ? '${users.length}' : '–',
                                  caption: 'Registered',
                                  valueColor: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _MetricCard(
                                  label: 'Pending Reports',
                                  value: pending,
                                  caption: 'Awaiting review',
                                  valueColor: AppColors.primary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _MetricCard(
                                  label: 'Admins',
                                  value: hasUsers ? '$adminCount' : '–',
                                  caption: 'Authorised',
                                  valueColor: AppColors.success,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 18),
                      const _VerifyReportsSection(),
                      const SizedBox(height: 18),
                      const Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Manage User Accounts',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.group_outlined,
                            color: AppColors.textMuted,
                            size: 21,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _UsersTableCard(
                        snapshot: usersSnapshot,
                        currentUid: widget.profile.uid,
                        onChangeRole: _handleChangeRole,
                      ),
                      if (usersSnapshot.hasData) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Showing ${users.length} users',
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _AdminHeader extends StatelessWidget {
  const _AdminHeader({
    required this.fullName,
    required this.onSignOut,
  });

  final String fullName;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final name = fullName.trim().isEmpty ? 'Admin' : fullName.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'CIVICLENS / ADMIN CONSOLE',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.primary,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.6,
                ),
              ),
            ),
            IconButton(
              onPressed: onSignOut,
              tooltip: 'Log out',
              icon: const Icon(
                Icons.logout,
                color: AppColors.textMuted,
                size: 20,
              ),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Admin overview',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 28,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.8,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Signed in as $name',
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.caption,
    required this.valueColor,
  });

  final String label;
  final String value;
  final String caption;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 10,
            ),
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                color: valueColor,
                fontSize: 25,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textSubtle,
              fontSize: 9,
            ),
          ),
        ],
      ),
    );
  }
}

class _VerifyReportsSection extends StatelessWidget {
  const _VerifyReportsSection();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: const BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(10),
              topRight: Radius.circular(10),
            ),
            border: Border(
              bottom: BorderSide(color: AppColors.primary, width: 2),
            ),
          ),
          child: const Row(
            children: [
              Icon(
                Icons.fact_check_outlined,
                color: AppColors.primary,
                size: 19,
              ),
              SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Verify Reports & Award Points',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // TODO: report verification arrives with the hazard reports feature.
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: const Text(
            'No reports waiting for review.',
            style: TextStyle(
              color: AppColors.textMuted,
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }
}

class _UsersTableCard extends StatelessWidget {
  const _UsersTableCard({
    required this.snapshot,
    required this.currentUid,
    required this.onChangeRole,
  });

  final AsyncSnapshot<List<AppUser>> snapshot;
  final String currentUid;
  final ValueChanged<AppUser> onChangeRole;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            color: AppColors.surfaceRaised,
            child: const Row(
              children: [
                Expanded(
                  child: Text(
                    'USER',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                SizedBox(
                  width: 48,
                  child: Text(
                    'POINTS',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                SizedBox(
                  width: 96,
                  child: Text(
                    'ROLE',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (snapshot.hasError)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                "Couldn't load accounts.",
                style: TextStyle(color: AppColors.error, fontSize: 13),
              ),
            )
          else if (!snapshot.hasData)
            const Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          else if (snapshot.data!.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'No accounts found.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13),
              ),
            )
          else
            for (final user in snapshot.data!)
              _UserTableRow(
                user: user,
                isSelf: user.uid == currentUid,
                onChangeRole: () => onChangeRole(user),
              ),
        ],
      ),
    );
  }
}

class _UserTableRow extends StatelessWidget {
  const _UserTableRow({
    required this.user,
    required this.isSelf,
    required this.onChangeRole,
  });

  final AppUser user;
  final bool isSelf;
  final VoidCallback onChangeRole;

  @override
  Widget build(BuildContext context) {
    final isBlocked = user.accountStatus == 'blocked';
    final isAdmin = user.role == UserRole.admin;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: AppColors.border),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.fullName.isEmpty ? 'CivicLens User' : user.fullName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  user.email,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSubtle,
                    fontSize: 10,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isBlocked ? '● Blocked' : '● Active',
                  style: TextStyle(
                    color: isBlocked ? AppColors.error : AppColors.success,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 48,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${user.rewardPoints}',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Text(
                  'Pts',
                  style: TextStyle(
                    color: AppColors.textSubtle,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 96,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isAdmin
                        ? AppColors.primarySoft
                        : AppColors.surfaceRaised,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isAdmin ? AppColors.primary : AppColors.border,
                    ),
                  ),
                  child: Text(
                    user.role,
                    style: TextStyle(
                      color: isAdmin ? AppColors.primary : AppColors.textMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (!isSelf) ...[
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: onChangeRole,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor:
                          isAdmin ? AppColors.error : AppColors.primary,
                    ),
                    child: Text(
                      isAdmin ? 'Remove admin' : 'Make admin',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
