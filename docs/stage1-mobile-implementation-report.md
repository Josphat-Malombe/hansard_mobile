# Hansard Studio Mobile — Stage 1 implementation report

Implementation date: 30 November 2026 (Africa/Nairobi).

## Scope and delivered behavior

The Flutter starter has been replaced by a private parliamentary workspace with
email/password sign-in, secure session restoration, shared JWT rotation, protected
navigation, a responsive authenticated shell, real account details, profile
editing, password change, local theme preference and logout. Operational workflow
screens deliberately identify themselves as future-stage workspaces. There are
no invented dashboard statistics, records, public signup or password-reset flows.

The original product identity uses a speech/document mark, forest green, warm
paper neutrals and a small antique-gold accent. Manrope and Source Serif 4 are
bundled under their included OFL licenses; there are no runtime font requests.
Android/iOS icon sizes and native launch assets use the same identity. Android
12+ splash resources, older Android launch resources and iOS launch images are
included. System/light/dark themes share centralized component conventions.

## Backend review and source of truth

The Django backend at `C:/Users/Josphat.Malombe/hansard` was treated as read-only.
No accounts, roles, data, backend source or environment settings were changed.
Reviewed sources include README, Stage 9 implementation/security reports, frontend
integration contract, OpenAPI/route inventories, model relationships, account
models/serializers/views/URLs, JWT/DRF settings, bootstrap serializers/capabilities,
effective-section queries, role setup and domain permission/view declarations.
Editorial, review/compilation and report guides establish the future boundaries.

The eight applications are accounts, audit, parliament, proceedings, recordings,
transcription, editorial and reports. The existing `hansard` project composes
bootstrap, dashboard, search and activity without adding an audit read API.
Proceeding access and assignment scope remain independent of functional grants;
restricted access, approval and publication have explicit-sensitive-grant rules.
Immutable raw transcripts, working revisions, submissions, independent reviews,
compilation, approval, exports and publication remain separate lifecycles.

## Endpoints integrated

All paths are relative to the configured `/api/v1/` URL.

| Method | Path | Mobile behavior |
| --- | --- | --- |
| POST | `auth/login/` | Email/password to access + refresh pair |
| POST | `auth/refresh/` | One shared rotation future; persist both replacements |
| GET | `bootstrap/` | Authoritative identity, sections and capabilities for shell |
| GET | `auth/me/` | Refresh actual profile and effective permissions |
| PATCH | `auth/me/` | Only first_name, last_name, phone_number |
| POST | `auth/change-password/` | current_password/new_password; sign in again after 204 |
| POST | `auth/logout/` | Best-effort refresh revocation; guaranteed in-memory removal |

Profile email, staff number, groups and permissions are read-only. Backend
password validators remain authoritative beyond the client's 12-character check.
No dashboard/domain API is invoked merely to populate placeholders.

## Architecture decisions

- Riverpod owns API/session/preference dependencies and exposes session changes.
  A small `AuthController` also supplies GoRouter's refresh listenable; domain
  state does not live in widgets. Only persistence has a narrow test interface.
- Separate Dio transports isolate refresh/login from the authentication
  interceptor. Protected requests replay once. Late 401s reuse the already
  rotated pair; simultaneous failures share one future. Network, timeout, 429
  and service failures preserve credentials. Definitively rejected refreshes
  clear the session. Generation checks fence stale requests and storage writes.
- Tokens are stored as one JSON value in Flutter Secure Storage, scoped to the
  exact backend URL. Persistence operations are serialized. No profile, transcript
  or media is cached to disk in this stage.
- Navigation derives from effective permissions, capability flags and sections,
  never group names. The same destination definitions drive links and route
  protection. Unknown/external return paths cannot redirect out of the app.
- Phones use Overview / Workspaces / Profile. Tablets use a rail. Screens at
  1100 logical pixels and above use a grouped sidebar. Content scrolls and caps
  its width; forms accommodate the keyboard and larger text.
- API helpers support cancel tokens, DRF pages, repeatable multipart factories
  and streamed binary downloads to caller-owned private paths. No automatic
  retry is made for ordinary mutations or uncertain network outcomes.

## Security decisions

No logger/interceptor prints bodies or credentials. No analytics, telemetry or
external parliamentary-content service was introduced. Non-debug configuration
requires HTTPS; request-origin validation applies to both Dio transports and
redirects are disabled. Android cleartext settings exist only in the debug
source set. Android backup/device transfer is excluded, and FLAG_SECURE protects
screenshots/app-switcher surfaces. Flutter also covers content when inactive.
The iOS Keychain item is device-bound; iOS signing/entitlements need verification
on macOS. The theme is the only shared-preference value.

Logout hides identity immediately, clears credentials and fences outstanding
responses. It attempts remote revocation and explicitly reports when offline
revocation cannot be confirmed. A rotation overtaken by logout attempts to revoke
its returned replacement. Existing access tokens remain subject to the backend's
five-minute expiry. Failure to delete protected storage blocks normal restoration
until cleanup is retried; it is not silently reported as successful removal.

## Files and dependencies

Created `lib/app.dart`, replaced `lib/main.dart`, and added:

