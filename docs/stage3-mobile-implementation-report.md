# Hansard Studio Mobile — Stage 3 implementation report

Date: 30 November 2026, Africa/Nairobi.

## Delivery and authoritative contracts

Stage 3 adds the editorial workspace, working creation, structured audio-assisted
editing, optimistic autosave/recovery, history/comparison, speakers, verification,
issues, suggestions, readiness, immutable submissions, independent review and
corrections, compilation, compilation issues, final approval and explicit
institutional assignment completion. Export, publication and archive screens
remain deferred. No backend files, configuration or parliamentary records were
modified. No live mutation/provider request was executed.

Read-only backend review covered `docs/frontend-integration.md`, `docs/openapi.yml`,
`docs/api-endpoints.md`, both editorial API guides, Stage 6/7 reports, editorial
models/formal models, serializers, views, URLs, permissions and creation, engine,
quality, suggestion, snapshot, review, compilation, invalidation, completion and
approval services. Existing frontend reports, validation, API/session lifecycle,
resource controllers, routing, forms, theme, transcript and private audio code
were reviewed and reused. The Django source determines payloads and decisions.

## User interfaces and routes

| Route | Interface |
| --- | --- |
| `/editorial` | Working/submission/compilation lists; real status, proceeding, recording, assignment and own-work filters; loaded-result search; pagination |
| `/editorial/working/:id` | Structured working document, persistent compact audio, explicit save, conflict reconciliation and tool panels |
| `/editorial/submissions/:id` | Exact submitted snapshot, historical review findings, source evidence, coordination and eligible corrections/withdrawal/invalidation |
| `/review` | Assigned/in-progress reviewer queue; authorized coordinators open scoped submissions |
| `/review/:id` | Assigned review and immutable submitted document with decision controls |
| `/editorial/compiled/:id` | Canonical report, exact revision preview, source manifest, coverage, issues, history and immutable approvals |

Existing overview, My Work, proceeding/recording detail, raw transcript, global
search and activity have contextual editorial links. Direct routes have functional
guards; current resource actions and server services authorize actual operations.
Approved-report search/activity opens compilation for editorial readers and retains
the existing reports destination for document-only readers. Export/archive
destinations remain intentional Stage 4 placeholders.

Working lists focus on title, status, revision, source, assigned reporter, named
recording/proceeding and modification date. Recording/proceeding metadata is fetched
lazily and cached only inside the authorized session because working serializers
return references rather than embedded context. Unsupported server-side search is
not invented: the local field says it searches loaded results.

Phones provide a paper-like lazy document canvas, contextual block menus, keyboard
aware controls and tool sheets. At 1050 logical pixels and above tools can sit in
a 340-pixel secondary panel. The document canvas caps at 900 pixels. Paragraphs use
Source Serif 4 and restrained left/active highlights, without enclosing every
paragraph in a heavy card. Forest/paper/gold, Manrope, light/dark themes and shared
status, error, confirmation and pagination components are retained.

## Architecture and operation identity

New files are under `lib/features/editorial/`:

- `editorial_controller.dart`: session-owned editor registry, draft overlay,
  revision state, bounded atomic dispatcher, exact attempts, workflow receipts and
  explicit UTF-16/code-point conversions.
- `editorial_widgets.dart`: protected-session forms, version-aware action dialogs,
  readiness findings, source evidence and readable frozen paragraphs.
- `editorial_workspace.dart`: discovery, creation, duplicate avoidance and
  existing-document navigation.
- `editor_screen.dart`: lazy paragraph controllers, structured actions, audio,
  linked-block focus, shortcuts and navigation recovery.
- `editor_panels.dart`: speakers, quality/issues, original comparison, linear
  history, suggestions, source metadata and readiness/submission tools.
- `review_screens.dart`: queues, exact paginated snapshots, findings/replies,
  historical correction references, decisions and coordination.
- `compilation_screens.dart`: accepted-source configuration, immutable previews,
  manifests, scope/coverage, issue decisions, independent approval preparation and
  explicit institutional completion.

