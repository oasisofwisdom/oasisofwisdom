# Oasis Digital — 2027 website and admin portal

A standalone, mobile-first rebuild of Oasis of Wisdom Bible Church's existing website. It is designed for free static hosting (GitHub Pages) and a separately managed Supabase backend. No framework installation is required to preview the public website.

## Important status

- This is a **deployment package**, not a change to the existing live website. The supplied original code is untouched.
- The public website uses bundled fallback content or the configured Oasis Digital database. The free Supabase project is now connected, with the schema and 231 public content items plus 13 form templates installed. The existing youth register has been imported privately in Supabase; no member records are stored in this public repository. Do not collect new real personal information until launch approval and acceptance tests.
- Initial SQL-level checks passed for anonymous access restrictions, required consent, a synthetic first-timer submission, and server-side exam scoring with no answer key returned. Tests were rolled back. The designated owner account is assigned. Real browser sign-in and end-to-end tests still need completion before launch.
- The first BBC weekend is **Friday April 30 to Sunday May 2, 2027**, as confirmed by the church.
- The 2027 prophetic content is included as preparation for the new year; the church should choose when to publish it publicly.
- 53 approved photos from the supplied Google Drive collection are optimised as local WebP assets, including the General Overseer and the two Senior Pastors. The gallery also preserves existing external photo links from the June 2025 Mighty Men article; replace or extend with approved optimised photos. The historic article remains available.
- Official contact and giving details were provided by the church representative for the staging website. General giving and welfare accounts have separate labels. Visitors must confirm beneficiary name in their banking app. Approved phone and bank details are stored only in the live Supabase settings; the bundled seed and static fallback intentionally omit them. If the backend is unavailable, the giving page prompts visitors to contact the church instead of displaying account numbers.
- The specified church contact address, two phone numbers, social profiles, podcast RSS, existing podcast platform links and service hours are included. The exact church map pin, official WhatsApp contact and external media availability still need confirmation.

## Preview before deploying

Extract this ZIP to a folder. Double-click `index.html` (public content is bundled), or preferably serve the folder locally:

```
python -m http.server 8000
```

Open http://localhost:8000 in Chrome or Edge. Visit `/admin/`. Once an authorised owner has a Supabase authentication account and assigned role, sign in to the connected admin dashboard. Use fictional test data only until launch approval. If configuration is removed for an offline demo, the dashboard offers a preview. To see the printable registration posters, open `qr-cards.html`.

The site is a set of static HTML files, CSS and vanilla JavaScript. There is no build step and no paid framework. Important public content is bundled as a fallback and prerendered on key pages; the client then loads current published content from Supabase when connected.

## Supabase setup (already installed for Oasis Digital)

The existing project is configured. Steps 1–2 and 5 are completed; do not rerun them on the production database. Complete step 3–4 and launch acceptance tests.

1. Create a **Free** Supabase project under an account owned by the church. Do not share the account password or service-role/secret key.
2. In SQL Editor, open and run `db/schema.sql` once in a new project. Then run `db/policy-refinement.sql`, `db/seed.sql`, `db/bbc-upgrade.sql`, `db/bbc-review.sql`, `db/membership-review.sql`, `db/intake-upgrade.sql` and `db/birthday-visitor-review.sql` in that order. These migrations are already installed on the live project.
3. Keep email confirmation required. Public sign-up is needed for My Oasis; staff roles are assigned separately by the church owner. Create an administrator user with a strong password and verified email in Authentication > Users.
4. Copy that user's ID from the Supabase Authentication dashboard. Assign the owner role in SQL Editor:
   ```sql
   insert into public.admin_roles (user_id, role)
   values ('REPLACE-WITH-OWNER-USER-UUID', 'owner');
   ```
   Repeat for each authorised staff member using role `editor`, `membership`, `prayer`, `events` or `bbc`; each has one role. Owner is the only role authorised to modify official bank/contact settings or delete member records. Do not give every staff member owner access.
5. Copy the project HTTPS URL and **publishable/anon** key; they are intended for browser use. **Never copy a service-role key, database password, JWT signing secret, or any credential giving elevated access.** In `assets/config.js` replace the two empty strings:
   ```js
   supabaseUrl: "https://YOUR-PROJECT-REF.supabase.co",
   supabaseAnonKey: "YOUR-PUBLIC-PUBLISHABLE-OR-LEGACY-ANON-KEY",
   ```
   Set `siteUrl` to the canonical production website URL, and ensure analytics and channel details are correct.
6. Run the launch tests below using test-only data. Do not turn on public access to membership tables, submissions, exam questions, or exam attempts. Row-level security is intentional.
7. Before collecting real data, approve a church privacy/retention policy and staff-access procedures. The privacy page is a starting draft, not a legal compliance certification. Decide consent rules for children and sensitive pastoral data, secure backups and data deletion requests. Set a sustainable process for spam review. Public submission currently uses server-side field validation, honeypot, size bounds and duplicate throttling; this is **not** a full CAPTCHA/rate-limiting service. If needed, add a server-verified CAPTCHA or edge protection before opening forms widely. Never place real confidential data into GitHub.

The Supabase free tier can pause inactive projects and has usage/storage limits; review current plan limits from the provider dashboard. Static public pages remain available if the database is unavailable. Live submissions, live edits and exam grading require database availability. Deleting a public entry in the database does not erase its original bundled fallback; refresh the static seed assets before changing critical cached information.

