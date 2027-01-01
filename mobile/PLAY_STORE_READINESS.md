# My Oasis — Google Play readiness and declaration worksheet
Updated 1 January 2027. This is a pre-submission worksheet, not a submitted declaration or guarantee of approval.

## Store identity
- App name: My Oasis
- Package: ng.com.oowbc.myoasis (do not change after first Play upload).
- Free; intended category Lifestyle, unless Play Console offers a more appropriate category.
- Support: info@oowbc.com.ng; https://www.oowbc.com.ng/
- Privacy policy: https://www.oowbc.com.ng/privacy/#my-oasis-app
- Account and data deletion: https://www.oowbc.com.ng/account-deletion/
- Individual developer account: retain church's permission to publish its branding/content, use accurate developer information; not yet verified here.
- Distribution: Play production channel and runtime are isolated from the website and direct-download APK. No APK installer in Play edition. Do not publish OTA requests from the other branch into play-production.

## App access
Google requires usable reusable reviewer credentials, without a one-time code or location dependency. Full Access admin can open https://www.oowbc.com.ng/admin/account-deletion/ after completing authenticator verification, then select Create Play review account. Confirm that the reserved email is not a real person's account. The one-time provisioner creates a new confirmed guest only (no member ID, no staff role, no contact opt-in, no MFA); it refuses to overwrite existing accounts. Copy generated credentials privately into Play Console App content > App access / Sign-in details. Never commit, post, or send the password publicly. Test credentials and check what content remains restricted. If any reviewer-facing feature is inaccessible, provide a synthetic member/demo workspace for that feature, not access to real membership, exams or leadership records. Do not provide a Full Access credential.

Suggested access instructions: Open My Oasis > Profile/My Oasis > sign in with the supplied dedicated email/password. Public sermons, audio, devotionals, Bible, and calendar are accessible without membership. The supplied guest can use its own account functions. Real member-specific attendance, card, and staff functions require separate authorised church records; use safe synthetic review access for relevant restricted flows. No OTP for the review guest. Keep the credentials valid for further Google review.

## Data Safety — candidate based on code and current service inventory
Yes, the app transmits data off-device. Do not declare collection/sharing or optionality solely from permissions. Verify the final installed app including third-party video and controlled WebViews; confirm SDK provider practices and applicable service provider exceptions. Google distinguishes transmission/collection from sharing.

| Google's data category | Candidate collection | Reason and purpose | Required/optional to verify |
| --- | --- | --- | --- |
| Personal info: name, email, user IDs | Yes | Account signup, authentication, access, account management | Account features require these; public content may be usable without signing in |
| Personal info: phone, other personal info, religious beliefs | Yes | Voluntary profile/membership, church activities and prayer/care; membership itself may reveal religion | Check which form fields are required and whether all users can omit them |
| Photos | Yes | User-selected membership/profile photograph uploaded to private storage | Optional for eligible users; use Android system picker |
| Messages and other user-generated content | Yes where transmitted | Prayer/pastoral requests, notes, journal, forms, feedback, notifications | Voluntary or tied to chosen feature; verify classification in actual form |
| App activity / interactions / other actions | Yes | Attendance/event participation, saved resources, reading progress, app functionality, analytics | Separate optional analytics from features necessary to synchronize account content |
| App info and performance / diagnostics | Yes, verify exact Expo and Firebase categories | Updates and recovery; anonymous app metrics if enabled | Update-service collection separate from analytics switch; verify SDK obligations |
| Device or other IDs | Yes | Push token, installation identifier, app update and delivery | Push optional; update installation identifier may be required |
| Financial info | No known payment collection by native giving page | Giving displays bank details for voluntary transfer; no card input | Confirm no payment or financial form through in-app web content |
| Location | No known native location permission or direct collection | Church address and map link do not require collecting device location; IP-based location by third parties must be checked | Confirm embedded service practices |
| Audio files / videos | No known user microphone or user video uploads | Playback is not user audio/video collection; profile photo picker only | Check any other flows, BBC exam web/native boundary |

