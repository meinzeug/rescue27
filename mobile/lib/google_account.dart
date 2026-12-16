import 'package:google_sign_in/google_sign_in.dart'
    show GoogleSignInException, GoogleSignInExceptionCode;
import 'package:google_sign_in_android/google_sign_in_android.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart'
    show
        AuthenticateParameters,
        GoogleSignInPlatform,
        InitParameters,
        SignOutParams;

/// A request-scoped instance of the official Android plugin is essential here.
/// GoogleSignIn.instance allows initialize() only once, while the nonce belongs
/// to exactly one server challenge. The Android button flow copies this nonce
/// to GetSignInWithGoogleOption and always asks the person to choose an account.
class GoogleAccountClient {
  GoogleAccountClient({GoogleSignInPlatform Function()? create})
    : _create = create ?? GoogleSignInAndroid.new;

  final GoogleSignInPlatform Function() _create;

  Future<String> authenticate(String clientId, String nonce) async {
    try {
      final client = _create();
      await client.init(InitParameters(serverClientId: clientId, nonce: nonce));
      final result = await client.authenticate(const AuthenticateParameters());
      final token = result.authenticationTokens.idToken;
      if (token == null ||
          token.isEmpty ||
          token.length > 16384 ||
          RegExp(r'\s').hasMatch(token)) {
        throw const GoogleAccountFailure('google-invalid');
      }
      return token;
    } on GoogleAccountFailure {
      rethrow;
    } on GoogleSignInException catch (error) {
      // Only local error codes cross this boundary. Native diagnostics may
      // contain identifiers and must not reach logs, analytics or the UI.
      throw GoogleAccountFailure(switch (error.code) {
        GoogleSignInExceptionCode.canceled => 'google-canceled',
        GoogleSignInExceptionCode.interrupted => 'google-interrupted',
        GoogleSignInExceptionCode.clientConfigurationError => 'google-config',
        GoogleSignInExceptionCode.providerConfigurationError ||
        GoogleSignInExceptionCode.uiUnavailable => 'google-device',
        GoogleSignInExceptionCode.userMismatch => 'google-account',
        _ => 'google-failed',
      });
    } catch (_) {
      throw const GoogleAccountFailure('google-failed');
    }
  }

  /// Credential Manager clears its selection state locally. This neither
  /// removes the Google account on the phone nor revokes other apps' access.
  Future<void> clear() async {
    try {
      final client = _create();
      await client
          .signOut(const SignOutParams())
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      // A broken or missing provider must never prevent an offline logout.
    }
  }
}

class GoogleAccountFailure implements Exception {
  const GoogleAccountFailure(this.code);
  final String code;
}
