# Security

> Default rules for any feature handling auth, payments, PII, or device identifiers. Some
> rules are absolute (never log a token); others are project-policy that may be relaxed in
> consumer apps but should be the default for fintech / banking / health.

## Logging

- **Never log sensitive data.** PINs, OTPs, tokens, account numbers, card PANs, biometric
  hashes, deep-link query params containing identifiers, full request/response bodies of
  auth endpoints.
- **Redact at the source.** A logger wrapper that knows about sensitive fields:

  ```kotlin
  fun logRedacted(token: String) = "token=${token.take(4)}…"
  ```

- **`Log.d`, `println`, raw logger calls in production code is forbidden** for anything beyond
  developer breadcrumbs. Detekt has a `ForbiddenComment`/`ForbiddenMethodCall` rule;
  configure it for the project.
- **No `Log.e(t)` of `Exception` containing user input.** Exception messages can include
  echo of the failing payload.

## Storage

- **Tokens and credentials → `EncryptedSharedPreferences` or Android Keystore.** Plain
  `SharedPreferences` and `DataStore` are forbidden for sensitive data.
- **Biometric keys** generated and stored via `KeyGenParameterSpec` with
  `setUserAuthenticationRequired(true)`.
- **No `.getString` of a token from a plain SharedPreferences** — even legacy code paths.
- **Backup exclusion** — sensitive files in `data/data/<app>` should be excluded from
  Android's backup via `android:fullBackupContent` and `android:dataExtractionRules`.
- **Local DB encryption** (SQLCipher / Room with passphrase) when the DB stores PII.

## Network

- **TLS 1.2 or higher.** Configure OkHttp to reject older versions.
- **Certificate pinning** for production endpoints. Pin the leaf certificate's public key,
  not the certificate itself (rotation-safe).
- **No SSL pinning bypass without a feature flag** that's off in release builds. Common
  pattern:

  ```kotlin
  if (BuildConfig.ALLOW_INSECURE_HTTP && BuildConfig.DEBUG) {
      // dev-only relaxation
  }
  ```

- **No PII in URLs / query strings.** Server logs them; CDNs cache them; referrers leak
  them. Always pass identifiers in headers or POST bodies.
- **Body size limit on response caching** — don't cache full transaction histories in
  OkHttp's disk cache.

## Authentication

- **`BiometricPrompt`** for fingerprint/face. Never `FingerprintManager` (deprecated).
- **OTP / 2FA / MFA flows** route through dedicated UseCases; never let a Repository
  decide.
- **Token refresh** is an OkHttp `Authenticator` (or Ktor `Auth` plugin) — not in
  `RepositoryImpl`.
- **Logout** clears Keystore entries, EncryptedSharedPreferences, the local Room DB, and
  the OkHttp cache. Provide a `LogoutUseCase` that enumerates all the things to wipe.

## Input validation

- **Validate all inputs in the use case** — at the domain boundary, before any I/O.
- **Sanitize deep-link parameters** before passing to the domain. A deep link
  `https://app.example.com/transfer?to=evil&amount=999` must be parsed, validated, and
  rejected if invalid.
- **Reject unexpected enum values from the API.** Map `else -> Status.Unknown(raw)` rather
  than crashing — but do alarm on Crashlytics so the team notices.

## Secrets and build config

- **No hardcoded API keys, secrets, credentials in source files.** Inject via CI
  environment variables → `BuildConfig` fields.
- **`BuildConfig` secrets are debug/release-flavoured** so the dev key isn't shipped to
  prod.
- **`google-services.json` and similar config files** go in CI secrets, not in the repo.

## ProGuard / R8

- **Always enable for release builds.** No exceptions.
- **Keep rules** for anything reflectively accessed: kotlinx.serialization classes, Hilt
  generated. (Hilt + Ktor + Room handle most of this automatically; verify in your R8 rules.)
- **Test the release build** before merging. Detekt and Lint don't catch R8 stripping
  bugs; only running the release build does.

## Permissions

- **Request at point of use**, not in `onCreate()`. Use the permission API (Activity Result
  contracts) and explain the rationale.
- **Bluetooth / location / camera** with a clear reason; never request blanket permissions.
- **`READ_PHONE_STATE`, `ACCESS_BACKGROUND_LOCATION`** require Play Store justification —
  avoid unless absolutely needed.

## Deep links

- **Validate the host.** `if (uri.host != "app.example.com") return reject()`.
- **Validate the path** against an allow-list.
- **Validate the parameters** — types, ranges, enum values.
- **No trust** that a deep link came from your own marketing email; assume anyone can
  craft one.

## WebView

- **Avoid WebView entirely** when possible.
- If unavoidable: `setJavaScriptEnabled(false)` unless explicitly needed; never enable file
  access; use `setSafeBrowsingEnabled(true)`.
- **Never expose Java interfaces** to a WebView loaded with content you don't fully
  control.

## Clipboard

- **No PINs, no tokens, no card numbers** copied to the clipboard automatically.
- **Sensitive Text fields** set `Modifier.semantics { copyText = null }` (or use a
  `BasicTextField` variant that disables clipboard) to prevent paste-into-other-apps.

## Logging — third-party SDKs

- **Crashlytics / Sentry / Firebase Analytics** don't get raw inputs. Map errors to
  domain-specific codes (`AUTH_INVALID_PASSWORD` rather than the user's actual password).
- **Disable analytics in debug builds** via build flavour switches.
- **Review every event the app sends.** A "user clicked submit" event with the form values
  is a data leak.

## Quick checklist (per feature)

Run through before opening a PR. The `run-quality-gates.sh` script greps for many of these
automatically.

- [ ] No `Log.d`, `Log.e`, `println`, raw logger calls in feature code.
- [ ] No `SharedPreferences` direct usage — only `EncryptedSharedPreferences` or DataStore
      for non-sensitive prefs.
- [ ] All API tokens / secrets via `BuildConfig` from CI env vars.
- [ ] All sensitive validation lives in use cases, not data sources.
- [ ] `BiometricPrompt` for biometrics, never `FingerprintManager`.
- [ ] Deep links validated host + path + params.
- [ ] No PII in URL query strings.
- [ ] R8 passes on `assembleRelease` (no missing keep rules).
- [ ] No hardcoded keys, IPs, URLs other than via `BuildConfig`.
- [ ] Crashlytics breadcrumbs do not contain user input verbatim.

## See also

- `data-layer.md` — DataSource error handling
- `domain-layer.md` — input validation in use cases
- `eval/checklist.md` — final PR checklist that includes security