Purpose selections may include app functionality, account management, analytics, developer communications, security/fraud prevention where actually used, and personalization where content/reading state is synced. No advertising purpose should be selected without verifying embedded third-party player behaviour. Supabase, Expo and Firebase service-provider use is not automatically third-party sharing under Google's definition; check contracts/data practices. Embedded YouTube/Facebook, podcast services and Drive may transmit device/network information and may display third-party advertising. Do not claim "No data shared" or "No ads" until confirmed.
- Encryption in transit: app/backend service URLs use HTTPS; check final network endpoints and third-party integrations.
- Account creation: yes. Account deletion: yes, via Profile/Settings > Request account deletion and independent public page. Email fallback remains. User's verified request creates a queue case, not immediate deletion.
- Delete other data without deleting account: do not claim a comprehensive self-service facility; individual saved items/notes and email privacy requests are supported, subject to confirming actual scope.
- Partial collection / ephemeral processing: decide each data type using Google definitions, including required vs optional for all users.
- Retention: request handling, associated account data, separate church records, and encrypted backup lifetime must be documented and approved by the church. Do not retain personal data merely because it is a church record. On restore, check completed request UUIDs and do not rehydrate removed data. A complete automated backup erasure safeguard is not implemented.
- App access and content rating: answer the IARC questionnaire based on actual content and features, not guesses. No final content rating determined.
- Target audience: confirm whether under-13s, teenagers, or adults are specifically intended app users. Children using the church's events/membership records is not by itself evidence of children being the app's intended direct users. If child age groups are targeted, review Families policies, privacy/consent, embedded media and SDKs before declaring. Do not select an age group merely to skip requirements.
- Health, financial, government or other special declarations: no specialised service apparent, but check current Console questions. Do not mark an answer solely from category.

## Android preflight
Expo SDK 58 docs specify target API 36 / compile API 37; Play's new app requirement is API 36 as of 31 Aug 2026. Validate target SDK in final merged manifest, not merely dependency versions. Play branch blocks REQUEST_INSTALL_PACKAGES, RECORD_AUDIO, READ_MEDIA_IMAGES, READ_MEDIA_VIDEO, READ_MEDIA_AUDIO, READ_EXTERNAL_STORAGE and WRITE_EXTERNAL_STORAGE; profile photo code uses launchImageLibraryAsync and not broad media permissions. Re-test camera attendance QR, system photo selection and cropping, app-private file downloads, calendar add and media background playback on real devices. Inspect final merged manifest for permission declarations, foreground service media playback, notifications and any unneeded or restricted permissions. Verify 64-bit native binaries and 16 KB page compatibility, Android tablets/foldables/edge-to-edge, launch/crash behavior, Google Play signing, versionCode and generated AAB. Don't upload an untested bundle.

## Release checklist
- Owner verifies reviewer account creation and sign-in; review all relevant access-restricted areas with synthetic records.
- Verify website deployed changes in signed-in browser and owner queue; exercise one synthetic end-to-end deletion, including actual dashboard removal and residual data check. No real member removed by development tests.
- Confirm retained-data rules and target age groups with church decision-maker.
- Confirm actual ad/third-party sharing behavior and submit accurate Data Safety; verify links.
- Re-run typecheck/lint, Android UI tests and manifest/16KB checks; final native app edits require validation.
- Capture updated handset/tablet screenshots with synthetic data only. Use prior listing graphics and descriptions.
- Generate signed AAB only after remaining app improvements, then upload internal/closed test. Personal developer accounts created after 13 Nov 2023 require at least 12 continuously opted-in closed testers for 14 days before applying for production access; recruit more than 12 for margin. Test updates and collect feedback rather than treating this as an automatic approval.
- Google Play Console final declarations, verification, testing, and production access application belong to the account owner.

## Google references
- https://support.google.com/googleplay/android-developer/answer/13327111
- https://support.google.com/googleplay/android-developer/answer/10787469
- https://support.google.com/googleplay/android-developer/answer/15748846
- https://support.google.com/googleplay/android-developer/answer/9867159
- https://support.google.com/googleplay/android-developer/answer/11926878
- https://support.google.com/googleplay/android-developer/answer/16935362
- https://support.google.com/googleplay/android-developer/answer/14151465
- https://docs.expo.dev/versions/v58.0.0/
