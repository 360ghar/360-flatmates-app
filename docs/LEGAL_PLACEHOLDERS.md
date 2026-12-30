# Legal Documents

This directory contains placeholder legal document references for the 360 FlatMates app.

## Required Before Store Submission

1. **Privacy Policy URL** — Must be hosted and accessible. Set the URL in:
   - Android: `android/app/src/main/AndroidManifest.xml` (via meta-data or app linking)
   - iOS: App Store Connect metadata
   - App: no URL. `/privacy-policy` shows the bundled `assets/legal/privacy_policy.md`, so keep its text the same as the hosted page

2. **Terms & Conditions URL** — Must be hosted and accessible.
   - App: no URL. `/terms-of-service` shows the bundled `assets/legal/terms_of_service.md`, so keep its text the same as the hosted page

3. **Support URL** — Must be hosted and accessible. Set the URL in:
   - iOS: App Store Connect metadata
   - App: `lib/core/config/constants.dart` → `kSupportEmail`

## Placeholders

Replace these with actual hosted URLs before production release:
- `https://360ghar.com/policies/privacy-policy` → Privacy Policy
- `https://360ghar.com/policies/terms-of-service` → Terms & Conditions
- `https://360ghar.com/support` → Support / Help
