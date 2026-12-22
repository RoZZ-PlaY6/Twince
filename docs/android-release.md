# Android release signing

An update must keep the installed package ID (`com.twince.app`), its signing
certificate, and a higher version code. The old workflow cached a generated
debug keystore; that cache is not a reliable signing-key backup. Recover the
exact keystore used to sign the installed APK before distributing an update.
Compare its SHA-256 certificate fingerprint against the installed APK (or its
original APK) and the release artifact. A different key cannot update it.

Configure these GitHub Actions secrets using the recovered keystore:

- `ANDROID_KEYSTORE_BASE64`: base64 encoding of the complete keystore.
- `ANDROID_KEYSTORE_PASSWORD`: keystore password.
- `ANDROID_KEY_ALIAS`: signing key alias.
- `ANDROID_KEY_PASSWORD`: signing key password.
- `ANDROID_SIGNING_CERT_SHA256`: expected SHA-256 signing certificate digest.

Store the keystore and credentials securely outside the repository as well.
Do not commit them. The workflow fails without these values or if the built
APK's package, version code, or signing certificate does not match.

Set the repository Actions variable `ANDROID_RELEASE_VERSION_BASE` to a
nonnegative integer greater than the highest version code **ever distributed**.
Each workflow attempt uses `base + run_number * 1000 + run_attempt`; the
human-readable version name remains in `pubspec.yaml`. Attempts must be below
1000 and Android's 2,100,000,000 version-code limit applies.

**Release gate:** this arithmetic is not a global version allocator. Before
distributing any APK, compare its verified code with the highest code previously
distributed through every channel. Re-running an older workflow, changing or
replacing this workflow, restoring an older base, or distributing out of order
can produce a lower code. Do not distribute it in that case. Advance the base
above the current highest distributed code before building again, and maintain
the high-water mark outside the workflow. No automated cross-channel guarantee
is possible without a shared, durable version allocator. Do not distribute
release APKs produced by another path unless they use that same coordinated
high-water mark. Local release builds also require the signing environment
variables and `ANDROID_RELEASE_VERSION_CODE` matching Flutter's `--build-number`.

The workflow validates the resulting APK with Android build-tools `aapt` and
`apksigner`; it does not establish that the certificate matches an existing
installation until its fingerprint is independently compared.

If the original signing key cannot be recovered, a new key cannot install over
the existing app. Preserve the existing installation and export and verify a
backup before planning a separate migration. The current JSON flow includes
task and recurring records, weekly tasks and categories, plans and occurrences,
and Reminder events when those services are supplied; it does not export all
app settings or guarantee restoration of OS notification permissions or pending
notifications. Test backup restoration separately before any removal of data.
