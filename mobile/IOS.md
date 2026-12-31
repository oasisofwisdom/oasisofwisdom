# My Oasis for iPhone and iPad
The iOS preparation branch is isolated from the live Android build and the church website. It shares the same React Native routes, Supabase backend, authentication, downloaded media and notes.

## Free development and testing
- The iOS simulator uses the bundle identifier `ng.com.oowbc.myoasis`, build number 2, and iOS-specific OTA runtime `1.9.5-ios.2`.
- A macOS runner builds an unsigned Release simulator app, launches it, checks the running application and saves a screenshot. The simulator ZIP is for a compatible Mac/simulator or Appetize browser preview, not a signed iPhone IPA.
- Alternatively, after confirming available Expo build credits: `npx eas-cli@latest build --platform ios --profile ios-simulator --non-interactive`. No Apple membership is required for this simulator build.
- Preview builds use an isolated `ios-preview` OTA channel and disable app analytics. Do not publish a simulator update to production. For Appetize, use guest mode or a dedicated non-admin test account; never enter real member or staff credentials on a shared remote simulator.

## Supported source features
Native local PDF rendering uses Apple Core Graphics and the shared scroll/swipe/zoom/progress UI. Download paths are resolved against the current iOS sandbox. The same media, Bible, membership, attendance, calendar, notes and permissions interfaces are shared. Real-device behavior must be verified before publishing.

## Pending Apple registration
1. Enroll the church in Apple Developer Program; register the existing iOS bundle identifier. Do not change the Android package, signing key or version code.
2. Configure signing/provisioning and Apple Push Notifications (APNs). In the existing Firebase project add an iOS app and configure APNs credentials; implement and test the iOS FCM token bridge and provider handling in the authenticated notification service. Never send APNs device tokens to the existing Android FCM endpoint. Until then only inbox/local foreground notification delivery is supported on iOS.
3. Publish the website's Apple App Site Association file with the verified Apple Team ID and bundle ID, restricted to `/app/open`. Associated domains and app route are already configured.
4. Confirm privacy disclosures, account deletion, reviewer access, native permissions, store compliance and real-device PDF/audio/offline/check-in/notifications. Create a signed IPA using the production EAS profile; upload via TestFlight, then App Store review. Native updates go through Apple distribution; only compatible, policy-compliant JS/assets OTA updates should be published.
