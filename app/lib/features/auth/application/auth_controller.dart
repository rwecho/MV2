import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/session_once.dart';
import '../../../core/data/v2ex_providers.dart';
import '../../../core/telemetry/mv2_analytics.dart';
import '../data/auth_store.dart';
import '../domain/auth_session.dart';

/// Secure-storage backed session metadata (the cookie itself lives in the
/// `cookie_jar`, persisted by `SecureCookieStorage`).
final authStoreProvider = Provider<AuthStore>((ref) => AuthStore());

/// The signed-in session; `null` data means "signed out".
///
/// Loading state is meaningful: the UI shows the signed-out shell only after
/// storage has answered, so a restart does not flash the login CTA.
class AuthController extends AsyncNotifier<AuthSession> {
  static const String _origin = 'https://www.v2ex.com/';

  /// Set when the session ended for a reason the UI should surface.
  SignOutReason? lastSignOutReason;

  Future<void>? _refreshInFlight;
  int _authEpoch = 0;
  // A keychain write spans multiple asynchronous calls. Never let a previous
  // account finish writing over a later logout or a new login.
  Future<void> _storageQueue = Future.value();
  Future<void> _store(int epoch, Future<void> Function(AuthStore) action) {
    final store = ref.read(authStoreProvider);
    final next = _storageQueue.then((_) async {
      if (epoch == _authEpoch) await action(store);
    });
    _storageQueue = next.catchError((Object _) {});
    return next;
  }

  @override
  Future<AuthSession> build() async {
    final stored = await ref.read(authStoreProvider).read();
    return stored ?? const AuthSession.signedOut();
  }

  /// Called by the WebView login page once the site issued a session cookie.
  ///
  /// Cookies are copied into the Dio jar and the account is validated by
  /// fetching the home page — that way a half-finished login (e.g. the user
  /// closed the sheet before 2FA) never reports success.
  Future<void> signInWithCookies(Iterable<Cookie> cookies) async {
    final epoch = ++_authEpoch;
    _refreshInFlight = null;
    state = const AsyncLoading<AuthSession>();
    final client = ref.read(httpClientProvider);
    for (final cookie in cookies) {
      if (epoch != _authEpoch) return;
      await client.seedCookie(_origin, cookie);
      if (epoch != _authEpoch) return;
    }
    if (epoch != _authEpoch) return;
    await _doRefreshAccount(allowSignOut: false, expectedEpoch: epoch);
  }

  /// Re-reads the account from V2EX; signs out when a previously signed-in
  /// session is confirmed gone.
  Future<void> refreshAccount() {
    final existing = _refreshInFlight;
    if (existing != null) return existing;
    late final Future<void> flight;
    flight = _doRefreshAccount(allowSignOut: true).whenComplete(() {
      if (identical(_refreshInFlight, flight)) {
        _refreshInFlight = null;
      }
    });
    return _refreshInFlight = flight;
  }

  Future<void> _doRefreshAccount({
    required bool allowSignOut,
    int? expectedEpoch,
  }) async {
    final epoch = expectedEpoch ?? _authEpoch;
    if (epoch != _authEpoch) return;
    final wasSignedIn = state.value?.isSignedIn ?? false;
    try {
      final info = await ref.read(v2exApiProvider).currentUser();
      if (epoch != _authEpoch) return;
      if (info == null) {
        if (allowSignOut && wasSignedIn) {
          await signOut(reason: SignOutReason.sessionExpired);
        } else {
          state = const AsyncData(AuthSession.signedOut());
        }
        return;
      }
      final session = AuthSession(
        user: info.user,
        notifications: info.notifications,
        moneyGold: info.moneyGold,
        moneySilver: info.moneySilver,
        moneyBronze: info.moneyBronze,
        signedInAt: wasSignedIn
            ? state.value?.signedInAt ?? DateTime.now()
            : DateTime.now(),
      );
      await _store(epoch, (store) => store.write(session));
      if (epoch != _authEpoch) return;
      lastSignOutReason = null;
      state = AsyncData(session);
    } catch (error, stackTrace) {
      if (epoch != _authEpoch) return;
      // Keep whatever we already had: a transient network error must not sign
      // the user out.
      if (state.hasValue && state.value!.isSignedIn) {
        state = AsyncData(state.value!);
        return;
      }
      state = AsyncError<AuthSession>(error, stackTrace);
    }
  }

  /// Clears the cookie jar (and therefore the server session on this device)
  /// and forgets the account.
  Future<void> signOut({
    SignOutReason reason = SignOutReason.userInitiated,
  }) async {
    final epoch = ++_authEpoch;
    _refreshInFlight = null;
    final wasSignedIn = state.value?.isSignedIn ?? false;
    if (wasSignedIn) {
      lastSignOutReason = reason;
      // 咽喉点埋点:手动退出与会话过期(handleAuthFailure / refreshAccount 的
      // 服务器说没登录)都汇到这里,reason 区分。
      Mv2Analytics.logLogout(reason: reason.name);
    }
    state = const AsyncData(AuthSession.signedOut());
    await ref.read(httpClientProvider).clearCookies();
    if (epoch != _authEpoch) return;
    await _store(epoch, (store) => store.clear());
    if (epoch != _authEpoch) return;
    // The rotated `once` belongs to the old session; never reuse it.
    ref.read(sessionOnceProvider.notifier).reset();
  }

  /// Called by repositories when V2EX answers 401/403 mid-session.
  ///
  /// Re-verifies via [refreshAccount] so transient WAF/challenge 403s or
  /// parse/network hiccups preserve the session and only a confirmed signed-out
  /// account triggers [signOut].
  Future<void> handleAuthFailure() async {
    if (!(state.value?.isSignedIn ?? false)) return;
    await refreshAccount();
  }
}

final authControllerProvider =
    AsyncNotifierProvider<AuthController, AuthSession>(AuthController.new);

/// Convenience selectors used by pages.
final isSignedInProvider = Provider<bool>(
  (ref) => ref.watch(authControllerProvider).value?.isSignedIn ?? false,
);

final currentUsernameProvider = Provider<String?>(
  (ref) => ref.watch(authControllerProvider).value?.username,
);
