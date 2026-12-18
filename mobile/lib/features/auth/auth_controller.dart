import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../core/network/connection_interceptors.dart';
import '../../data/remote/api/auth_api.dart';

sealed class AuthState {
  const AuthState();
}

/// Reading the stored session when the app starts.
class AuthRestoring extends AuthState {
  const AuthRestoring();
}

class SignedOut extends AuthState {
  const SignedOut([this.message]);

  /// Why, when the app signed the admin out by itself.
  final String? message;
}

class SignedIn extends AuthState {
  const SignedIn({this.admin, required this.verified});

  /// Unknown while offline.
  final Admin? admin;

  /// The server has accepted the token. False only when it could not be asked.
  final bool verified;
}

/// The least time the splash screen stays.
final minimumSplashProvider = Provider<Duration>((ref) => const Duration(milliseconds: 1200));

final authProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

/// True when the token's own expiry has passed, or it is not a readable token. The server still decides.
bool isTokenExpired(String token, DateTime now) {
  try {
    final payload = utf8.decode(base64Url.decode(base64Url.normalize(token.split('.')[1])));
    final expires = (jsonDecode(payload) as Map)['exp'] as int;
    return !now.isBefore(DateTime.fromMillisecondsSinceEpoch(expires * 1000, isUtc: true));
  } catch (_) {
    return true;
  }
}

class AuthController extends Notifier<AuthState> {
  static const expired = 'Your session has expired. Please sign in again.';
  static const ended = 'Your session has ended. Please sign in again.';
  static const _checkLimit = Duration(seconds: 6);

  @override
  AuthState build() {
    // The server refused the token on some request.
    ref.listen(sessionRejectedProvider, (_, _) {
      if (state is SignedIn) state = const SignedOut(ended);
    });
    ref.listen(connectionProvider, (_, _) => revalidate());
    Future.microtask(_restore);
    return const AuthRestoring();
  }

  Future<void> _restore() async {
    final splash = Future<void>.delayed(ref.read(minimumSplashProvider));
    final restored = await _storedSession();
    await splash;
    if (!ref.mounted) return;
    state = restored;
    if (restored case SignedIn(verified: false) when ref.read(isOnlineProvider)) await revalidate();
  }

  Future<AuthState> _storedSession() async {
    final token = await _readToken();
    if (token == null) return const SignedOut();
    if (isTokenExpired(token, DateTime.now())) {
      await _forgetToken();
      return const SignedOut(expired);
    }
    try {
      return SignedIn(admin: await ref.read(authApiProvider).me().timeout(_checkLimit), verified: true);
    } on ApiException catch (error) {
      if (error.status != 401) return const SignedIn(verified: false);
      await _forgetToken();
      return const SignedOut(ended);
    } on TimeoutException {
      // Not reachable: saved data may be viewed until the token expires. Writes stay blocked.
      return const SignedIn(verified: false);
    }
  }

  /// Run when the app comes back and when the connection changes.
  Future<void> revalidate() async {
    final current = state;
    if (current is! SignedIn) return;
    final token = await _readToken();
    if (!ref.mounted || state is! SignedIn) return;
    if (token == null || isTokenExpired(token, DateTime.now())) {
      await _forgetToken();
      if (ref.mounted) state = const SignedOut(expired);
      return;
    }
    if (!ref.read(isOnlineProvider)) return;
    try {
      final admin = await ref.read(authApiProvider).me();
      if (ref.mounted && state is SignedIn) state = SignedIn(admin: admin, verified: true);
    } on ApiException {
      // A 401 is handled by the listener above; anything else changes nothing.
    }
  }

  /// Returns what to tell the admin if it failed, or null.
  Future<String?> login(String email, String password) async {
    try {
      final result = await ref.read(authApiProvider).login(email, password);
      await ref.read(tokenStorageProvider).write(result.token);
      if (ref.mounted) state = SignedIn(admin: result.admin, verified: true);
      return null;
    } on ApiException catch (error) {
      if (identical(error, WriteGuardInterceptor.blocked)) {
        return 'Cannot reach the server. Sign-in needs an internet connection.';
      }
      return switch (error.kind) {
        ApiFailure.network || ApiFailure.timeout => 'Cannot reach the server. Check your connection and try again.',
        _ => error.message,
      };
    } catch (_) {
      return 'Could not sign in on this phone. Please try again.';
    }
  }

  /// Signs out on the server when it can be reached, and always on this phone.
  Future<void> logout() async {
    try {
      await ref.read(authApiProvider).logout();
    } on ApiException {
      // Offline or already refused. The token is deleted below and expires on its own.
    }
    await _forgetToken();
    try {
      await ref.read(cacheStoreProvider).clear();
    } catch (_) {
      // Signing out must not fail because of the cache.
    }
    if (ref.mounted) state = const SignedOut();
  }

  Future<String?> _readToken() async {
    try {
      return await ref.read(tokenStorageProvider).read();
    } catch (_) {
      return null;
    }
  }

  Future<void> _forgetToken() async {
    try {
      await ref.read(tokenStorageProvider).clear();
    } catch (_) {
      // Unreadable storage is treated as signed out anyway.
    }
  }
}
