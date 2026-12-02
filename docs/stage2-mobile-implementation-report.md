# Stage 2 mobile implementation report

Date: 2026-11-30 (Africa/Nairobi). Project: `F:/qrsms/systems/hansard_mobile`.
Backend inspected read-only: `C:/Users/Josphat.Malombe/hansard`.

## Delivered scope

The Stage 1 shell, typography, light/dark themes, protected session handling and
permission-aware navigation now host operational screens backed by actual Django
contracts. No production data or demonstration records are bundled.

- Dashboard: actual section counts, recent authorized resources, activity and
  contextual entry points, with Nairobi's date.
- Proceedings: paginated search and supported server filters; creation, metadata
  update and start/conclude/cancel; historical transition timestamps; metadata
  completeness; participating houses/sessions and parliamentary context.
- References: paginated authorized selectors for houses, terms, sessions,
  committees and members; committee membership, glossary and context; member and
  committee detail routes. Participant inputs use member mandate IDs.
- Proceeding workspace: participants and agenda CRUD in draft; reporter assignment
  creation/update, own lifecycle actions, manager cancellation and access grants/
  revocation. Accounts without a directory API use administrator-supplied UUIDs.
- My Work: actual assignments, statuses, scopes, integer intervals and due dates;
  explicitly loaded-content search/filter/sort and navigation to the parent.
- Recordings: proceeding-scoped pagination and filters, metadata editing, upload,
  direct capture, preparation/retry/archive, job state/errors and prepared chunks.
- Upload recovery: durable creation identity, streamed hashing and numbered parts,
  accepted-part reconciliation, pause/resume, abort and deliberate local removal.
- Audio: reusable protected FLAC streaming, byte-range seek, speed, buffering,
  recording-relative position and assignment-constrained chunk selection.
- Transcription: actual capabilities/models/languages/diarization, explicit consent,
  durable job creation, paginated work units, lifecycle polling and cancellation.
- Raw transcripts: version selection; paginated segments, speakers, speaker turns,
  word timings and quality/gaps; loaded-text search, seek and timestamp highlighting.
  The source transcript has no editorial mutation controls.
- Global search and paginated activity navigate to supported operational resources;
  editorial/report/publication destinations retain their Stage 1 placeholders.

## Routes

| Route | Screen |
| --- | --- |
| `/overview` | Operational dashboard |
| `/proceedings` | Proceedings list; master-detail on wide screens |
| `/proceedings/:id` | Proceeding detail and operational tabs |
| `/my-work` | Assigned reporting work |
| `/recordings`, `/transcription` | Authorized proceeding selection |
| `/proceedings/:id?tab=recordings` | Recording list inside its proceeding |
| `/recordings/:id` | Recording workspace, preparation, chunks and transcripts |
| `/uploads` | Pending transfers, uncertain creation recovery and retained captures |
| `/transcription/jobs/:id` | Job detail and unit monitoring |
| `/transcripts/:id` | Read-only synchronized transcript |
| `/search`, `/activity` | Global search and activity history |
| `/directory/members/:id`, `/directory/committees/:id` | Reference details |

Nested routes are guarded by effective view permissions. The server still checks
each resource; a navigable route does not confer recording or transcript access.

## Integrated backend endpoints

All paths below are relative to the configured `/api/v1/`. Existing Stage 1 auth
endpoints remain unchanged. Source inspection covered integration/security docs,
OpenAPI, serializers, URL configuration, views, services and permission policies.

| Domain | Actual requests |
| --- | --- |
| Workspace | `GET bootstrap/`, `dashboard/`, `search/`, `activity/` |
| Parliament | `GET parliament/houses/`, `terms/`, `sessions/`, `members/`, `members/{id}/`, `committees/`, `committees/{id}/`, `committees/{id}/members/`, `committees/{id}/glossary/`, `committees/{id}/context/` |
| Proceedings | `GET/POST proceedings/`; `GET/PATCH proceedings/{id}/`; `POST start/`, `conclude/`, `cancel/` beneath that detail |
| Participants/agenda | `GET/POST proceedings/{id}/participants/` or `agenda/`; `PATCH/DELETE` child detail |
| Assignments | `GET/POST proceedings/{id}/assignments/`; child `PATCH`; child `POST start/`, `complete/`, `cancel/`; `GET proceedings/my-assignments/` |
| Access | `GET/POST proceedings/{id}/access/`; `POST access/{grant}/revoke/` |
| Recordings | `GET/POST proceedings/{id}/recordings/`; `GET/PATCH recordings/{id}/`; `GET jobs/`, `chunks/`; `POST process/`, `retry/`, `archive/` |
| Multipart | `POST recordings/{id}/uploads/`; `GET uploads/{id}/`; `PUT uploads/{id}/parts/{one_based_number}/`; `POST complete/`, `abort/` |
| Playback | `GET recordings/{id}/playback/` with byte `Range`, optionally `chunk_id` |
| Transcription | `GET transcription/capabilities/`; `GET/POST recordings/{id}/transcription-jobs/`; `GET transcription/jobs/{id}/`, its `chunks/`; `POST cancel/` |
| Transcripts | `GET recordings/{id}/transcripts/`; `GET transcripts/{id}/`, `segments/`, `speakers/`, `speaker-turns/`, `quality/`; segment `words/` |