## Owner and permissions

| Role | Permissions |
|---|---|
| owner | All management tools and assigning roles through the Supabase dashboard/SQL |
| editor | Church content, events, ministries, news, media, gallery and public resources (not official account/contact settings) |
| membership | Visitor, membership and feedback forms and responses, roster import/update/export |
| prayer | Confidential prayer/counselling and testimony forms/responses |
| events | Event forms, private event registrations and check-ins |
| bbc | Examination schedules/questions/candidate codes/results |

Public visitors never read private records, access codes or answer keys. The public file storage buckets are ONLY for photographs and PDFs explicitly approved for publication.

## Admin workflow

After setup visit **/admin/**. Sign in, then:

- **Website Content:** select a category, search, edit, draft or publish. Content entries cover calendar, services, annual prophecy, monthly declarations, events, ministries, announcements, news, sermons, galleries, devotions, prayer and resources. Upload public JPG/PNG/WebP/GIF photos (3 MB limit) or approved PDFs (6 MB limit) for resources, notes and bulletins.
- **Form Builder:** create a new form or edit an existing one. Add, remove, reorder and rename questions, choose answer type, add select options separated with `|`, set required fields and open/close forms. A QR code and fixed sharing URL are provided for each form. The server increments form version and stores a copy of the questions with each submission.
- **Form Responses:** select a specific form, filter and export CSV. Review and archive responses. Testimonies are never automatically published: obtain explicit permission and redact private details before creating a public testimony entry.
- **Member Register:** import the existing Excel sheet as UTF-8 CSV; map full name, phone and email. Other columns are retained as profile fields. Export filtered lists, add/edit a person, search by name or school, filter final-year/current students/graduates, forthcoming graduation, planned departure or relocated status. The roster and response client currently loads up to 1,000 rows per dataset; extend pagination if the church grows beyond that.
- **BBC 8.0:** create draft exams by category/round, enter 2–6 options per question and the correct answer or import a CSV question bank (maximum 200 questions per exam), generate unique private candidate codes individually or in a batch, publish after review. Candidates receive shuffled question order; optional choice shuffling remaps the correct index on the server. Questions and exam fairness/timing settings lock after the first attempt. Answers save automatically and resume with the same code before the deadline. Expired attempts are finalised using saved answers at the next candidate submission/resume or organiser result refresh. Results and ranked CSVs use server-side grading, equal ranks for ties, and a per-candidate marking sheet. Optional fair-play events record tab changes, fullscreen exits, restricted clipboard/context-menu actions, resumptions and connection interruptions. These events are review indicators, not proof of cheating, and never automatically deduct marks. No camera/microphone or screen capture. Use supervised exams and a documented procedure for interruptions and resits; no full remote proctoring guarantee. Certificates are previewed/printed by authorised organisers.
- **Settings & Backup:** download public content/definitions, or authorised private export to a secure encrypted location. Keep backups outside the public source repository.

### Youth register example

1. Export the church's existing youth Excel workbook to CSV. For best results name columns `full_name`, `phone`, `email`, `unit`, `school`, `course`, `level`, `student_status`, `expected_graduation`, `graduation_date`, `membership_status`, `area`, `relocation`, `relocation_date`.
2. In Member Register -> Import CSV, choose the file and map name/phone/email. Review the number of duplicate or incomplete records skipped before confirming. Do not delete the original workbook.
3. Use Form Builder -> Oasis Youth information update -> QR/link. Edit questions and keep stable identifiers (keys) such as `student_status`. Copy the link or download the QR code; share to the youth group.
4. Responses appear in **Pending Membership** and, where matching records are found, **Duplicate Submissions**. A contact match uses normalized phone numbers (including alternate phone) or email; names also flag possible matches, including reordered name tokens. A single contact + name match is suggested but never treated as identity verification. Select the correct record, verify the person's identity, and approve selected additions. Changed values are unchecked by default and must be selected deliberately. Blank or matching answers do not overwrite the original profile. New people are created only after verification; a matching contact cannot create a second member.
5. Export filtered CSV or use the member register's dashboard. A final-year student can later update to Graduated; a relocating youth can give the expected departure date. Submitted updates preserve a complete source response, including repeat submissions after review. The member register's History action shows recorded before/after changes since installation of the upgrade. No profile changes occur merely because a public form is submitted.
6. A completely new set of questions can be created for a new data collection campaign with its own QR link, while preserving the existing register. Keep `full_name`, `phone` and/or `email` for safe identity review. Membership-category forms permit selective merging and new-member approval; visitor cards can selectively link to an existing member after identity verification, but cannot create a member. Event/prayer/feedback responses remain separate.

### Visitor and QR system

- `first-timer.html`: first-time visitor card; requires name, call number, date, follow-up choice and form consent. Optional fields include title, WhatsApp number, gender, marital and work/study status, ministry interest and born-again status.
- `member-update.html`: general membership update.
- `form.html?f=youth-update`: youth information update.
- `qr-cards.html`: print-ready first-timer, membership and youth posters.
- `assets/qr-first-timer.png`, `assets/qr-member-update.png`, `assets/qr-youth-update.png`: individual codes for slides and signage.

These codes intentionally point to the existing official domain. They should only be displayed after the corresponding new live pages and backend have passed the launch tests. Each future form gets an individually generated QR code. For attendance, create a dedicated event-category form or share the check-in link on an event detail. Codes are not proof of physical presence; review attendance/registration as necessary.

## GitHub Pages deployment

1. Back up the existing repository and live ZIP. Do not overwrite the live site while testing.
2. Extract the package and commit its contents at the repository root (the directory with index.html). Preserve the original `CNAME` and `.nojekyll`.
3. Work on a staging branch or separate preview repository first. The public Git repository must NEVER contain private member exports, real submissions, administrator passwords, secret keys or confidential pastoral data. The bundled database SQL contains only public content, definitions and schema.
4. Once approved, publish from the existing GitHub Pages source branch/root and keep the existing custom domain. Verify HTTPS and DNS as required by GitHub Pages. The previous site's common URLs (programs.html, prayer.html, updates.html, bbc-quiz.html, watch-live.html, news.html) remain available.
5. Test the domain and old URL routes. Submit the valid sitemap in Search Console if the church controls it. The old Analytics ID is included; optional analytics is not loaded on sensitive form/exam pages and only starts following a visitor's opt-in using the footer control.
6. Store the project URL and browser key in the public configuration only, and review quotas. Never publish private exports.
7. After go-live, scan QR posters from a different phone, test submission end to end and verify that only approved roles can see the responses.

## Launch acceptance tests (do before using real data)

- Desktop/tablet/mobile: navigation, links, readable layouts, keyboard navigation, search, event filtering/calendar download and dark mode.
- Media: podcast episodes stream directly from the church’s RSS audio enclosures. The browser refreshes the public RSS catalogue with a 10-minute local metadata cache and retains an offline catalogue snapshot. Oasis Sermon Radio shuffles messages and can automatically continue when a sermon ends; it is on-demand radio, not a synced live broadcast. Video listings use a verified YouTube channel snapshot and the official playlist for additional recent videos. The separate listening window continues playing during website navigation. Actual playback requires internet access. LIVE status for YouTube is administrator-managed.
- Check proxy/image/file links and church map pin. Verify actual offering details and consent policy.
- Public browser without admin session: published content is readable; no access to `members`, `submissions`, unpublished entries, `admin_roles`, `exam_questions`, `exam_codes`, `exam_attempts`. Test direct REST requests using only the public key and confirm access denied/empty results, including member history and matching/review RPCs. Verify roles cannot cross categories or edit owner-only settings.
- Visitor form: check required consent, submit a fictional test visitor, confirm admin can review, then remove the test record. Try closing form; check old and stale form versions cannot submit.
- Membership: import dummy CSV, open youth form, submit fictional updates, compare and merge, check matching and the old schema snapshot. Verify blank replies do not clear existing info. Remove fake records.
- BBC: create a test exam with sample questions; check that no correct answers appear in browser responses and no camera/mic is requested. Verify deadline and unique access codes, scoring and result CSV. Ensure code reuse only resumes an unsubmitted, unexpired attempt. Review the integrity model and authorise certificates only after validation.
- Verify backup and restoration procedure; do not publish exports. Check optional analytics, offline public pages, install prompt and calendar imports.
- PWA is designed to cache selected public informational pages only, not administrative content, private forms or examination traffic. Calendar .ics files include reminders where supported by the visitor's calendar app. Background push, automated email/SMS and WhatsApp bulk messages need additional provider setup. Keep those disabled until separately approved.

## Remaining content and connections

To complete the full digital ministry roll-out: supply approved church photo albums/flyers, an exact map location, verified contact/giving details, ministry details and leadership, church history, statement of faith, sermon catalogue, weekly devotionals and official BBC question bank. Send an existing youth/member Excel file when ready; never post that file in the public repository.

## Files and tests

- `index.html` and linked pages: public website; `admin/index.html`: staff dashboard.
- `assets/config.js`: public-only connection settings. `assets/data.js`: bundled approved 2027 seed content and forms. `assets/api.js`: Supabase REST/Auth integration. `assets/site.js`: public interactions; `assets/admin.js`: administration.
- `db/schema.sql`, `db/policy-refinement.sql`, `db/seed.sql`: backend setup scripts; `db/seed.json`: portable data.
- `tests/check.mjs`: offline source-level render and data integrity smoke tests. Run `node tests/check.mjs`.
- `assets/QR-LICENSE.txt`: MIT QR generator licence.
- Browser and full Supabase end-to-end testing with authorised roles remain required, especially before accepting real personal data or running an official competition.

### Gallery and media refresh (December 2026)
The homepage and media pages now use actual Oasis worship photographs. Gallery photos use a responsive three-column/two-column masonry layout with original aspect ratios, a featured photo mosaic, category filters and lightbox viewer. The media centre contains a direct RSS-powered radio player, real Spotify, Apple Podcasts and Deezer show embeds, and outbound links to Amazon Music and Anchor (which redirects to Spotify). Sunday service time comes from the published weekly schedule, with a 07:00 Lagos-time fallback. The versioned asset URLs and network-first public service worker prevent new markup from using previous-release CSS/JavaScript; no private forms, admin or API traffic is cached.
The archived 2025 Mighty Men of David album also uses the new photo gallery layout. Its 26 previously external thumbnails are now served as local images of up to 720 pixels.

### Media controls and livestreaming
The media imagery uses the founders' couple photo, a listening congregation, the General Overseer preaching, and a three-photo pastor cover for recent messages. The native audio player offers 0.75× through 2× playback speeds and remembers the preference on the current device. The podcast catalogue revalidates its original RSS feed about every five minutes while the page is visible; the Refresh episodes button requests a fresh check without stopping the current audio. New podcast uploads appear once published in the RSS feed. The local YouTube sermon catalogue is a saved snapshot; the linked official channel and embedded church playlist remain live sources.

YouTube's permanent channel-live embed is not a reliable supported integration. Watch live opens the official channel's /live page by default. To embed the current livestream directly, paste that broadcast's YouTube watch, share, live or embed URL into the church settings field for the current live video. Set live status to live when broadcasting and offline afterward. A fully automatic on-site player would require a supported live-broadcast discovery integration such as YouTube Data API, with appropriately restricted credentials.

### December 2026 / 2027 declaration and calendar transition
- Public declarations use the Africa/Lagos calendar month. December 2026 displays the active 2026 watchword and Crowning Glory, plus a January 2027 preview; from 1 January the preview becomes current and each following month replaces it.
- The declaration page renders full KJV scripture from the editable `scripture_text` content field (one reference and verse per line). Each current or preview monthly declaration has copy/download controls for a branded 1080×1080 PNG; browsers that disallow clipboard images download the PNG instead.
- The calendar includes the verified December 2026 diary and 2027 dates, defaults to upcoming dates in the current year, and supports browsing past dates, year navigation and selected-year ICS export.

### Video archive (YouTube Live tab)
The video portion of the sermon catalogue uses verified recordings listed in the church's YouTube Live tab, not its podcast playlist. The December 23, 2026 snapshot includes 90 broadcasts. The Recent messages card plays the first (latest) verified broadcast, with a link to the entire current Live archive. The podcast RSS still refreshes automatically; the saved video catalogue requires an update for newly streamed recordings (the Live tab link always shows the channel's current archive). Update the video array with verified video IDs, titles, `source: "youtube-live"` and chronological `streamOrder`. Titles matching the podcast feed share Watch and Listen controls.

### Original YouTube video thumbnails
Video cards display the actual 320×180 YouTube broadcast thumbnails, cached as six optimized local WebP contact sheets. The catalogue records each thumbnail's sheet and zero-based column/row (5 columns × 3 rows). Media cards use 16:9 thumbnails on both desktop and mobile, and use the original YouTube thumbnail URL as a fallback if a local sheet fails. Newly added recordings without sheet coordinates use their original YouTube thumbnail directly.

### Bible in a year and KJV reader
- `bible-plan.html` is a 365-day reading schedule: 929 Old Testament chapters and 260 New Testament chapters, in canonical order within each testament (Genesis–Malachi and Matthew–Revelation). The default is 1 January 2027 for the upcoming church year, or January 1 of the current year for later first-time visitors. Readers can set a personal start date. Progress, settings and completion marks live only in their browser's local storage, not the church database.
- Each day's Read all passages control opens `bible.html?day=N` with its actual chapters. The standalone reader can select any book/chapter, change text size, and navigate forward/back. It supports downloading the complete schedule as CSV.
- The KJV text is the standardized public-domain 1769 text courtesy of eBible.org and the CrossWire Bible Society, sourced from https://ebible.org/details.php?id=engkjv (https://ebible.org/Scriptures/eng-kjv2006_vpl.zip). All 66 books, 1,189 chapters and 31,102 verses are preserved in eleven compressed local datasets (`assets/bible/`, loaded as needed). For a browser that cannot decompress them, the reader has an online KJV API fallback. Previously fetched blocks can be served from the public site cache offline.
- `node tests/bible-plan.mjs` validates the entire corpus, unique complete plan coverage, date handling, and actual local decompression.

### Additional Bible translations
The on-site Bible reader and reading plan offer three complete public-domain translations: KJV, Berean Standard Bible (BSB), and World English Bible Protestant Edition (WEB). The two added translations are from eBible.org's official public-domain verse-per-line exports: https://ebible.org/details.php?id=engbsb and https://ebible.org/details.php?id=engwebp. Both cover all 66 books and 1,189 chapters. The WEB source includes five empty verse records, omitted from visible text, and the BSB source has intentionally skipped verse numbers; the reader preserves each edition's actual numbering. The preferred translation is saved locally in the browser; chapter/day navigation carries it forward, and switching translations does not reset progress. NIV, NKJV, NLT and AMP are available as clearly labeled links to the corresponding readings on Bible Gateway, rather than unlicensed full-text copies. In total the complete reader datasets are compressed and loaded on demand.

### Expanded intake and prayer routing

- The First-time Visitors admin section filters by title, gender, marital status, work/study, ministry interest and born-again status. Member Register has corresponding profile filters; both exports include distinct call and WhatsApp numbers.
- Member/youth update forms retain their education and relocation fields. The existing `phone` key remains the call number, while `whatsapp_phone` is optional and participates in duplicate detection (including cross-matches against call or alternate numbers). No existing contact numbers are copied or inferred.
- Both standard intake forms include an optional prayer request and separate permission to share contact details with the prayer team. The server routes the prayer text to `prayer-request` under the private prayer category, and removes the prayer fields from the original visitor/member submission before storage. Prayer and counselling staff see requests in Prayer Requests; membership-only staff do not see prayer text. Prayer submissions without opt-in omit identity/contact fields.
- Published ministry titles automatically synchronize the standard ministry and preferred-department dropdowns. Selecting a ministry links to its existing public details page. Changes to the published list update the form version.

### Birthday and visitor identity review

- First-timer, membership and youth forms collect an optional birthday as separate day and month choices. The canonical `birthday_month_day` key (MM-DD) connects to the existing imported birthday records. No birth year is requested or inferred. Original import source notes remain privately preserved; routine register exports show day/month only.
- The First-time Visitors and Member Register screens include birthday columns and a month filter. The form builder supports a `birthday` field type. February 29 is accepted, impossible days and full birth dates are rejected.
- Every visitor or membership submission is compared privately with the register immediately. Existing visitor responses were backfilled without altering their content or review status. A strong match shows additions and changes in the response list and appears in Duplicate Submissions. A visitor can be linked to an existing profile by an administrator, but cannot create a new member automatically. Visit date, referral, follow-up permission and born-again status stay on the original visitor card. Prayer content continues to route to the confidential prayer inbox.


## Church Operations & My Oasis (release r20)

The public website remains on GitHub Pages; member and admin personal data remain in Supabase. Apply `db/operations.sql` then `db/operations-hardening.sql` and `db/operations-notifications.sql` after the previous membership review migrations on a fresh project. These migrations are already applied to the live church database. New private tables have RLS and deny direct client access: the authenticated invoker RPC validates account ownership, staff role, unit assignment and enrolled authenticator assurance. Never upload exported member or operational records to this repository.

### Staff workflow
- Admin → Church Operations: create a service/programme/class (or select a diary event and confirm time), publish it, open registration or check-in, share its QR, verify individual passes or manually check in a registered member or walk-in guest. Self QR entries are self-reported and visibly different from staff-verified entries. Close the session and mark attendance complete only after usher reconciliation. The recent-attendance report uses the last three completed service sessions and makes no claim that unrecorded members were actually absent.
- Track first-time visitors and consent, assign membership officers, set dates and stages; manage confirmed unit membership separately from visitor interest. Owner assigns an approved, verified, linked leader account; leaders only see names and roles within their assigned unit. Membership staff review independently verified member account links and select requested profile fields individually.
- Prayer/care staff have restricted appointment cases, officer assignment, follow-through statuses and confidential notes. Original requests remain in the existing prayer dashboard.
- Use programme report CSV, manual payment statuses (no bank transfer processing), authorised printable participation certificates, guest check-ins and attendee feedback. Custom supplementary registration questions remain in the existing Form Builder; they are not automatically identity-linked to a programme. 
- Filter roster contacts and birthdays; export CSV/VCF only for authorised work. Communication templates are copied manually, no automated bulk SMS/WhatsApp delivery.
- Owner security screen: activity metadata, private deleted-record recovery, private backup export and an importable weekly calendar reminder. Restoration recreates the selected record, not all deleted relationships. A private backup export is not a full database dump and must be stored outside GitHub in encrypted, church-controlled storage. No scheduled external backup is configured. Review provider usage dashboards.
- Staff with a verified TOTP authenticator must use an AAL2 session; existing unenrolled staff continue to sign in. Enrol in Security & recovery. If a staff member loses their device, the authorised Supabase administrator must safely reset their factor. Enable leaked-password protection if available on your plan.

### My Oasis account
Visit `/member/`. Email confirmation is required. Public sign-up uses Supabase's configured email provider and redirect allow-list; if links return to the homepage, open My Oasis and sign in after verification. Verify real email delivery and signup limits before church-wide rollout; configure a trusted custom SMTP provider if necessary. Portal account requests never automatically match a member by name or phone. Staff may approve event-only accounts without linking a membership record; independently verify any profile link. Programme passes and BBC result tokens are private. Members can link a submitted BBC exam using its original access code or private attempt token. Personal Bible reading progress can be saved per year or imported from the existing device-only plan; saved sermons, department status, programme feedback, care requests, practice Bible quiz and approved participation certificates are accessible from My Oasis. No private data is stored in public HTML or cached by the public service worker.

### Verification
`node tests/operations-render.mjs` exercises staff and member screen rendering and role/caching structure. Existing Node test suites remain in `tests/`. `node tests/operations-browser.mjs` is an optional real-browser test using only synthetic API fixtures; install a working Chromium/Playwright environment or set CHROMIUM_PATH. Database checks use synthetic transactions rolled back after testing, never real congregation entries.

### My Oasis review inbox (r19 and later)

Owner and membership staff see account and profile-update counts on the admin home and header. Counts refresh every 30 seconds while the dashboard is visible, on return to the tab and after reviews; this is an in-dashboard notice, not an SMS, email or push service. The inbox opens directly to My Oasis accounts and profile changes. Member selectors search the authorised register by name, call number, WhatsApp or email; event-only staff may search names from their restricted directory. Staff still independently confirm identity before linking. Install `db/operations-notifications.sql` on a new backend after operations hardening.


## Oasis Connect — release r20

No change to public church content or existing membership records. Admin → Church Operations now includes Leadership reports, extended Department workspaces, automated Communications and Security & recovery. My Oasis includes a private notifications inbox, opt-in preferences, unit meetings and announcements, an independent installable member experience and optional background device notifications.

### Backend deployment and delivery

Apply the release migrations in order on a fresh backend (do not reapply to the existing project): `operations-connect.sql`, `operations-connect-schedule.sql`, `operations-push.sql`, `operations-connect-network-hardening.sql`, `operations-test-isolation.sql`. The schedule uses the private `connect_tick` function every 15 minutes, with server-only random worker authentication. Deploy the two source files in `edge/oasis-notifications/index.ts` and `edge/oasis-device-push/index.ts` as Supabase Edge Functions named oasis-notifications and oasis-device-push respectively. Functions authenticate their scheduler calls with the private token before accessing the server-only delivery operations. Browser clients cannot claim deliveries or see server credentials. The VAPID key pair is created by the push worker and kept in the private backend; device messages are generic alerts by default, with optional encrypted previews. Compatible installed browsers require explicit user permission; test real devices before rollout. iOS needs a home-screen web app. Sign-out attempts to unsubscribe the current device.

Resend SMTP was configured and tested by the website owner separately for authentication. To activate ordinary email messages, create a **separate** sending-only API key limited to notifications.oowbc.com.ng, and save it privately in Supabase Edge Function Secrets named `OASIS_RESEND_API_KEY`. Never share or commit the key. In Church Operations → Communication, the verified owner with AAL2 must queue a test to their own verified email, wait up to 15 minutes, confirm receipt and enable automatic delivery. Until activation, emails are paused except explicitly requested tests. The worker prepares up to eight messages per execution and caps application attempts at 60/day and 1,800/month (authentication SMTP uses the same Resend quota separately). Retry requests use stable provider idempotency keys. Messages older than 48 hours are skipped. Visitor welcomes are queued on staff review/merge only when the visitor explicitly allowed contact and supplied email; duplicate email welcomes are limited. Optional programme reminders, birthdays and BBC exam reminders require separate My Oasis preferences and contact consent. BBC result notices occur when a result is linked to the member account, not an unlinked exam submission. No private prayer data, scores or profile details are included in emails/device alerts.

### Security and backups

Owner can require MFA for every staff account only after all current staff have a verified authenticator and the owner is signed in with AAL2. Newly appointed staff should enrol an authenticator via My Oasis before the owner assigns their role. Do not enable mandatory MFA or remove verified factors unless the owner has a recovery plan. Existing staff must use their enrolled factor. Network scheduler functions are intended for server-side use only. Provider-managed pg_net grants may remain after revocation; keep net, cron and oasis_private out of the Supabase Data API exposed schema list. pg_net's non-relocatable extension metadata may still trigger the provider's extension-in-public advisory. Leaked-password protection remains a separate Supabase setting if offered by the plan. Intake has defensive form-level burst protection alongside the earlier honeypot/duplicate checks; this is not CAPTCHA and does not replace monitoring.

Private admin backups now encrypt locally before download using AES-256-GCM with PBKDF2-SHA256, unique random salt/IV, and a passphrase of at least 14 characters. Verify backup files in the browser using the same password; verification decrypts and authenticates the file, then shows counts only. Store passphrases separately from files. The export is not a full PostgreSQL disaster-recovery dump (excludes login credentials, tokens, exam answer keys and worker secrets). Calendar reminder, last recorded export and verification dates help maintain a weekly routine. No automatic external copy has been configured: choose independent church-controlled encrypted storage before enabling it. The existing deleted-record recovery feature is separate; test full recovery in an isolated project before relying on it.

### Reports and departments

Leadership reports are role-restricted. Owner/membership can view member growth snapshots, recorded visitor return stages, education/relocation records and names with no check-in in the last three completed services; events staff receive attendance aggregates only. No recorded attendance is not evidence of absence; first-timer returns reflect manually recorded follow-up stages. Membership snapshots begin at release deployment, never backdate imported members. Reports include completed/provisional status, self and staff verified attendance, CSV and weekly/monthly trends. Approved leaders may schedule meetings, record attendance, complete meetings and post private announcements for their assigned unit. Active unit members can see their own unit meetings/announcements; cross-unit access is blocked. No information is sent to unrelated members.

Testing: `node tests/connect.mjs` verifies encryption/decryption and tamper detection, report grouping and source access boundaries. Existing tests include synthetic role-based render and browser fixtures. Real device push reception, Resend delivery with the private key, authenticator enrolment and full disaster recovery require owner acceptance testing. No real member names, contact details, birthdays, passwords, secrets or submissions belong in this public repository.


### Device notification previews and sermon alerts (r21)

Run `db/operations-push-previews.sql` after the earlier push and channel-isolation migrations. Deploy all three files in `edge/oasis-device-push/` together. From My Oasis → Account security → Device notifications, enable the device, then choose **Show notification previews** and optionally **Turn on new sermon alerts**. Existing devices default to generic alerts until explicit opt-in. The browser shares its per-subscription public encryption key and authentication secret privately with Supabase. Actual message text is RFC 8291 encrypted for that device and only allowed for ordinary greeting, programme, registration, test, sermon and public Bible Challenge reminder notices; private profile, exam result, account and department notices stay generic. First-timer welcomes without a linked device remain email-only. Preview text may appear on a device lock screen; turn previews off to hide it.

The existing protected scheduler checks the fixed public Oasis podcast RSS about hourly. A silent baseline records the first successful poll. Fresh episodes published within the last 48 hours and not already seen create deduplicated in-app notices and push only for devices opted into sermon alerts. These are not bulk emails; YouTube-only uploads are not watched by this feed. Feed errors do not disrupt normal notifications. With previews on, sermon notifications show the episode title and open the media centre. No extra hosting service is required. `node tests/push-previews.mjs` independently decrypts synthetic ciphertext and verifies RSS parsing and service worker fallback. A live device test is required to verify browser delivery.

### Easy notification setup (r22)
A member who signs in with a verified My Oasis account sees an optional, non-blocking setup card. The card requests browser permission only after the member presses the phone notification button; ordinary lock-screen previews can be unchecked, and optional email reminders are a separate explicit choice. "Email only" works without browser permission. "Not now" is remembered on the device for that account. Members with older partial notification setup see a one-time invitation to finish, and a device that is unsubscribed on sign-out can opt in again after returning. The home page has a Get church alerts link to My Oasis. Individual delivery controls remain under Notifications and Account security. Apply `db/operations-notification-onboarding.sql` after r21: independent device reminder consent permits birthdays, registered programme reminders and published BBC reminders without implicitly granting email consent, while preserving earlier explicitly opted-in email reminders. Revoked device-only reminder consent suppresses queued push. Existing personal-record and visitor consent rules are unchanged. `node tests/notification-onboarding.mjs` verifies explicit permission, separate phone/email opt-in, dismissal, and blocked-browser fallback using synthetic browser fixtures.

### Owner-controlled encrypted weekly snapshots (r23)

Apply `db/automatic-backups.sql`, `db/automatic-backups-destination.sql` and `db/automatic-backups-offsite-consent.sql` after r22; deploy `edge/oasis-backup/index.ts` with the same protected worker-token/service-role pattern as other server workers. The scheduler checks readiness every 15 minutes but creates a new snapshot only when the owner has enabled it and seven days have elapsed (or on owner request). It is disabled initially. The owner uses an AAL2 session in Church Operations → Security & recovery → Automatic encrypted backups → Set up automatic backups. Choose a long recovery passphrase, generate the RSA-OAEP 3072-bit recovery-key file, download it and select it back to verify it before activating weekly snapshots. The private key is encrypted locally using the existing AES-GCM/PBKDF2 wrapper; only public SPKI and its SHA-256 fingerprint are sent to Supabase. Store private recovery-key copies separately from ciphertext and passphrase. Do not share them or upload them to the backup folder.

The service-role worker captures an explicit allowlist of church application tables, including exams, results, profiles, membership, form submissions, attendance, ministry records, account references, and content. It seals the snapshot with a fresh AES-256-GCM key wrapped by the owner's public RSA-OAEP key. The private DB stores only the encrypted envelope, checksum and status. A 40 MB storage ceiling protects the free database; only older snapshots already confirmed copied independently can be pruned (latest eight retained). Unconfirmed backups are not pruned. The admin may request, pause, resume, download, and verify encrypted files; verification decrypts locally and records checksum-matched verification. A one-time protected off-site folder URL is stored in private configuration, not this repository. Off-site transfers require the owner's explicit authorization of the church-controlled private folder and copy only ciphertext. The external copy worker is independently scheduled and must verify size and checksum before recording copy success. A scheduled task may fail if its connectors or execution environment become unavailable; check backup status and independent copies. Keep the offline `backup-recovery.html` with the encrypted files as a no-network local recovery verifier; never export plaintext except in an authorized isolated recovery environment.

This is an application-data snapshot, not a full PostgreSQL dump or a complete provider/account disaster-recovery system. It deliberately excludes password hashes, authentication tokens, MFA secrets, active access codes, device subscriptions, worker/API credentials and uploaded Storage file bytes. Existing user IDs and email references are retained to support controlled account recovery and password resets. Keep separate encrypted official PostgreSQL dumps and separately back up storage objects if uploads are used; restore only in an isolated project with documented account migration. No automatic backup can start before the owner generates and verifies the recovery key. `node tests/automatic-backups.mjs` tests synthetic encrypted recovery, tamper and wrong-key rejection.

### Clean page addresses
Each public root HTML page (except `index.html`, the GitHub Pages `404.html` handler and the isolated offline `backup-recovery.html`) is also served through its directory-style address, e.g. `/ministries/`. Old addresses remain valid and canonical tags and the sitemap prefer clean addresses. After editing an original HTML file, run `python tools/sync-clean-routes.py`, then `python tests/clean-routes.py`. The password recovery callback remains `/reset-password.html` for the existing Supabase allowlist; `/reset-password/` is an additional request entry point. New first-timer, membership and youth QR codes resolve to `/first-timer/`, `/member-update/` and `/youth-update/` respectively. Old QR images and legacy links remain usable.

### BBC examiner-controlled rounds and fair-play monitoring
Open Admin → BBC Exams → Questions. Import or enter up to 200 questions, tick the common main examination set and save; unticked questions become private reserves. From Results choose Create tie-breaker after the main exam closes, select the tied mark and schedule a draft. Only eligible tied accounts receive the copied reserve set; review and publish the draft separately. Original marks are preserved. Release results only after the round closes and flagged attempts are reviewed. An active resume rotates the write token, so an older tab cannot submit further changes. Browser navigation displays one question at a time.
Optional camera and microphone checks (off by default) require informed permission. Two small JPEGs (start and submit, where supported) are private to BBC organisers and expire after 30 days; a daily database job purges expired photos. No audio/video stream or recording, speech recognition, or face recognition is retained. A sustained local audio-level indicator may flag noise, not cheating. Do not use flags alone for disqualification. Provide guardian consent and an appropriate supervised alternative where needed. Snapshots are temporary evidence, not included in the ordinary private application backup.

### Targeted communications
Admin → Church Operations → Communication → Send a message to selected members. Select eligible verified, approved, opted-in accounts, choose notifications (inbox plus opted-in devices), email or both, review counts and confirm. Email-only messages never populate the inbox or device queue. Email is deliberately unavailable while the existing email service is disabled. Recipients without an eligible profile cannot receive direct messages; no unverified member-directory email is used. History distinguishes queued, provider-accepted, failed/skipped and read-in-app. The worker rechecks consent and member linkage before delivery; existing quotas apply. 

### All-access analytics dashboard (28 December 2026)

The Admin dashboard's **Analytics** section is available only to authenticated full-access administrators whose existing verified-account/authenticator checks pass. The database enforces this separately from navigation. The report uses recorded membership snapshots, current portal/member totals, non-test attendance and published event records, visitor follow-up and communication statuses. It supports 7/30/90/365-day, current-month and custom ranges (WAT), aggregate CSV for Excel, and browser print/save PDF. Current membership, account and subscriber totals are labelled as snapshots. Missing demographic fields are explicitly unrecorded.

Public web/media analytics count visits and media starts automatically using daily first-party aggregates. No analytics opt-in prompt, random browser ID, cookie or third-party analytics script is required. The older optional-analytics preference no longer suppresses anonymous measurements (explicit disable-all preferences and DNT/GPC remain respected), and old browser identifiers are cleared. There is no site-level switch for ordinary visitors. Previously opted-out browsers can restore their earlier site preference on the privacy page or the all-access dashboard; existing explicit off preferences and browser privacy signals are preserved. The default counters contain no browser ID, account ID, IP, full URL, raw referrer, form contents, or location. Private forms and portal page views are excluded; public sermon playback through My Oasis is included only as anonymous media activity. Page visits restored from the back/forward cache count as new visits; anonymous keepalive requests improve delivery during navigation. The dashboard refreshes every 15 seconds while visible. Previous totals are retained, but unique people cannot be determined from identifier-free counts. Earlier Google Analytics history is not imported. Data expires after 400 days; daily limits and bounded dimensions protect storage.

Production migrations: `supabase/migrations/20261228032838_oasis_analytics_dashboard.sql` and `supabase/migrations/20261228034039_oasis_default_anonymous_analytics.sql`. Both the identifier-free daily table and optional browser table are private, deny direct client reads via RLS, and feed only the guarded owner-only aggregate report. Ingestion validates allowlisted categories; the default endpoint does not accept an identifier. The retention job deletes only expired analytics rows, and existing church records are unchanged.

Admin form responses, account approvals and member-requested profile updates use compact, searchable review inboxes with pending/new indicators and paged rows; the existing detailed review dialogs retain authorised decisions and original submissions.

Run `node tests/analytics.mjs`, `node tests/admin-navigation.mjs` and `node tests/security-portals.mjs` for regression checks.

### Returning visitors and attendance identity (28 December 2026)

- **Admin → Attendance desk:** download the branded permanent welcome poster in PDF or PNG. The same card is on the admin overview. The service-specific QR also works without a My Oasis login; the permanent QR selects the currently open meeting.
- QR attendance records members, first-timers and visitors before full registration. A remembered OWBC-V number plus the registered phone still works; people who forget their number can confirm a unique compatible name/phone match. An email conflict or ambiguous identity is not merged. The confirmation screen displays only the details the person entered, partially masked, and never authorises account or profile access.
- In the **Visitor identity review** section, full-access administrators can verify and link a disputed check-in to an existing visitor or member, or confirm a genuinely distinct visitor. Unresolved attendance is counted provisionally without allocating a visitor ID. Duplicate same-service records are superseded rather than deleted. Review reasons are audited.
- Membership/first-timer forms and ordinary programme registration use the same explicit identity confirmation. A full first-timer receipt can retain an earlier OWBC-V number even if the short attendance form had no email. Verified email receipt claims and staff-approved My Oasis account linking remain required. BBC, milestone and confidential pastoral forms keep their existing workflows.
- Attendance analytics include service/weekly/monthly/annual recorded check-ins, category breakdowns, returning visits, current linkage of first-visit cohorts, pending identity reviews and CSV. Full-access owners can search individual member/visitor numbers for attendance and linked programme registration histories. A registration is not itself evidence of attendance; self-reported check-ins are labelled. All new reports are access-controlled.
- SQL migrations are in `supabase/migrations/`; `node tests/attendance-identity.mjs` runs the mock UI state test. The separate Playwright test uses fictional data and requires a working browser installation.