- `lib/core/api/{api_client,page_result}.dart`
- `lib/core/auth/{auth_controller,token_manager,user_profile}.dart`
- `lib/core/config/app_config.dart`, `core/errors/api_failure.dart`
- `lib/core/storage/session_store.dart`, `core/providers.dart`
- `lib/core/routing/{app_router,destinations}.dart`
- `lib/core/theme/studio_theme.dart`, `core/utils/validators.dart`
- `lib/core/widgets/{studio_brand,studio_widgets}.dart`
- `lib/features/auth/{login_screen,session_screen}.dart`
- `lib/features/dashboard/overview_screen.dart`
- `lib/features/profile/profile_screen.dart`
- `lib/features/workspace/{workspace_shell,workspace_screen}.dart`
- Contract/session/widget regression tests, test support and visual baselines.
- `assets/brand/`, bundled `assets/fonts/` and licenses,
  `tool/generate_branding.py` for reproducible native artwork.

Updated pubspec/lockfile, README, Android manifests/resources/MainActivity/Gradle
minimum SDK and release-signing fallback, and iOS display name, splash images,
icon assets, Keychain entitlement configuration. Existing domain directories are
not pre-created as empty architectural layers; add each feature when implemented.

Existing requested packages retained: flutter_riverpod 3.5.0, dio 5.11.1,
go_router 18.1.4, flutter_secure_storage 11.2.0. Added shared_preferences 2.5.6
solely for appearance persistence. Flutter's material icons supply one consistent
icon set. Pillow is needed only to regenerate native artwork, not to build/run
the app. Exact resolved transitive versions are in pubspec.lock.

## Validation

| Check | Result |
| --- | --- |
| `dart format .` | Passed; 27 Dart files formatted |
| `flutter analyze` | Passed; no issues |
| `flutter test` | Passed; 56 tests, no failures or skips |
| `flutter build apk --debug -v` | Passed; Gradle BUILD SUCCESSFUL in 40 seconds; universal debug APK produced |
| Physical Android startup | Omitted at the user's request to finish handover |
| Live Django account flow | Not performed; no running local service/test credentials |

Build artifact: `build/app/outputs/flutter-apk/app-debug.apk` (174,634,326 bytes).
The final Flutter build command exited successfully with code 0 in 55.2 seconds.
The connected phone was not launched, following the user's final instruction.
The debug artifact uses the default Android-emulator API address; rebuild with
the physical-device URL described in README when testing a real backend.

Tests use synthetic transport fixtures
and identities, not live accounts or parliamentary content. Visual tests load
the actual bundled fonts and cover phone, tablet, desktop, dark mode, keyboard
and enlarged-text behavior. Seven reviewed visual baselines cover login phone/
desktop, overview phone/desktop/dark, profile phone and workspaces tablet. Layout
tests exercise 320×568, 390×844, 800×1024, 1024×600 and 1440×1000 logical pixels.
The 320px keyboard check also doubles text scale.

The Windows build initially exposed Kotlin's cross-drive incremental-cache error
(`C:` Pub cache versus `F:` project). `kotlin.incremental=false` in the project's
Gradle properties resolves that failure using Kotlin's documented switch.
Kotlin daemon/RMI retries were also observed; `kotlin.compiler.execution.strategy=in-process`
avoids that workstation-specific daemon dependency on subsequent builds. Google
engine JAR transfers also stalled/repeated during initial dependency preparation.
Interrupted official transfers were resumed into an ignored local Maven mirror;
resumed ARM64/x86_64 files were checked against Google's published MD5 and their
ZIP CRCs. ARM and embedding artifacts came from the existing Gradle cache. The
mirror uses the exact installed engine revision, with no substituted binaries or
committed repository/mirror changes. It was selected only in the build process
environment, using `FLUTTER_STORAGE_BASE_URL`.

## Known limitations and infrastructure observations

- A running Django service and authorized interactive test credentials were not
  available at the reviewed localhost:8000 endpoint. Live account integration
  has **not** been claimed; no live account was created or modified. A physical
  Android login/session/profile/password/logout acceptance run remains necessary.
- iOS build/device behavior cannot be certified from Windows. Verify Keychain,
  lifecycle cover and signing on a provisioned macOS/iOS environment.
- Android release signing is intentionally unconfigured. The template's debug
  signing fallback for release has been removed. HTTPS backend deployment and
  institutional signing are required for distribution.
- Server-side token rotation has no cross-client single-use transaction guarantee
  (existing backend security report). The mobile app serializes rotation within
  its process; independent devices must have independent refresh tokens.
- Lost refresh responses can be ambiguous after server rotation. They are treated
  as temporary failures initially, not immediate proof of expiry; a subsequent
  definitive rejection requires sign-in. No backend security was relaxed.
- Bootstrap operational statuses do not prove worker/provider/PDF health. No
  provider, recording, transcription, document or publication job was started.
- Future downloaded files must have explicit private storage, retention, cleanup
  and signed-URL policies. The low-level helper introduces no persistent cache.

## Stage 2 integration points

Use the shared client and fresh bootstrap for `/dashboard/`, `/search/` and
`/activity/`; preserve exact backend count/date semantics and 25-item pagination.
Register domain providers inside their own feature directories, cancel work on
dispose/session changes and avoid retaining sensitive state across identities.
Authorize record actions with detail `permitted_actions`, current revisions and
the backend response; a global capability alone never supplies resource access.
Respect durable creation/operation UUIDs, optimistic revisions, assignment and
classification boundaries. Future uploads must persist local recovery metadata
and retain original audio until server finalization is confirmed. Do not wire
AI actions merely from a configured-key flag or silently transmit content.