No dependencies were added. Existing Riverpod, Dio, GoRouter, UUID, protected
recovery and just_audio infrastructure is reused. `Operations.get/page/mutate`
owns authenticated cancellation. `Operations.create/retryCreation` owns durable
creation identity in the existing platform-encrypted journal. Editorial editing
drafts have no disk persistence. Shared `ResourceController` now clears private
rows immediately on session/access cleanup while preserving the server failure.
`ApiFailure.details` retains structured counters, blockers and coverage gaps for
authorized error presentation, without logging bodies.

Every block operation names stable UUIDs. Supported controls include text edits,
insertion/deletion, Unicode caret splits with explicit observed timed boundaries,
adjacent merges with human attribution/overlap decisions, complete-order moves,
timing correction/clearing, speaker creation/correction/merge/bulk attribution,
headings, confirmed procedural events, private notes, verification and issue
creation/resolution. Procedural text edits require explicit reconfirmation through
the structure form. Raw segments/provenance are never written by Flutter.

Working mutations use `expected_revision` and `client_operation_id`. Formal
submission/correction opening also uses the working revision; other workflow
actions use the receiving resource's `expected_version`. Comment decisions load
the fresh comment version from its actual paginated review list: there is no
invented comment-detail endpoint. Compilation issue decisions use the report's
version, not the issue or compilation revision number.

## Autosave, conflicts and recovery

Text changes debounce for 850 ms and dispatch at most 50 operations per batch.
Only one batch is in flight per document. Text typed during a request stays in a
separate overlay; acknowledgment clears only unchanged sent values. Each next
batch uses the actual returned/current server revision. Page loads and refreshes
check revisions before/after reads and stop for reconciliation when a changing
document would otherwise advance a local draft's base revision.

Save states distinguish unsaved, saving, acknowledged saved, interrupted, failed,
conflict and read-only. Timeouts/cancellation/uncertain server responses retain
the exact request body and operation UUID. Retry is deliberate and identical.
Validation rejection allows an explicit release/correction of input with a new
identity. No automatic new-key retry follows an uncertain mutation.

A forbidden mutation is not treated as proof that readable draft content must be
erased. Editors recheck current document read access before sensitive cleanup;
denied actions preserve local corrections when reading is still permitted, and
confirmed read revocation still clears drafts, source rows and pending attempts.
This authorization check updates permissions without advancing a draft's revision.

HTTP 409 retains local text, fetches current server content and offers separately
labeled original/server/local text and per-block choices. Reapplication explicitly
creates a new operation against the inspected revision; it is not a silent
overwrite. Deleted blocks cannot be recreated by a text reapplication. Structural
conflicts require explicit re-entry. A rapidly changing server comparison must be
reloaded before reconciliation. Server history undo/redo is separate from local
text undo and follows the actual linear tip semantics/new revision numbers.

GoRouter exit handling offers stay, save-and-leave, or explicit in-session memory
retention. Switching back reuses the session-owned editor. Submission flushes
pending edits before readiness/decision. Process death loses unacknowledged
editing drafts and in-memory workflow attempts: this limitation is displayed and
there is no advertised offline-editing guarantee. Creation retries use the existing
encrypted recovery journal, which can include protected creation text. Platform
secure-storage behavior still requires native Stage 4 verification.

## Audio and source evidence

`StudioAudioController`, `StudioAudioPlayer`, `TranscriptScreen` and
`TranscriptSegment` are reused. The shared player gains an optional compact layout.
Recording-relative integer milliseconds remain the only audio coordinate system;
untimed blocks stay untimed. Existing load/seek/base/max contracts and conservative
assignment-contained prepared chunks are retained. Missing authorized chunks show
an unavailable explanation; no whole-recording fallback bypasses scope.

The editor supports play/pause, rate, ten-second seeks, recording-relative timeline,
tap-to-seek, loaded timed-block navigation, active-block highlighting and optional
follow scrolling when adjacent blocks are mounted. Tool/issue links focus the
actual stable block, including lazy pages. Follow mode does not fetch or seek
unloaded document pages automatically. Audio ticks update active paragraph state
without rebuilding the full document. Off-screen paragraphs do not keep thousands
of text controllers. Source words/diarization and original raw versions are explicitly
original evidence; edited text is never described as newly word-aligned.

