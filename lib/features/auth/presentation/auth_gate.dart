import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../account/data/user_repository.dart';
import '../../admin/presentation/admin_portal_screen.dart';
import '../../home/presentation/home_shell.dart';
import '../data/auth_service.dart';
import '../models/app_user.dart';
import 'auth_screen.dart';

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _LoadingView();
        }
        final user = snapshot.data;
        if (user == null) {
          return const AuthScreen();
        }
        return _ProfileGate(key: ValueKey(user.uid), uid: user.uid);
      },
    );
  }
}

class _ProfileGate extends StatefulWidget {
  const _ProfileGate({super.key, required this.uid});

  final String uid;

  @override
  State<_ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends State<_ProfileGate> {
  final _userRepository = UserRepository();
  final _authService = AuthService();
  late final Stream<AppUser?> _profileStream;

  @override
  void initState() {
    super.initState();
    _profileStream = _userRepository.watchProfile(widget.uid);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AppUser?>(
      stream: _profileStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _StatusMessageView(
            icon: Icons.error_outline,
            title: "Couldn't load your profile",
            message: 'Please check your connection or sign out and try again.',
            actionLabel: 'Sign out',
            onAction: _authService.signOut,
          );
        }

        final profile = snapshot.data;
        if (snapshot.connectionState == ConnectionState.waiting ||
            profile == null) {
          return _LoadingView(
            message: 'Setting up your account…',
            onSignOut: _authService.signOut,
          );
        }

        if (profile.accountStatus == 'blocked') {
          return _StatusMessageView(
            icon: Icons.block,
            title: 'Account blocked',
            message:
                'This account has been blocked. Contact an admin if you think this is a mistake.',
            actionLabel: 'Sign out',
            onAction: _authService.signOut,
          );
        }

        if (profile.role == UserRole.admin) {
          return AdminPortalScreen(profile: profile);
        }

        return HomeShell(profile: profile);
      },
    );
  }
}

class _LoadingView extends StatelessWidget {
  const _LoadingView({this.message, this.onSignOut});

  final String? message;
  final VoidCallback? onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(color: AppColors.primary),
              if (message != null) ...[
                const SizedBox(height: 16),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 13,
                  ),
                ),
              ],
              if (onSignOut != null) ...[
                const SizedBox(height: 20),
                TextButton(
                  onPressed: onSignOut,
                  child: const Text('Sign out'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusMessageView extends StatelessWidget {
  const _StatusMessageView({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: AppColors.error, size: 40),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              OutlinedButton(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.border),
                ),
                child: Text(actionLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
