# My Oasis — React Native app

Independent Expo/React Native Android and iOS application for Oasis of Wisdom Bible Church. The existing website is not embedded as the app shell.

## Run
Use Node 22+ and npm. Run `npm ci`, `npm run typecheck`, then `npx expo start`. Use a development build for full native-module support. The existing production Supabase project is used via a public publishable key. All member access is through existing authenticated My Oasis RPCs; no service role credentials or member records are included.

## Preview 1.1.0 scope
- Native tab navigation, home dashboard, local-time greetings, birthday and wedding anniversary banners, published monthly prophecy, media and event content.
- Public sermons, YouTube embedded player (subject to embeddability), Expo audio player with lock screen controls, audio download; devotional text and published PDF downloads, device-local downloads.
- Existing login, TOTP verification, existing recovery gate, account dashboard, existing notification inbox and bookmark RPCs, registrations and attendance check-in. Secure session storage on native; private account data is not cached for offline use.
- Anonymous page and media events sent through existing analytics RPC, subject to user's analytics preference. Existing analytics classify mobile device type, not native app separately.
- Original dark media-first look, full Now Playing screen and bottom mini-player; native Bible (three translations and cached chunks), prayer catalogue (bundled offline), devotional and in-app PDF page renderer, native membership QR and profile update requests, dependant cards, family, pastoral appointment support and event passes. Account creation/reset, authenticator enrolment and BBC exam continue to use the secure website; these are explicitly labelled.
- PDF rendering uses the bundled Apache-2.0 PDF.js library (assets/reader); no website navigation. Test actual device rendering, membership RPCs and audio playback before public release.
- Native remote push is not enabled until FCM/APNs, Expo project and authenticated device-token registration plus a delivery worker are configured. The existing in-app inbox is available now; do not treat it as remote push.
- Debug APKs are internal previews only: use a signed release build for public distribution. No app-store submission is performed by the CI preview workflow.

## Release
Connect the church Expo account, run `npx eas-cli@latest login`, configure EAS project, then `npx eas-cli@latest build --platform android --profile preview`. For stores, configure organization-controlled signing, notification credentials, privacy declarations, verified account flows and device acceptance testing. The production profile creates an Android app bundle; iOS requires Apple Developer membership and signing.