Review reads submission-scoped original segments, not mutable working associations.
Frozen snapshot speaker names/designations are rendered as captured. Compiled
publishable previews also defensively exclude internal notes.

## Review, correction and compilation behavior

Ready/submission/acceptance/approval/assignment completion are separate states.
Readiness displays real verification counts, blockers, warnings and unresolved
coverage. Acknowledgment never fills missing coverage; issue resolution sends
selected evidence UUIDs and the reporter's explanation for backend validation.
Multi-recording contribution readiness uses the distinct backend action and
`for_contribution=true`, without claiming assignment completion or accuracy.

Local and public-source external suggestions remain proposals. Requests identify
selected eligible speech and retain request/operation UUIDs. The existing
foreground-controlled resource polling observes running requests and refreshes
terminal results. Acceptance refreshes document/suggestion eligibility and checks
the current Unicode source span before the backend decision. Stale/manual-only
proposals cannot be silently accepted. External requests require configuration,
functional permission, allowed classification and explicit consent; restricted
content is refused. Internal external suggestions remain conservatively unavailable
until the backend advertises the separate explicit grant/configuration reliably.
No provider credentials or direct provider transport was added.

Submission freezes the exact saved revision without inventing a new working
revision. History shows sequence/status/source revision/checksum. Withdrawals,
review assignment/reassignment, accepted-source invalidation with the complete
explicit dependency list, and correction opening use their actual contracts.
Known reviewer UUIDs are administrator supplied because no user directory exists.

Reviews use immutable document pages and immutable Unicode anchors. General,
block, selected-span and optional timestamp comments, advisory/required severity,
parent replies, reporter addressing and reviewer resolution are distinct. Findings
on earlier submissions/reassigned reviews remain visible. Successor references
never rewrite/remap historical anchors. Returned/withdrawn/superseded work opens
an eligible correction revision, is edited/verified/readied again, and submits a
new immutable successor; required historical corrections remain blocking until
the authorized independent reviewer resolves them.

Compilation sends accepted source choices, optional inclusive submitted ranges,
explicit exclusions/reasons, established extent/reason/evidence, justified alignment
resolutions, verified non-speech evidence, and optional explicit source/block order.
The client does not construct canonical text, deduplicate speech or infer coverage.
Django returns every immutable compilation revision. Current or historical source
manifests, coverage, checksums and issues can be inspected. Issue acknowledgment
does not dismiss a blocker. Resolution sends full compilation options/reason and
requires the server to create/confirm a successor revision.

Approval preparation obtains fresh bootstrap capability/report state, checks
included immutable author IDs and accepting reviewers, and presents the exact
compiled preview/coverage/checksum plus a required statement. The request pins
`compiled_revision_id`, `checksum`, report `expected_version` and operation UUID.
The Django approval service remains authoritative for current source eligibility,
explicit grants, independence and integrity. Approved metadata is read-only;
ordinary reversal/recompilation is not offered. Approval never means publication.

Institutional assignment completion selects the newest submitted source by
`submitted_at` and descending UUID tie-break, matching the backend receipt host.
It sends that source's current version to the editorial completion endpoint.
Assignments without formal sources retain the ordinary proceeding endpoint.
No processing, readiness, submission, review or approval automatically completes
an assignment.

## Integrated endpoint inventory

All paths are relative to `/api/v1/`; identifiers shown in braces are actual UUIDs.

