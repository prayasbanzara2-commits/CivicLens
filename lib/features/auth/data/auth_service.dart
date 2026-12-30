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

    // Session handling and routing to the scanner screen come in Feature 2.
    await _auth.signOut();
  }

  // TODO: wire up google_sign_in once the provider is enabled in Firebase.
  Future<void> signInWithGoogle() async {
    throw const AuthFailure('Google sign-in is coming soon.');
  }

  Future<void> signOut() => _auth.signOut();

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
