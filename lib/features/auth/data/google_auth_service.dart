import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

enum GoogleLoginFailureKind { network, unavailable, configuration, rejected }

class GoogleLoginFailure implements Exception {
  final GoogleLoginFailureKind kind;
  final String? code;

  const GoogleLoginFailure({
    this.kind = GoogleLoginFailureKind.rejected,
    this.code,
  });

  String get message => switch (kind) {
    GoogleLoginFailureKind.network =>
      'Không thể kết nối. Vui lòng kiểm tra mạng. Yêu cầu không được tự động gửi lại.',
    GoogleLoginFailureKind.unavailable =>
      'Dịch vụ đăng nhập Google chưa sẵn sàng. Vui lòng thử lại sau.',
    GoogleLoginFailureKind.configuration =>
      'Đăng nhập Google chưa được cấu hình đầy đủ. Vui lòng liên hệ cửa hàng.',
    GoogleLoginFailureKind.rejected =>
      'Không thể đăng nhập bằng Google. Vui lòng chọn lại tài khoản hoặc thử lại sau.',
  };

  // Never include provider exceptions, credentials or response bodies.
  @override
  String toString() => 'GoogleLoginFailure(${kind.name})';
}

class GoogleAuthService {
  static final instance = GoogleAuthService();
  final FirebaseAuth? _auth;
  final GoogleSignIn? _google;
  Future<void>? _initialization;

  GoogleAuthService({FirebaseAuth? auth, GoogleSignIn? google})
    : _auth = auth,
      _google = google;

  FirebaseAuth get _firebaseAuth => _auth ?? FirebaseAuth.instance;
  GoogleSignIn get _googleSignIn => _google ?? GoogleSignIn.instance;

  Future<void> _initialize() async {
    try {
      await (_initialization ??= _googleSignIn.initialize());
    } catch (_) {
      _initialization = null;
      rethrow;
    }
  }

  Future<void> _signOut() =>
      Future.wait([_firebaseAuth.signOut(), _googleSignIn.signOut()]);

  /// Uses the default Firebase app initialized by main. Authentication is
  /// interactive only; Firebase/Google sessions never restore a SnapLease login.
  Future<String?> acquireFirebaseIdToken() async {
    try {
      await _initialize();
      try {
        // Clear a previous/interrupted attempt and allow account selection.
        await _signOut();
        final account = await _googleSignIn.authenticate();
        final googleIdToken = account.authentication.idToken;
        if (googleIdToken == null || googleIdToken.isEmpty) {
          throw const GoogleLoginFailure();
        }
        final result = await _firebaseAuth.signInWithCredential(
          GoogleAuthProvider.credential(idToken: googleIdToken),
        );
        final firebaseIdToken = await result.user?.getIdToken();
        if (firebaseIdToken == null || firebaseIdToken.isEmpty) {
          throw const GoogleLoginFailure();
        }
        return firebaseIdToken;
      } finally {
        // Only the Firebase ID token is handed to the repository. Signing out
        // does not revoke that token; no provider session survives this attempt.
        await _signOut();
      }
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      throw GoogleLoginFailure(
        kind:
            error.code == GoogleSignInExceptionCode.clientConfigurationError ||
                    error.code ==
                        GoogleSignInExceptionCode.providerConfigurationError
                ? GoogleLoginFailureKind.configuration
                : GoogleLoginFailureKind.rejected,
      );
    } on FirebaseAuthException catch (error) {
      throw GoogleLoginFailure(
        kind: switch (error.code) {
          'network-request-failed' => GoogleLoginFailureKind.network,
          'operation-not-allowed' ||
          'invalid-api-key' ||
          'app-not-authorized' => GoogleLoginFailureKind.configuration,
          _ => GoogleLoginFailureKind.rejected,
        },
      );
    } on GoogleLoginFailure {
      rethrow;
    } catch (_) {
      throw const GoogleLoginFailure();
    }
  }
}
