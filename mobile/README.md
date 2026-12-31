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

## Preview 1.2
- Matches the current website's portrait membership ID design and private, authenticated member-portraits bucket. Users can select, crop, compress and replace their own portrait; no image URLs or service keys are stored in the source.
- Permanent attendance QR uses the existing public sessions/checkin API, including identity confirmation for guests, and server-authoritative service windows. The logged-in member uses the verified portal-card number. No browser redirect.
- Cold-start welcome gate, account creation/email verification and account request, selection-based profile fields, pending review, native department choices, saved publications/devotionals, attendance history.
- Phone permission is requested after first sign-in. New notices are read from the same authenticated inbox; local phone alerts can be displayed while running or on returning to the app. Notification previews are controllable. This is NOT background remote push. Do not add a fake push token or substitute browser Web Push credentials. To enable Android background push, configure the church's Firebase project Android app for package ng.com.oowbc.myoasis; provide the Android configuration file (google-services.json), and configure server-only FCM v1 credentials or an organization-owned Expo project with Android FCM credentials. Then register tokens with authenticated user-level access, dispatch only eligible existing notice rows with device preferences and duplicate prevention, and test on physical devices. Account recovery, authenticator enrollment/recovery, BBC exams, graphics design and advanced administrative workflows remain on the website; native replacements require separate review.
