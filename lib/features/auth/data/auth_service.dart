import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/app_user.dart';

class AuthFailure implements Exception {
  const AuthFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

class AuthService {
  AuthService({FirebaseAuth? auth, FirebaseFirestore? firestore})
      : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  Future<void> registerWithEmail({
    required String fullName,
    required String email,
    required String password,
  }) async {
    final cleanName = fullName.trim();
    final cleanEmail = email.trim();

    UserCredential credential;
    try {
      credential = await _auth.createUserWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapSignUpError(e.code));
    }

    final user = credential.user;
    if (user == null) {
      throw const AuthFailure("Couldn't create your account. Please try again.");
    }

    try {
      await user.updateDisplayName(cleanName);
      final profile = AppUser.newCommuter(
        uid: user.uid,
        fullName: cleanName,
        email: cleanEmail,
      );
      await _firestore
          .collection('users')
          .doc(user.uid)
          .set(profile.toFirestore());
    } on FirebaseException {
      // Remove the auth user so a failed profile write doesn't block retries.
      try {
        await user.delete();
      } catch (_) {
        // Best-effort cleanup; surface the original failure either way.
      }
      throw const AuthFailure("Couldn't create your account. Please try again.");
    }
  }

  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
    required String expectedRole,
  }) async {
    UserCredential credential;
    try {
      credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapLoginError(e.code));
    }

    final user = credential.user;
    if (user == null) {
      throw const AuthFailure("Couldn't log you in. Please try again.");
    }

    AppUser profile;
    try {
      final doc = await _firestore.collection('users').doc(user.uid).get();
      final data = doc.data();
      if (!doc.exists || data == null) {
        await _auth.signOut();
        throw const AuthFailure("We couldn't find your account profile.");
      }
      profile = AppUser.fromFirestore(user.uid, data);
    } on AuthFailure {
      rethrow;
    } on FirebaseException {
      await _auth.signOut();
      throw const AuthFailure("Couldn't log you in. Please try again.");
    }

    if (profile.accountStatus == 'blocked') {
      await _auth.signOut();
      throw const AuthFailure('This account has been blocked.');
    }

    if (expectedRole == UserRole.admin && profile.role != UserRole.admin) {
      await _auth.signOut();
      throw const AuthFailure("This account doesn't have admin access.");
    }

    return profile;
  }

  Future<void> sendPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found') {
        // Don't reveal whether an email is registered.
        return;
      }
      throw AuthFailure(_mapResetError(e.code));
    }
  }

  Future<void> updateFullName(String fullName) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthFailure("You're not signed in.");
    }
    final cleanName = fullName.trim();
    try {
      await _firestore
          .collection('users')
          .doc(user.uid)
          .update({'full_name': cleanName});
      await user.updateDisplayName(cleanName);
    } on FirebaseException {
      throw const AuthFailure("Couldn't update your name. Please try again.");
    }
  }

  Future<void> deleteAccount({required String password}) async {
    final user = _auth.currentUser;
    final email = user?.email;
    if (user == null || email == null) {
      throw const AuthFailure("You're not signed in.");
    }

    try {
      final credential = EmailAuthProvider.credential(
        email: email,
        password: password,
      );
      await user.reauthenticateWithCredential(credential);
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapDeleteError(e.code));
    }

    try {
      final reports = await _firestore
          .collection('hazard_reports')
          .where('user_id', isEqualTo: user.uid)
          .get();

      const maxBatchOps = 400;
      var batch = _firestore.batch();
      var opCount = 0;

      for (final doc in reports.docs) {
        batch.update(doc.reference, {'user_id': null});
        opCount++;
        if (opCount == maxBatchOps) {
          await batch.commit();
          batch = _firestore.batch();
          opCount = 0;
        }
      }

      batch.delete(_firestore.collection('users').doc(user.uid));
      await batch.commit();
      await user.delete();
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapDeleteError(e.code));
    } on FirebaseException {
      throw const AuthFailure("Couldn't delete your account. Please try again.");
    }
  }

  // TODO: wire up google_sign_in once the provider is enabled in Firebase.
  Future<void> signInWithGoogle() async {
    throw const AuthFailure('Google sign-in is coming soon.');
  }

  Future<void> signOut() => _auth.signOut();

  String _mapDeleteError(String code) {
    switch (code) {
      case 'invalid-credential':
      case 'wrong-password':
        return 'Incorrect password.';
      case 'requires-recent-login':
        return 'Please log in again and retry.';
      case 'network-request-failed':
        return 'No internet connection. Check your network and try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      default:
        return "Couldn't delete your account. Please try again.";
    }
  }

  String _mapResetError(String code) {
    switch (code) {
      case 'invalid-email':
        return "That email address doesn't look right.";
      case 'network-request-failed':
        return 'No internet connection. Check your network and try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      default:
        return "Couldn't send the reset email. Please try again.";
    }
  }

  String _mapLoginError(String code) {
    switch (code) {
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
      case 'invalid-email':
        return 'Incorrect email or password.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'network-request-failed':
        return 'No internet connection. Check your network and try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      default:
        return "Couldn't log you in. Please try again.";
    }
  }

  String _mapSignUpError(String code) {
    switch (code) {
      case 'email-already-in-use':
        return 'An account with this email already exists. Try logging in instead.';
      case 'invalid-email':
        return "That email address doesn't look right.";
      case 'weak-password':
        return 'Password is too weak. Use at least 8 characters with letters and numbers.';
      case 'operation-not-allowed':
        return 'Email sign-up is currently disabled.';
      case 'network-request-failed':
        return 'No internet connection. Check your network and try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      default:
        return "Couldn't create your account. Please try again.";
    }
  }
}