Proceeding filters use `house`, `parliamentary_term`, `committee`,
`proceeding_type`, `status`, date bounds, `assigned_to_me` and `search` as supported.
Recording lists use `search`, `status`, `source`. DRF opaque next links are retained
and remain constrained to the configured API subtree by the shared client.

## Architecture and dependencies

`features/operations` supplies account-scoped Operations, a cancellable resource
controller, common list/detail views, reference selection and schema-backed forms.
The small `assets/contracts/stage2.json` bundle contains actual backend input
schema definitions and enum references; it is not an invented API. Houses payloads
strip display labels, and optional/nested identifiers are normalized before send.
Backend field errors and conflicts are surfaced without automatic mutation replay.

`operationsProvider` follows authenticated identity and token session generation.
Refresh within the same session preserves work; logout/account replacement closes
controllers, cancels outstanding requests, stops media and clears memory. Pages
cancel superseded searches. Active jobs poll at a controlled interval, back off on
failures/rate limiting, stop at terminal state, and suspend outside the foreground.

New locked dependencies: `just_audio` 0.10.6 (streaming and timing), `file_picker`
13.4.1 (explicit import), `record` 7.2.0 (microphone), `path_provider` 2.1.6
(private paths), `crypto` 3.0.8 (SHA-256), `uuid` 4.6.0 (creation/local identity).
They extend the existing Riverpod/Dio/GoRouter infrastructure.

## Upload and capture integrity

1. Check actual server formats/size and copy selected files into private app storage.
   Streaming whole-file and part hashing runs in an isolate, avoiding full-file RAM.
2. Protect the account-and-server journal with FlutterSecureStorage. Persist a stable
   recording creation UUID before POST, including across ambiguous response/crash.
3. Read the existing server session and send only missing one-based parts using raw
   bytes, Content-Length and X-Part-SHA256. A token-refresh replay reopens the exact
   file range. Accepted bytes come from the server, not optimistic client counters.
4. Expired/failed/aborted sessions create a new upload session against the same
   recording. An uncertain result preserves the original recording creation ID.
5. Confirm `has_original` after completion before deleting the imported private copy.
   Pause, cancellation, connectivity loss or uncertain completion retains recovery
   material. The selected user's source file is never deleted.

Microphone recording requires explicit user initiation and platform permission.
Capture metadata is saved before native start; pause/resume/stop and elapsed time
are visible. App suspension pauses capture. Upload requires explicit confirmation.
Microphone originals remain private and recoverable until explicit confirmed
removal; the UI distinguishes them from incomplete transfers. There is no automatic
background uploader or microphone start. File removal verifies canonical ownership
inside the app's private audio directory.

Only metadata is encrypted by the secure-store journal. Audio files rely on private
application storage and platform/device protection; this is not an application-level
audio encryption claim. No recordings/transcripts are placed in shared preferences,
logs, external analytics or a cross-account content cache.

## Audio and transcript integration

`AuthenticatedAudioSource` adapts protected backend FLAC byte ranges to
`StreamAudioSource`; its experimental package surface is isolated. API requests use
the shared refresh-aware client. A backend-issued signed HTTPS location is consumed
only in memory through a separate anonymous client; Authorization is never sent to
storage. Other redirects/insecure delivery are rejected. Cancellation closes streams.

just_audio uses a private local HTTP proxy. Android allows cleartext only to localhost
and 127.0.0.1; iOS allows local networking. Production remote API and signed storage
remain HTTPS. Android microphone permission and iOS usage text were added. These
native configurations have not been built or exercised on a device in Stage 2.

`StudioAudioController` owns the player and reports recording-relative integer
milliseconds (`baseMs + native position`). It rechecks recording/proceeding access
before loading. Whole recordings are withheld from segment-only reporters; a chunk
must fit physically, including padding, inside the allowed interval intersection.
Unresolved timeline alignment fails closed. Permission loss stops playback.
This conservative policy also withholds whole-recording playback from reporting
accounts with no whole-proceeding assignment; an absent eligible interval does not
grant unrestricted playback.

