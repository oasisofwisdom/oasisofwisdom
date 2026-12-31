# My Oasis Android OTA release workflow

The authorised Expo project is @oasisofwisdom/my-oasis. The signed APK is still built and signed through the existing GitHub Android release workflow. Release 1.9.4 is the first compatible APK; older versions cannot receive these updates.

- Install the signed APK once; OTA downloads use the production channel and appVersion runtime policy.
- The Android preview workflow uploads the exact embedded JS bundle from that APK to Expo so SDK 58 can serve bsdiff patches, where beneficial. Expo can fall back to the full JS bundle (not the full APK) and changed assets.
- App updates check on launch and download in the background. Restart applies them; the existing signed APK update screen continues to handle native changes.
- Do not expose EXPO_TOKEN or signing secrets. EAS Update manifests use Expo's service over HTTPS. End-to-end developer code signing for Expo Update is a separate paid-plan feature and is not configured.
- For a native change (dependencies, app config, permissions, package/lock, local native modules, app icon), increment app version and versionCode, build and publish the signed release first. Keep the production channel and project ID.
- For a compatible JS/UI/asset-only change, keep native app version unchanged and deliberately publish by committing `.github/mobile-ota-request.json` on mobile-app with exact source_sha, base_tag (latest official signed APK tag), channel production, and a short message. The OTA workflow refuses changed native configuration and dependencies. Commits alone do not publish OTA updates.
- Test the exported app, monitor Expo updates/crashes, and use staged releases for wider rollout where appropriate. Rollback or re-publish a known-good update using the dashboard or official EAS CLI only after authorised review.

Production OTA requires the configured Expo token, but does not require or change the Android signing key.