| Methods | Endpoint(s) |
| --- | --- |
| GET, POST | `editorial/working-transcripts/` |
| GET | `editorial/working-transcripts/{id}/` |
| GET | Working suffixes `blocks/`, `history/`, `comparison/`, `speakers/`, `issues/`, `quality/`, `readiness/`, `suggestions/`, `submissions/` |
| POST | Working suffixes `operations/`, `undo/`, `redo/`, `suggestion-requests/`, `mark-ready/`, `mark-contribution-ready/`, `reopen/`, `archive/`, `submit/`, `open-corrections/` |
| GET | Working `blocks/{block_id}/source-words/`, `source-speaker-turns/` |
| GET | `editorial/suggestion-requests/{id}/` |
| POST | `editorial/suggestions/{id}/accept/`, `reject/` |
| GET | `editorial/submissions/`, `editorial/submissions/{id}/`, `{id}/document/`, `{id}/source-segments/` |
| POST | Submission suffixes `withdraw/`, `assign-reviewer/`, `invalidate/` |
| GET | `editorial/my-review-queue/`, `editorial/reviews/`, `editorial/reviews/{id}/`, `{id}/comments/` |
| POST | Review suffixes `start/`, `return/`, `accept/`, `comments/` |
| POST | `editorial/review-comments/{id}/address/`, `resolve/` |
| GET, POST | `editorial/compiled-reports/` |
| GET | `editorial/compiled-reports/{id}/`, `{id}/revisions/`, `{id}/revisions/{revision_id}/document/`, `{id}/coverage/`, `{id}/issues/`, `{id}/approvals/` |
| POST | Compiled suffixes `compile/`, `issues/{issue_id}/resolve/`, `approve/` |
| POST | `editorial/proceedings/{proceeding_id}/assignments/{assignment_id}/complete/` |
| Reused | Bootstrap, proceeding/assignment/participant, recording/chunk, raw transcript/version, parliamentary member/reference and ordinary assignment endpoints from Stage 2 |

There is no invented member-mandate listing, user directory, history restoration,
assignment-clipped audio, approval-validation GET or client-side canonical report.
Member selectors use dated `parliament/members/` identity snapshots (`identity.id`).

## Validation and Stage 4 handoff

Final checks passed: `dart format .` formatted 49 files; `flutter analyze` reported
no issues (14.2 seconds); all 110 focused tests passed (18 seconds), with zero
failures or skips. The suite includes the final denied-action draft-preservation
and confirmed read-revocation regression checks.

See `stage3-validation.json` for final commands, counts and outcomes. Synthetic
mock transports cover creation variants, atomic/bounded saves, serialization,
uncertain identical retries, conflict preservation/reconciliation, Unicode,
source immutability, freeze, speaker/split operations, history, sensitive cleanup,
independent approval checks, snapshot pagination/notes, exact approval payload,
comment versions/anchors, historical correction references, compilation/issue
successors, suggestion invalidation, readiness blockers, coordinator visibility,
explicit completion receipts and phone/tablet/keyboard/lazy-document behavior.

No Flutter application launch, emulator/device, APK/Gradle/native build, live
authentication/integration, real parliamentary mutation or live AI request was
performed. Comprehensive regression/golden review, real audio behavior, maximum
document/load latency, PostgreSQL concurrency and genuine end-to-end workflows
remain Stage 4 acceptance. A 2000-block synthetic lazy-render check is not a
capacity benchmark. The frontend directory has no Git checkout; validation is
source/test based, not a commit/diff claim.

Known defects and infrastructure constraints are consolidated in
`stage4-backend-and-integration-checklist.md`. Additional frontend limits include
memory-only editing recovery, manually declared advanced compilation range/order
UUIDs and invalidation dependencies, bounded original-versus-current comparison
rather than arbitrary historical text restoration, and no automatic unloaded-page
playback follow. None is presented as a backend feature that does not exist.

Stage 4 must consume the existing reports backend. Its narrow
`GET reports/approved-sources/` exposes the approved compiled revision, checksum,
approval and report version without broad editorial rights. Approved generation
uses `POST reports/exports/` with `export_type: approved`, the exact
`compiled_report_revision`, `source_checksum`, finalized `template_version`,
requested formats and durable creation UUID. Django internally calls
`editorial.services.approval.approved_snapshot(..., projection="document")`.
Do not reconstruct from mutable working text. Generation, private download,
publication and withdrawal retain their distinct report/job/publication versions
and later-stage authorization. No Stage 4 endpoint is mutated by Stage 3.