Transcript segment ranges are half-open `[start_ms, end_ms)`. Null timing remains
null and cannot seek/highlight. The reader lazily builds paginated segment rows;
search covers explicitly loaded text. Speaker labels come from actual diarization/
identification data, never fabricated parliamentary identities. Prepared chunk
selection and transcript version selection are paginated.

## Transcription and backend issues

Submission rechecks classification and recording state, requires backend enabled/
configured/permitted capabilities and explicit external-processing consent, sends
actual model/language/diarization/assignment values, and retains one creation UUID
for an uncertain submission. Restricted material is refused in the UI and backend.
Public-source material requires its actual external-processing permission. Internal
material still requires the backend's explicit sensitive grant and configuration;
bootstrap does not expose all of those decisions, so the server is authoritative.

An eligible proceeding owner without an assignment can use owner coverage; the
server verifies that narrower assignments do not prohibit it. With one eligible
assignment it is selected initially; multiple assignments require an explicit choice.

Backend gaps found during read-only inspection:

- `transcription/views.py` RetryView calls `self.artifact(nTranscriptionJob)` with
  an undefined identifier. The retry control explains that the current server version
  cannot support it. No broken retry request or backend patch is introduced.
- Playback authorizes resources but offers no time-clipped assignment endpoint.
  Conservative physically-contained chunk playback preserves interval restrictions;
  assignments without a suitable prepared chunk cannot play in this version.
- There is no standalone audio preparation job cancellation/detail endpoint.
  Actual jobs/chunks are monitored; recording archive is the supported lifecycle action.
- There is no user/account directory endpoint. Assignment/access forms accept active
  account UUIDs obtained from the administrator.
- There is no global recordings/job list, proceeding session filter, My Work server
  sort/search, or proceeding-specific activity filter. The UI uses parent workspaces
  and clearly identified loaded-page filtering instead of fabricating parameters.
- Internal transcription authorization is not fully advertised by bootstrap.

Backend files and backend configuration were not modified.

## Validation and deferred acceptance

Final validation: `dart format .` passed (40 files); `flutter analyze` passed with
zero issues (24.4 seconds); all 59 focused tests passed (82 seconds), with no
failures or skips. Android manifest/network XML, iOS plist syntax and Dart UTF-8
decoding also passed. These are source checks, not native runtime verification.

See `stage2-validation.json` for the machine-readable results. Validation uses synthetic
files and mocked Dio transports. Focus includes actual parameter names/pagination,
durable and concurrent creation, session/access cleanup, polling lifecycle, interval
intersection, nullable timestamp synchronization, authenticated ranges/refresh,
signed delivery credential isolation, SHA-256 and multipart interruption/recovery.

No `flutter run`, emulator, device, APK/native build, real parliamentary upload,
live transcription or Gradle troubleshooting was performed in this stage.

Stage 4 must verify native microphone permission/interruptions, encoder output,
background/foreground and process-death recovery, private storage behavior, native
FLAC seek/rate and signed delivery, real large-file upload/expiry/token rotation,
backend permission/classification matrices, full widget/golden regressions and
end-to-end preparation/transcription using approved synthetic fixtures.

## Stage 3 extension interfaces

- Reuse `RecordingListScreen(proceeding:)` and `RecordingDetailScreen(id:)` for
  source context; do not duplicate upload/capture or preparation state machines.
- Reuse `StudioAudioController(op)` and `StudioAudioPlayer(controller:, recording:)`.
  `load(recordingId, chunk:)`, `seekRecording(recordingRelativeMs)`, `positionMs`, `baseMs`
  and `maxMs` define the timeline interface. Selection must retain assignment checks.
- Reuse `TranscriptScreen(id:)` for immutable source browsing and the
  `TranscriptSegment` parsing/`activeAt(int)` timing contract. Editorial text must be
  separate backend working-transcript state; raw source segments remain immutable.
- Use `Operations.get/page/mutate` and ResourceController for authenticated,
  cancellable state; `Operations.create/retryCreation` for durable idempotent creation
  where the backend implements `client_creation_id`. Do not apply that key blindly
  to endpoints without such a contract.
- Keep route guards in `app_router.dart`/`destinations.dart`; additionally use fresh
  resource `permitted_actions` and backend revision fields for editorial mutations.
- Preserve Stage 1 theme/widgets, safe error parsing, session generation fences,
  protected recovery ownership and the Stage 2 recording-relative time convention.
