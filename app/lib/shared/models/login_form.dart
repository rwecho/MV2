import 'package:flutter/foundation.dart';

/// The scraped V2EX sign-in form.
///
/// V2EX randomises the `name` attribute of every credential input on each
/// render (verified 2026-09-11: `03945380ef98…`, `a0dd3ecea3b4…`), so the field
/// names must be read from the page and echoed back on submit. This is why a
/// native form login has to scrape first — and why the old client stored the
/// whole `LoginParameters` object.
@immutable
class V2LoginForm {
  const V2LoginForm({
    required this.usernameFieldName,
    required this.passwordFieldName,
    required this.captchaFieldName,
    required this.once,
    required this.next,
    required this.captchaPath,
    this.onEdge = false,
  });

  final String usernameFieldName;
  final String passwordFieldName;
  final String captchaFieldName;

  /// CSRF token for this form render.
  final String once;

  /// Post-login destination (`/`), echoed back in the hidden `next` input.
  final String next;

  /// Absolute URL of the captcha image (`/_captcha`).
  final String captchaPath;

  /// Binds this particular form and its challenge to the site that issued it.
  final bool onEdge;
}

/// A server-issued two-step challenge, separate from the password form.
@immutable
class V2TwoFactorForm {
  const V2TwoFactorForm({
    required this.path,
    required this.codeFieldName,
    required this.fields,
  });

  final String path;
  final String codeFieldName;
  final Map<String, String> fields;
}

/// Outcome of a sign-in attempt.
@immutable
class V2LoginResult {
  const V2LoginResult({
    required this.success,
    this.errors = const <String>[],
    this.twoFactor = false,
    this.challenge,
    this.requiresPassword = false,
  });

  final bool success;

  /// Messages scraped from `div.problem ul li`.
  final List<String> errors;

  /// The server asked for the 2FA code.
  final bool twoFactor;
  final V2TwoFactorForm? challenge;
  final bool requiresPassword;
}

/// Outcome of a Solana wallet sign-in (`POST /auth/solana`).
@immutable
class V2SolanaLoginResult {
  const V2SolanaLoginResult({
    required this.success,
    this.walletLinked = true,
    this.serverError,
  });

  final bool success;

  /// `false` when the signature verified but the address is not bound to any
  /// V2EX member — the web flow answers this by sending the browser to
  /// `/solana/signup` (binding or sign-up happens there).
  final bool walletLinked;

  /// A user-facing Chinese message for any other rejection (stale timestamp,
  /// invalid signature, …); `null` on success.
  final String? serverError;
}
