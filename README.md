# Hansard Studio Mobile

A private Flutter workspace for parliamentary reporting. Stages 1–3 provide
authentication, a permission-aware operational dashboard, proceedings, assignments,
recordings, resumable uploads, audio capture/playback, transcription and read-only
source transcripts, audio-synchronized working documents, independent review,
canonical compilation and final approval. Document generation, publication and
archive screens remain Stage 4 work. Django remains the authority for business
rules and resource access.

## Setup and run

Validated toolchain: Flutter 3.47.4 / Dart 3.13.3. Android requires SDK 23 or newer;
use Android Studio's current SDK/JDK setup. iOS requires a Mac with Xcode and
institutional provisioning. Dependency versions are locked in `pubspec.lock`.

```powershell
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1/
```

`API_BASE_URL` must end with `/api/v1/`. Debug defaults to the Android emulator's
host alias, `10.0.2.2`. Profile/release builds require an explicit HTTPS URL.
Optional `--dart-define=API_TIMEOUT_SECONDS=25` configures connect/send/receive
timeouts. Invalid production configuration displays a configuration message.
No production address or credential is embedded in the source.

For a physical Android device on the same trusted network, use the workstation's
LAN IP, for example `http://192.168.1.50:8000/api/v1/`. For USB development:

```powershell
adb reverse tcp:8000 tcp:8000
flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1/
```

Start the backend using its own documented environment/launcher, bound to
`0.0.0.0:8000` for LAN devices, and explicitly add the appropriate host to Django
`ALLOWED_HOSTS`. Permit the port only on a trusted development network. Do not
disable JWT, permission checks or production HTTPS. Native Android does not need
browser CORS exceptions. This stage does not change backend configuration.

The backend is in `C:/Users/Josphat.Malombe/hansard`. Start with its
`docs/frontend-integration.md`, `docs/openapi.yml`, `docs/api-endpoints.md` and
`docs/security-review.md`. Sign in with an administrator-provided existing test
account. This app has no public registration or password reset.

## Architecture and packages

```text
lib/
  main.dart, app.dart          startup, provider scope, app themes
  core/
    api/                      scoped Dio client, uploads/downloads, DRF pages
    auth/                     session controller, rotation, user/access models
    config/, errors/          environment validation, safe DRF error parsing
    storage/                  platform-protected token-pair persistence
    routing/                  shared destinations and GoRouter guards
    theme/, widgets/, utils/  visual tokens, reusable components, validation
    providers.dart            Riverpod dependency and preference ownership
  features/
    auth/                     login and session recovery
    dashboard/                identity and authorized entry points
    profile/                  actual profile, password, appearance, logout
    workspace/                responsive shell and intentional placeholders
    operations/               authenticated resource state, recovery, schema forms
    proceedings/              proceedings, references, assignments and access
    recordings/               private capture, upload recovery and streaming player
    transcription/            job creation/monitoring and read-only transcripts
    search/                   global search, activity and reference detail
    editorial/                session drafts, structured editor, review and compilation
```

| Dependency | Purpose |
| --- | --- |
| flutter_riverpod | Dependency injection, session/preference observation |
| dio | JSON API, cancellation, multipart and streamed binary communication |
| go_router | Declarative navigation and direct-route protection |
| flutter_secure_storage | Android protected ciphers / device-bound iOS Keychain |
| shared_preferences | Non-sensitive appearance preference only |
| just_audio | Streamed authenticated audio, seek, speed and position observation |
| file_picker | Explicit selection of an existing audio file |
| record | Explicit microphone capture, pause, resume and stop |
| path_provider | Private application audio and recovery paths |
| crypto | Streaming SHA-256 for original files and individual upload parts |
| uuid | Durable client creation identifiers and private local file names |

The session controller is also a ChangeNotifier for GoRouter's refresh contract.
Riverpod exposes its state stream to widgets. Domain repositories or generated
model layers are not added until a concrete feature needs them. Tests substitute
a small session-store interface and Dio adapters without a mocking dependency.

## Authentication lifecycle

1. Read the URL-scoped token pair from protected storage; do not expose a cached
   profile while its session is being checked.
2. Fetch `bootstrap/` for identity, effective sections, capabilities and explicit
   sensitive grants. Temporary startup failures offer retry/sign-out and retain
   credentials without exposing a protected workspace.
3. Attach bearer access tokens only to the configured API origin and subtree.
   On 401, share one refresh future, persist both rotated tokens in one protected
   value and replay each waiting request once. Late old-token failures reuse the
   replacement rather than rotating again. Redirect following is disabled.
4. Treat rejected refreshes as ended sessions. Preserve credentials for connection
   failures, timeouts, rate limits and server failures. Mutation/network failures
   are not automatically retried. Server validation remains authoritative.
5. Logout hides account state immediately, serializes credential deletion and
   attempts server revocation. A local generation fences stale responses and
   token writes. Offline logout reports unconfirmed remote revocation.

`GET/PATCH auth/me/` supports actual profile data. Only first name, last name
and phone number are writable. `auth/change-password/` revokes old sessions;
after success, sign in with the new password. The app validates minimum length
12 and confirmation; Django supplies its remaining password validators.

No password, token, confidential body or media is logged. There is no analytics.
Transcript/API responses stay in memory. Account-and-server-scoped recovery
metadata uses protected storage; pending upload copies and retained microphone
originals use private application storage. External transcription requires explicit
consent and backend authorization. Android disables backup
and device transfer and protects screenshots with FLAG_SECURE. Lifecycle changes
cover Flutter content. Credential deletion failure is surfaced for retry.

## Navigation and permissions

Use `destinations.dart` for both visible links and protected route decisions.
Group names are shown descriptively; they never grant access. Effective user
permissions, bootstrap `effective_sections` and `capabilities` select destinations.
Empty access is a valid account state. The server authorizes every actual record.
Use resource-detail `permitted_actions` and fresh revision data for future actions.

Phones have three stable destinations: Overview, Workspaces and Profile. The
Workspaces list contains only authorized areas. Tablets use a rail; at 1100
logical pixels a grouped sidebar exposes the workflow. All forms/content scroll,
respect safe areas and accommodate the keyboard. Auth and permission redirects
also apply to direct navigation; return paths are an allowlist of internal routes.

## Design conventions

`StudioColors`, `StudioSpace` and `StudioTheme` centralize forest/paper/charcoal,
restrained gold, typography, 4/8/16/24/32/48 spacing, 8–12px component corners,
thin borders and zero-elevation cards. Prefer normal theme text styles and
semantic ColorScheme values so dark mode remains coherent. Use the shared brand,
status, failure, skeleton, empty-state, search, confirmation and snackbar widgets.
Avoid one-off colors, unnecessary animation and fabricated records.

Manrope and Source Serif 4 are bundled in `assets/fonts/` with OFL licenses.
The original scalable mark is `assets/brand/hansard-mark.svg`. Native icon/splash
assets can be regenerated using Python + Pillow:

```powershell
python tool/generate_branding.py
```

There are no official government emblems. No runtime third-party font/image
service is used. Development API cleartext exceptions are restricted to
`android/app/src/debug/`. The audio package's private loopback proxy has a narrow
localhost/127.0.0.1 exception in the main Android policy and local networking on
iOS; remote production API and signed storage URLs require HTTPS. Release signing must be configured before
distribution; it does not fall back to a debug key.

## Validation

```powershell
dart format .
flutter analyze
flutter test test/stage3_editorial_test.dart test/stage3_widgets_test.dart test/stage2_operations_test.dart test/stage2_widgets_test.dart test/auth_session_test.dart test/contracts_and_navigation_test.dart
```

Stages 2 and 3 use synthetic data and mocked transports. Validation does not launch the app,
build an APK, submit parliamentary recordings or create live transcription jobs.
Comprehensive regression, native builds and real backend/device integration are
deferred to Stage 4. The suite covers login, restoration, rotation/concurrency/late failures, invalid
refresh, temporary network failures, cancellation, logout, profile/password
contracts, route guards, permission visibility, validation and responsive layouts.
Visual baselines are in `test/goldens/` and load actual bundled fonts. Review
render changes before regenerating with `flutter test --update-goldens`.
Run visual checks on a consistent Flutter version/OS to avoid raster differences.

On this Windows workspace, the project is on `F:` and Pub's cache is on `C:`.
`android/gradle.properties` disables Kotlin incremental compilation because its
relative cache paths fail across those drives. This affects build speed, not
application behavior. Kotlin compilation also runs in the Gradle process to
avoid this workstation's stale daemon/RMI connection retries. These settings follow the
[Kotlin compilation documentation](https://kotlinlang.org/docs/gradle-compilation-and-caches.html).

Manual integration acceptance on an authorized test account: sign in, restart,
wait for access expiry and resume, edit supported profile fields, change password
and sign in again, verify role-appropriate destinations and logout both online
and offline. Do not use production/confidential records for screenshots or tests.
See the [Stage 1 report](docs/stage1-mobile-implementation-report.md) and
[Stage 2 implementation report](docs/stage2-mobile-implementation-report.md) for
actual validation, integrated endpoints, backend limitations and Stage 3 interfaces.

## Editorial, review and compilation

Open Editorial from a proceeding, recording, raw transcript, dashboard or My Work.
Resume an existing human working document or create a separate copy from a pinned
AI version, manual text or pasted text. Raw transcripts remain immutable. The
document canvas supports structured blocks, explicit speaker identification,
verification, timing, provenance, issues, human-controlled suggestions and server
history. Phones use tool sheets; large screens provide a secondary panel.

Text autosaves after 850 ms, in serialized batches of at most 50 operations.
Saved means acknowledged by Django. An interrupted request keeps its exact UUID,
revision and payload for explicit retry. Conflicts preserve local text and show
original, server and local versions with per-block reconciliation choices. Source
word timings are evidence only; edited text is not automatically realigned.
Ctrl+S saves, Ctrl+F finds loaded text, and Ctrl+Alt+Space toggles loaded audio.
Use the source panel for these shortcuts and for original recording/version links.

Unsaved editing drafts and uncertain workflow actions remain in memory during the
authorized session. Leaving offers save, stay or explicit session retention.
Process death loses unsaved editing drafts; there is no offline recovery promise.
Working/report creation receipts reuse the existing platform-encrypted recovery
journal. Logout/account replacement clears session state; access-loss cleanup
also clears sensitive resource controllers and editor buffers.

Mark ready and submit are separate decisions. Submission pins an immutable
revision and freezes editing. Review uses the submitted document, frozen speaker
identities and submission-scoped source evidence. Historical required corrections
remain visible; reporter addressing and independent reviewer resolution are
different actions. Returned work opens a new correction revision before resubmission.

Editors compile accepted contributions on Django, inspect exact immutable report
revisions, reconcile coverage/issues and request independent final approval with
the exact revision UUID, checksum and report version. Approval does not publish.
Assignment completion remains explicit, using accepted coverage and the newest
submitted source's version receipt when institutional submissions exist.

See the [Stage 3 report](docs/stage3-mobile-implementation-report.md),
[validation record](docs/stage3-validation.json) and consolidated
[Stage 4 correction checklist](docs/stage4-backend-and-integration-checklist.md).

## Operational workflows

Proceedings supply the recording and transcription workspace. Reference selectors
load real houses, terms, sessions, committees and member mandates. My Work filters
and sorts loaded assignments; global proceeding filters are sent to the server.
All lists retain DRF pagination. Resource actions use current `permitted_actions`.

Import creates a private copy, hashes it off the UI isolate and journals a stable
creation ID before contacting Django. Recovery reconciles the server's accepted
parts, sends missing one-based parts with SHA-256 headers and confirms finalization
before deleting the imported private copy. Pause or an uncertain connection keeps
the recovery material. Microphone originals remain available until explicitly
removed. Foreground uploads pause on app suspension; there is no background worker.

The reusable player streams protected processed audio with shared JWT refresh and
byte ranges. Signed delivery uses an anonymous HTTPS transport, without forwarding
API credentials. Segment-only reporters can play only prepared chunks fully inside
their assignments because the backend does not expose interval-clipped delivery.
Transcript timestamps are integer recording-relative milliseconds; missing timing
remains missing. Raw source transcripts are read-only.

Transcription requires a ready recording, backend capabilities, assignment context
where applicable and explicit external-processing consent. Restricted proceedings
cannot be submitted. The current backend transcription retry view contains an
undefined identifier; retry is unavailable until that server defect is corrected.
No backend files are modified by this implementation.

Primary package/platform references: [shared preferences](https://pub.dev/packages/shared_preferences),
[Flutter network policy](https://docs.flutter.dev/release/breaking-changes/network-policy-ios-android).
