# Hansard Studio User Guide

This guide covers the Flutter application in this workspace and the Django
service in the adjacent `hansard` repository. The guide is based on source,
tests and repository documentation; it is not a report of a live deployment.

## Contents

1. [How the system works](#1-how-the-system-works)
2. [Users, roles, and permissions](#2-users-roles-and-permissions)
3. [Page-by-page walkthrough](#3-page-by-page-walkthrough)
4. [Reporter workflow in detail](#4-reporter-workflow-in-detail)
5. [Live demo script](#5-live-demo-script)
6. [Common problems and how to diagnose them](#6-common-problems-and-how-to-diagnose-them)
7. [Source-reference appendix](#source-reference-appendix)

## 1. How the system works

### One sitting, from setup to archive

1. **Set up the proceeding.** A Reporter creates a proceeding and enters its
   type, date, participating House or Houses, and any known term, session,
   committee, venue, language and notes. A new proceeding is `draft`. The
   creator automatically receives a default `whole_proceeding` reporter
   assignment. Participant and agenda information can be added while the
   proceeding is still a draft.
2. **Start the proceeding and arrange coverage.** The owner can move it from
   `draft` to `in_progress`, assign another active reporting-permitted user, and
   grant or revoke proceeding access. Reporter assignments can cover either a
   whole proceeding or a time interval in that proceeding. Starting an
   assignment changes it from `assigned` to `in_progress`; it does not start
   transcription.
3. **Capture or import audio.** Under the proceeding's `Recordings` tab, a
   Reporter can capture audio with the Android microphone or import an existing
   supported file. Uploads are resumable. Finalizing the upload queues audio
   preparation; the recording normally moves through `uploading`, `uploaded`,
   `processing` and `ready`. Preparation produces a private playback copy and
   ready audio chunks. This processing is separate from speech recognition.
4. **Transcribe, if authorized and wanted.** A Reporter explicitly opens
   `Transcribe` on a ready recording and selects the language, model and
   reporting assignment. The Reporter must give the in-app external-processing
   consent. The request creates a durable job; assignment creation does not.
   The job may finish as `succeeded`, `partial`, `failed` or `cancelled`.
   A transcript created this way is a read-only raw AI source, not an edited
   report.
5. **Create and edit a working document.** The assigned Reporter creates a
   separate working transcript from a pinned raw transcript, from manual text,
   or from pasted/imported text. In the editor, the Reporter checks the text
   against playable audio, corrects the words, handles speakers and timing,
   records editorial issues, and saves changes to Django. A working document
   is `draft` until it passes readiness checks and is marked `ready`.
6. **Submit and review.** `Submit for independent review` creates an immutable
   snapshot of the exact working revision and freezes ordinary editing.
   An Editor with reviewer-assignment permission assigns an eligible, distinct
   Reviewer. The Reviewer starts the review and either accepts the contribution
   or returns it with findings. A returned contribution is not silently
   editable: the Reporter opens a correction revision, addresses the requested
   changes, marks the new revision ready, and submits it again. The Reviewer
   separately confirms whether required corrections are resolved.
7. **Compile and approve.** An Editor creates the canonical report for the
   proceeding and compiles accepted contributions into a new immutable report
   revision. The Editor reviews the source order, coverage and compilation
   issues. Approval is a separate action on one exact revision and checksum;
   the proceeding must be concluded and the approver must be independent of
   the contribution authors and accepting reviewers.
8. **Generate, publish and archive.** An Editor or Publisher with the
   applicable rights requests a document from an exact approved source. The
   generated PDF is still not a publication. A Publisher explicitly publishes
   that approved PDF, with a release reference and metadata. The current
   publication is available in the authenticated Studio archive, subject to
   proceeding access. There is no anonymous public website/API publication in
   this implementation.
9. **Complete reporting work.** Assignment completion is an explicit action,
   not a side effect of submission, review acceptance, compilation or approval.
   For institutional submissions, completion checks accepted contributions and
   coverage; it can be blocked if work is pending, returned, incomplete or has
   unresolved required corrections.

The order is not one rigid wizard. Audio preparation and proceeding setup can
proceed independently once a proceeding exists. Recording a sitting can happen
before or after its proceeding is created, but the file must be imported under
the target proceeding. Transcription is optional: the Reporter can use manual
or pasted text. Editorial suggestions are optional and separately controlled.
Submission/review/compilation/approval are institutional workflow steps; draft
document generation is available separately and does not submit or approve
anything. Publication is always a separate decision after approval and PDF
generation. Archiving here means authenticated Studio access, not automatic
transfer to another Parliament records system.

### Keep these records distinct

| Record | What it is | What it is not |
| --- | --- | --- |
| **Recording** | The accepted original audio attached to a proceeding, with private prepared audio and processing history. | A transcript or a report. |
| **Raw transcript** | An immutable, versioned speech-recognition result, with its source audio version, timing and coverage evidence. | A corrected human transcript. |
| **Working draft** | A separate human-editable document tied to one recording and active reporter assignment. | A replacement for the raw transcript or a formal submission. |
| **Submitted revision** | An immutable snapshot of one exact ready working revision, with review history. | The mutable working draft or an approved Hansard. `Accepted` means accepted contribution, not approved report. |
| **Compiled report** | A canonical proceeding/report-type record whose compilation creates immutable revisions from accepted contributions and explicit coverage/evidence. | A live view of drafts or a submitted transcript. |
| **Published output** | An approved PDF explicitly released as a publication with a reference and release metadata. | A generated draft, an approved-but-unpublished report, or anonymous public access. |

Statuses are attached to different records; they do not form one global status
column. For example, a proceeding may be `concluded` while a transcription job
is `running` and an assignment is `in_progress`.

The principal implemented status sets are:

- Proceeding: `draft`, `in_progress`, `concluded`, `cancelled`.
- Reporter assignment: `assigned`, `in_progress`, `completed`, `cancelled`.
- Recording: `uploading`, `uploaded`, `processing`, `ready`, `failed`,
  `cancelled`, `archived`.
- Transcription job: `queued`, `running`, `succeeded`, `partial`, `failed`,
  `cancelled`.
- Working transcript: `draft`, `ready`, `archived`.
- Submission: `submitted`, `under_review`, `returned`, `accepted`, `withdrawn`,
  `superseded`; Review: `assigned`, `in_progress`, `returned`, `accepted`,
  `cancelled`.
- Compiled report: `draft`, `compiled`, `approved`, `archived`. Export
  generation: `queued`, `running`, `succeeded`, `partial`, `failed`,
  `cancelled`. Publication: `published`, `withdrawn`.

## 2. Users, roles, and permissions

### Default groups actually created by the backend

Run `python manage.py setup_roles` after migrations to create or update the
four default groups. The command is idempotent and preserves additional
permissions administrators have added. Group names are descriptive; Django
permissions, resource grants, assignment ownership and status checks decide
what actually works.

| Default group | Main work enabled by its default permissions |
| --- | --- |
| **Reporter** | Read parliamentary references; create and manage owned proceedings and assignments; capture/upload, prepare and play audio; request eligible transcription; create/edit working documents; submit and respond to review; generate own draft documents. |
| **Reviewer** | Read authorized proceeding/audio and transcription evidence; read and decide assigned reviews; read approved sources and documents. |
| **Editor** | Read authorized proceeding/audio/transcription and editorial sources; coordinate reviewers; compile reports, reconcile compilation issues and approve eligible reports; generate approved documents. |
| **Publisher** | Read the narrow approved-document/publication material; generate approved documents; publish or withdraw authorized publications and inspect withdrawn history. Publisher does not receive raw transcript, review or audio-playback permissions by default. |

No default **Coordinator** group or role exists. Proceeding reporting
coordination is a combination of the Reporter group’s permissions and
proceeding ownership. In particular, assigning reporters requires
`proceedings.assign_reporters` and `proceedings.add_reporterassignment`, and
the actor must be an authorized owner of that proceeding. Review coordination
is a different action, enabled for Editors by
`editorial.assign_reviewers`. The Editor must also have current access to the
proceeding.

Other accounts can have direct permissions or custom groups. Django's
`is_staff` and `is_superuser` are administrative account flags, not workflow
roles. User and Group changes in Django Admin are restricted to superusers.
Superuser status does not bypass proceeding resource access or the explicit
sensitive-access rules.

### Create accounts and assign groups in Django Admin

1. Sign in as a Django **superuser** at `/admin/`.
2. Open **Users** and choose **Add user**. Enter the email and required
   password; add first and last name, phone number and staff number if known.
   This project uses email as the login name. There is no public registration
   or client-side password reset.
3. Save the user, open the user record, and under **Access** set **Active**.
   Add the relevant **Groups** (Reporter, Reviewer, Editor or Publisher).
   Use **User permissions** only for deliberate direct grants; do not make a
   person a superuser just to enable a workflow.
4. For additional groups, open **Groups**, create or edit the group and select
   its permissions. Prefer `setup_roles` for the standard groups.
5. For operations, also grant the user access to the specific proceeding.
   The proceeding owner does this from its `Access` tab. Creating a reporter
   assignment grants the assigned Reporter proceeding access automatically;
   assigning a Reviewer does not.

To confirm the deployed setup, inspect **Users** → the account’s **Groups** and
**User permissions**, then **Groups** → the group’s actual permission list.
The app's `Profile & settings` page shows group names, not a complete
permission audit. The authenticated API's `auth/me/` reports effective domain
permissions, while `bootstrap/` reports `effective_sections`,
`capabilities` and `explicit_sensitive_permissions`. Deployed group contents
can differ from `setup_roles`; always check the deployment rather than
assuming these defaults.

### Permission layers and action checks

These are separate gates:

1. **Functional permission:** for example, `recordings.upload_recording` or
   `editorial.submit_transcript`, granted directly or through a group.
2. **Proceeding access:** the user must be active and have the relevant
   proceeding permission and be its creator or have a current `Proceeding
   Access` grant. A group never grants access to every proceeding.
3. **Assignment scope:** editing requires the user's own active assignment
   matching the recording; reviewer actions require a review assigned to that
   reviewer. Assignment does not grant reviewer proceeding access.
4. **Workflow state and freshness:** the proceeding, recording, assignment,
   submission, report revision and permissions must still be eligible at the
   moment the action is checked.
5. **Sensitive classification:** a restricted proceeding needs an actual
   `proceedings.access_restricted` grant; managing its access/classification
   additionally needs `proceedings.manage_restricted_access`. Superuser
   wildcard permission is deliberately insufficient for these explicit
   grants.

| Major action | Default group(s) | Additional backend conditions |
| --- | --- | --- |
| Create a proceeding; edit metadata; add agenda/participants | Reporter | Active user, required proceeding permissions and owner relationship. Participant/agenda data is frozen after `draft`. |
| Start, conclude or cancel a proceeding | Reporter | Owner and current `permitted_actions`; valid current state. Restricted operations need sensitive grants where applicable. |
| Grant/revoke proceeding access | Reporter | `manage_collaborators`, authorized owner and open proceeding. Revoking a reporter's access also cancels that user's active assignments. |
| Assign reporters | Reporter | Authorized owner, `assign_reporters` plus assignment model permissions; selected reporter must be active and have `report_proceeding`. A whole assignment conflicts with any other active coverage; segment coverage cannot overlap. |
| Capture/import, upload or prepare audio | Reporter | Current proceeding access, recording permissions and reporting capability. Audio must pass format/content checks; preparation jobs have their own status and retry rules. |
| Play audio / download original | Reporter, Reviewer, Editor | Current proceeding access plus `play_recording` or `download_original`. Publisher's default group has neither. See the segment-audio implementation discrepancy in [Reporter workflow](#4-reporter-workflow-in-detail). |
| Request transcription | Reporter | `ready`, finalized recording; `add_transcriptionjob`, reporting and playback permissions; eligible assignment/owner coverage; configured and enabled provider; classification policy and explicit in-app consent. Restricted material is never eligible for external transcription. |
| Create/edit and mark a working document ready | Reporter | `ready` finalized recording and the user's active assignment, current access, editing permissions and unchanged pinned coverage. A frozen submitted/under-review/accepted document cannot be edited normally. |
| Submit or respond to corrections | Reporter | Own eligible assignment and working document; readiness blockers cleared; exact expected revision/version. Submission freezes an immutable revision. |
| Assign/start/return/accept a review | Editor assigns; Reviewer decides | Editor needs `assign_reviewers`; candidate reviewer must have access and review permissions. Reviewer must be assigned, cannot review their own contribution, and required corrections must be resolved before acceptance. |
| Compile and reconcile issues | Editor | Current proceeding access, `compile_report`/`resolve_compilation`, accepted source contributions and explicit coverage/evidence. Compilation makes a new immutable revision. |
| Approve | Editor | `approve_report` must be explicitly present on a real user/group grant; exact current revision/checksum, concluded proceeding, readiness and an independent approver are required. |
| Generate draft / approved output | Reporter for draft; Editor or Publisher for approved | Appropriate source and exact revision must be visible; output generation is a queued job and can fail or be partial. |
| Publish / withdraw | Publisher | Explicit `publish_report` / `withdraw_publication`; current proceeding access; exact approved revision, checksums and valid PDF; concluded proceeding; release policy. Institutional/public distribution modes are disabled until configured. |
| Access archive | Default groups with archive rights | Current proceeding access and the right to the selected archive kind; withdrawn history has an extra permission. Archive access is authenticated, not anonymous. |

## 3. Page-by-page walkthrough

### Navigation and compact index

On phones, the stable bottom navigation is **Overview**, **Workspaces** and
**Profile**. On tablet there is a navigation rail; at wide sizes a grouped
sidebar lists available workflow destinations. Search is in the top bar as
**Search workspace**. Hidden links are permission-filtered, and direct routes
are guarded too.

| Route / page name | Who normally sees it | What it is for |
| --- | --- | --- |
| `/login` — **Welcome back.** / **Sign in** | Any active account | Email/password authentication. No user signup. |
| `/session` — session recovery | Any returning account | Shows **Opening your workspace…** while checking; on failure, retry or **Sign out on this device**. |
| `/overview` — **Overview** | Any authenticated user | Permission-aware operational dashboard, counts, recent work and activity. |
| `/workspaces` — **Workspaces** | Any authenticated user | Lists the workflow destinations available to that account. |
| `/profile` — **Profile & settings** | Any authenticated user | Profile fields, password, appearance and sign-out. |
| `/proceedings` — **Proceedings** | Users with proceeding view permission | Find/create proceedings and enter the detail page. |
| `/my-work` — **My work** | Reporter-section accounts with assignment view permission | Assigned proceeding coverage and status. |
| `/recordings` — proceeding picker, then **Recordings** | Users with proceeding and recording permissions | Choose a proceeding, view its recordings, import or capture audio. |
| `/uploads` — **Private audio & upload recovery** | Users with recording upload access | Resume/pause or cancel local/server uploads and inspect pending creation recovery. |
| `/transcription` — proceeding picker, then transcription workspace | Users with proceeding, recording and transcription-job or transcript view | Choose a proceeding and inspect its transcription jobs and source transcripts. |
| `/transcription/jobs/:id` — transcription job detail | Authorized job readers | Job state, progress, chunks and eligible retry/cancel actions. |
| `/transcripts/:id` — raw transcript detail | Authorized transcript readers | Read-only text, segments, speakers, quality and coverage; optionally start a working copy. |
| `/editorial` — **Editorial workspace** | Accounts with working, submission or compiled-report access | Working transcripts, submitted contributions and compilation. |
| `/editorial/working/:id` — working editor | Assigned Reporter with current edit access; authorized readers otherwise | Audio-synchronized structured draft and related editorial panels. |
| `/editorial/submissions/:id` — submitted contribution | Reporter/Reviewer/Editor with the relevant resource access | Immutable submission, evidence, status and correction actions. |
| `/review` — **Independent review** | Reviewer; Editor with reviewer-coordination permission | Assigned review queue, or submitted work coordination. |
| `/review/:id` — review detail | Assigned Reviewer or authorized coordinator | Exact submitted document, evidence, comments and review decisions. |
| `/editorial/compiled/:id` — compiled report | Editor; authorized approved-source readers | Preview, contributions, coverage, issues, revisions and approvals. |
| `/reports` — **Document studio** | Users with report export access | Exports, approved sources, templates and publications as permitted. |
| `/reports/exports/:id` — export detail | Authorized requester/source reader | Generation status and available document files. |
| `/reports/documents/:id` and `/preview` — document detail/PDF | User with document view/download permission | Metadata and private PDF preview/download. |
| `/reports/publications/:id` and `/preview` — publication detail/PDF | User with publication and archive access | Current publication, release metadata and PDF. |
| `/archive` — **Parliamentary library** | Users with archive permission | Search/filter published, personal or approved documents allowed to the account. |
| `/search` — **Search your workspace** | Authenticated user | Search only records available under current access. |
| `/activity` — **Workspace activity** | Authenticated user | Operational event feed; not the administrative/legal audit trail. |
| `/directory/members/:id`, `/directory/committees/:id` | Users with the relevant parliamentary view permission | Reference details opened from search or a selector. |
| `/access-denied`, unknown route — **This area isn’t available to you**, **Page unavailable** | Authenticated user | Permission message or invalid route recovery. |

On a narrow phone, feature pages open from **Workspaces**; on wide layouts,
the same destinations appear in the sidebar. Reporting screens are responsive
Flutter screens, not separate web and Android implementations. Android adds
device microphone/file access and protected local recovery. Browser operation
of the Flutter web target was not live-tested.

### Account and shared workspace pages

- **Overview:** shows the current user's name, group labels, permitted
  workspaces, dashboard counts, recent records and recent activity. Counts are
  server-authorized snapshots, not a complete queue. Use **My assignments**,
  **Resume editorial work**, **Review queue**, or **Compilation & approval**
  when shown.
- **Workspaces:** opens only sections allowed by the current permissions. An
  empty list is a valid account state; use **Contact your administrator** in
  the on-screen message.
- **Profile & settings:** **Edit profile** changes first name, last name and
  phone only. **Change password** requires the current password and signs out
  existing sessions after success. **System**, **Light** and **Dark** control
  the device appearance. **Sign out** removes this device's saved session.
- **Search your workspace:** enter at least two characters and optionally
  choose **Result category**. Results show type, status and a short excerpt;
  results are permission-filtered. **Workspace activity** shows operational
  events, not private comments or the full audit log.

### Reporting pages

- **Proceedings:** search the server list, filter statuses and use **Filters**
  for supported parliamentary/date fields. **New proceeding** opens a
  contract-driven form; **Save** submits it. The backend creates the default
  whole-proceeding assignment for its creator.
- **My work:** shows the user's assignments with proceeding, scope, status,
  segment times when relevant and due date. Search/filter/sort operates on
  loaded assignments. **Editorial contributions** opens that assignment's
  editorial view. Selecting a row opens the proceeding, where the reporter can
  start or complete their assignment if currently permitted.
- **Proceeding detail:** the tabs are `overview`, `participants`, `agenda`,
  `assignments`, `access`, `recordings` and `activity`;
  some are omitted if permissions do not allow them. **Edit details** is
  owner/action-gated. **Add assignments** opens the reporter picker/form.
  **Access** can grant/revoke collaborators. The `start`, `conclude` and
  `cancel` buttons only appear when the backend lists those actions. Agenda
  and participant edits are restricted to the draft stage.
- **Recordings:** first choose a proceeding. Recording rows show source, status
  and duration. **Import audio** uses **Choose audio file** then **Start
  upload**. **Record audio** opens **Capture audio**; **Start recording**,
  **Pause**/**Resume**, then **Finish recording** saves a private local copy
  and asks whether to **Upload captured audio?**. The resulting server job
  still needs to reach `ready`.
- **Private audio & upload recovery:** shows pending uploads and captured
  files. **Resume**, **Pause**, **Cancel upload**, **Remove copy** and **Open
  recording** act on device recovery/server upload; they do not edit an
  original imported file. Upload transfers run only while the app is active.
- **Recording detail:** the player appears when permitted. Tabs are
  `overview`, `preparation`, `chunks`, `transcription` and `transcripts` when
  corresponding permissions exist. **Process** and
  **Retry** are shown only when allowed; **Transcribe** opens an explicit
  consent/options dialog. **Create working transcript** makes a separate
  document, not a change to the recording or transcript.
- **Transcribe prepared audio:** select **Language**, **Transcription model**
  and **Reporting assignment**; optionally request anonymous diarization if
  configured. Review the external-processing notice, check **I authorize
  external AI processing of this permitted audio interval.**, then use **Start
  transcription**. If the deployment or classification disallows it, the
  action stays unavailable.
- **Transcription job detail / raw transcript:** job detail reports the job
  lifecycle and available units; a raw transcript is read-only. The transcript
  page can show segments, speakers, quality and coverage. **Create editorial
  working copy** begins a separate human document; it does not edit the raw
  record.

### Editorial and publishing pages

- **Editorial workspace:** tabs are **Working transcripts**, `submissions`
  and `compilation` when the user has those permissions. **My
  contributions** filters working documents/submissions to the current user.
  **New working transcript** starts the reporter flow; **Create canonical
  report** starts the Editor flow.
- **Working editor:** audio and structured blocks are the main work surface.
  Use the source/audio panel to play the recording, edit text, add structured
  blocks, attribute speech, correct timing, and inspect **speakers**,
  **quality**, **suggestions**, **history**, **comparison**, **submissions**
  and **source** panels when allowed. Text autosaves in revision-aware batches.
  The status control can show `Unsaved`, `Saving…`, `Saved`, `Connection
  interrupted · retry`, `Conflict`, `Save failed · retry` or `Read only`.
  Submission controls are in the Submissions panel, not the save control.
- **Readiness and submission:** use **mark ready** (or **mark contribution
  ready** when that narrower institutional action applies), review the
  readiness findings, and **Confirm** only when enabled. Then choose **Submit
  for independent review**. It checks readiness again, pins the exact revision
  and routes to the new submission.
- **Independent review:** Reviewers see **No reviews waiting** if no review is
  assigned. An Editor who can coordinate reviewers can select **Coordinate
  submitted work** to inspect submissions and assign reviewers. Review detail
  reads the immutable submission. Required comments can be addressed by the
  Reporter, but only a Reviewer can confirm resolution; **addressed** is not
  **resolved**. A Reviewer can return or accept only under the current review
  rules.
- **Submitted contribution:** the tabs expose the immutable document and its
  proceeding/timeline/source/readiness evidence. The Reporter can open a
  correction revision when eligible. Submission history remains visible.
- **Compiled report:** tabs are `preview`, `contributions`, `coverage`,
  `issues`, `revisions` and `approvals`. **Compile accepted
  contributions** creates a new revision. Review coverage and issues before
  requesting **Final approval…**. **Generate approved documents** appears
  after approval when allowed.
- **Document studio:** tabs are `exports`, `approved sources`, `templates`
  and `publications`, subject to permissions. **Generate
  draft** creates an unofficial exact-source output; exports can be queued,
  running, partial or failed. Approved exports select an approved immutable
  source. Template management is controlled through Django Admin and its
  services; exports/documents are not edited there.
- **Document/publication detail and PDF:** the private PDF screen is a
  protected preview. **Publish this approved PDF** is an explicit release
  action on an eligible approved PDF, not an automatic consequence of
  generation. **Withdraw publication** preserves history while ending ordinary
  active-publication access.
- **Parliamentary library:** **published** is the default view; **personal**
  and **approved** appear only when permitted. **Filters** and search narrow
  authorized documents. The library is not a public web portal.

### Web versus Android; incomplete or read-only areas

There is **no separate web SPA or server-rendered operational frontend** in the
two inspected repositories. The backend exposes authenticated APIs and
Django Admin at `/admin/`; Admin is for account/group and controlled
configuration administration, not the sitting/editorial user journey. The
Flutter repository has a web bootstrap under `web/` and the same routed Flutter
screens can target web, but only the Android project and Flutter source/tests
are present here; browser integration was not verified. For a live demo, use
Django Admin in a browser for account setup and the Android app for operational
work.

The raw transcript, submission and compiled revisions are deliberately
read-only snapshots. The route table also has an access-denied screen and an
unknown-page screen. A generic `FeaturePlaceholder` widget and an older
`OverviewScreen` class exist in source, but the current router maps
`/overview` to `OperationalDashboard` and maps feature routes to implemented
screens; those old classes are not the current routed workflow pages.

The Flutter README says some report/publication/archive screens are later-stage
work, but the current router, screens and API contain document export,
publication and archive routes. For this guide, the current code takes
precedence over that stale README statement. This confirms that screens and
endpoints exist, not that a live deployment has configured templates, PDF
conversion, workers, provider credentials or distribution policy.

## 4. Reporter workflow in detail

### Recording, coordination and assignment scope

- **Who records/uploads?** A user needs the Reporter group's default
  `recordings.add_recording` and `recordings.upload_recording`, plus reporting
  permission and current proceeding access. On Android, **Record audio**
  captures microphone audio; **Import audio** uploads a chosen existing file.
  The UI does not prescribe which staff member normally records a sitting.
- **Who assigns the work?** The proceeding owner with
  `proceedings.assign_reporters` and the assignment model permissions. Those
  are in the default Reporter group, but the owner/resource check still
  applies. The creator starts with a default whole-proceeding assignment.
  Creating a reporter assignment grants that reporter proceeding access.
- **Is there a Coordinator role?** No named default role/group. Reporters with
  the relevant permission coordinate proceeding access and assignments.
  Reviewer coordination is instead an Editor permission,
  `editorial.assign_reviewers`.
- **What can an assignment cover?** `whole_proceeding` or `segment`. A segment
  has `start_offset_ms` and `end_offset_ms` in the proceeding timeline; it is
  not a whole-recording assignment or a separate recording-level assignment.
  The interval must have a positive length; active ranges cannot overlap.
  A whole-proceeding assignment conflicts with any other active assignment.
  Different recordings are mapped onto the proceeding timeline only when
  their timeline offsets/durations are known. Segment-based editing and
  transcription require usable alignment and intersecting audio.
- **Which audio can My work play?** My work itself lists assignment metadata
  and opens the proceeding; it does not embed an audio player. Open the
  proceeding's **Recordings** tab, then the recording detail. The current API
  playback implementation checks `play_recording` and proceeding access and
  serves the prepared recording audio; a `chunk_id` can request one ready
  chunk. **It does not check the reporter assignment's segment boundaries or
  clip the full playback response to them.** This conflicts with the mobile
  README's claim that segment-only reporters can play only fully contained
  prepared chunks. Do not promise segment-confined audio to Parliament until
  this is checked and corrected in the deployed implementation.
- **When do prepared chunks matter?** Audio preparation must finish before
  transcription; transcription plans work units from the ready prepared
  chunk set and refuses incomplete coverage. Chunks also provide discrete
  ready audio assets. They are preparation outputs, not the reporter
  assignment itself. The current playback scope mismatch above means they
  should not be treated as an access-control boundary.

### Transcription and the text the Reporter can access

The Reporter works from the recording already stored under the proceeding;
the recording detail's **Transcribe** action creates a separate job against
that prepared audio. Creating or replacing an assignment does **not** create a
transcription job. A separate **Transcribe prepared audio** confirmation
dialog starts it. A reporter may instead record or import audio into the
proceeding if no suitable recording exists; capture/upload is not a
transcription action.

The job is scoped to the selected assignment: a segment job is clipped to its
eligible interval by the transcription service and records uncovered intervals;
a whole-proceeding job uses the recording's available scope. Jobs require
ready/finalized audio, appropriate permissions, configured/enabled external
processing and classification eligibility. `public_source` needs the public
processing permission; `internal` also needs an explicit
`transcription.process_external_internal` grant and the deployment setting.
Restricted proceedings are blocked. A provider may incur cost; users should
not retry an uncertain request without checking the job.

Raw AI artifacts are immutable. Current artifact policy scopes raw transcript
access to an associated reporter or proceeding creator, in addition to
transcript/audio/proceeding permissions. A Reporter with the relevant access
can inspect its segments and select it as a source for a new working
document. A raw transcript is not automatically sent to every assignee.

### Create, verify, ready, submit and correct

1. From **My work**, open the assigned proceeding and choose **Recordings**.
   Confirm the recording is `ready`. When opening the editor from a My work
   assignment, the current assignment must be `assigned` or `in_progress`.
2. Choose **Create working transcript** or **New working transcript**. Select
   **Your active assignment** and a **Starting point**:
   **Copy a pinned raw AI version**, **Author manually**, or **Import pasted
   text**. AI-assisted creation requires choosing an immutable source version;
   imported text must be nonempty; manual text may begin blank.
3. Give it a **Working title** and choose **Create working document**.
   Django creates a separate working record. It pins the assignment, recording
   duration/alignment and, if applicable, the raw transcript checksum and
   coverage. A source outside the assignment fails validation.
4. Play the recording and compare every line with the audio. Correct text,
   speaker attribution and recording-relative timing; use issue/quality panels
   to investigate uncertain words and coverage. Text autosaves; wait for
   **Saved**. If the editor reports **Conflict**, compare/reconcile instead of
   overwriting the server revision. Edited source word timing is evidence, not
   an automatically recalculated alignment.
5. In the editor's **Submissions** panel, check readiness and use **mark
   ready**. The readiness result can prevent confirmation while blockers
   remain. `ready` means the structural/readiness checks passed; it does not
   certify the words are accurate.
6. Choose **Submit for independent review**. This submits the exact ready
   revision and freezes normal edits. A submission can be `submitted`,
   `under_review`, `returned`, `accepted`, `withdrawn` or `superseded`.
7. If returned, open **Open a correction revision** when permitted, inspect
   findings, edit and verify a new revision, mark it ready, and submit again.
   Reporter **address** and Reviewer **resolve** are different actions:
   addressing a comment records the response; a Reviewer confirms resolution.

**Submitting is not completing the assignment.** Submission records an
immutable contribution and starts review. The assignment remains a separate
`assigned`/`in_progress` workflow record until the assigned Reporter explicitly
completes it. With formal submissions, completion also checks that the latest
contributions are accepted, no latest submission is pending/returned, required
corrections are resolved and coverage is satisfied against an explicitly
scoped compiled report. The software does not decide Parliament's normal
recording roster, editorial standards beyond configured checks, or the
institutional policy for which outputs count as a completed sitting.

## 5. Live demo script

### Before the audience arrives

Use a **disposable local/demo deployment**, not production. Do not use
confidential sitting material. Have one short audio clip you are authorized to
use, an Android device with the app installed, a reachable backend, and the
Flutter app configured with that API's base URL. The supported audio formats
are supplied by `bootstrap/`; the app filters the file picker to those formats.
Prepare a clip with known clear speech if you plan to show transcription.

1. In a development checkout, migrate the database, run
   `python manage.py setup_roles`, populate the parliamentary directory
   (`python manage.py seed_parliament`), and seed the provisional report
   templates (`python manage.py seed_report_templates`). Confirm audio storage,
   FFmpeg/FFprobe and audio preparation workers are operational. For PDF
   output, verify document infrastructure with
   `python manage.py verify_document_infrastructure --require-pdf`; install
   and configure a supported PDF converter if needed. Do not assume a running
   API implies workers or converters are ready.
   The seeded template layouts are expressly unofficial and provisional; do
   not present them as Parliament-approved formats. Start a demo-only backend,
   then run `flutter pub get` and launch the app against it, for example:
   `flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1/`
   for an Android emulator. A physical phone needs a reachable trusted-network
   URL and corresponding Django `ALLOWED_HOSTS`.
2. In Django Admin (`/admin/`), create five ordinary active accounts and assign
   one default group each:
   **Demo coordinator** — Reporter; **Demo reporter** — Reporter;
   **Demo reviewer** — Reviewer; **Demo editor** — Editor;
   **Demo publisher** — Publisher. Give each an actual login password. Do not
   use a superuser as the demo Reporter/Reviewer.
3. Use the Android app as **Demo coordinator** to create the demo proceeding.
   The Reporter owns it and gets a default whole-proceeding assignment. From
   its `access` tab, grant the Reviewer, Editor and Publisher proceeding
   access. Reporter assignment creation grants access to its selected
   Reporter; reviewer assignment does not.
4. The backend includes `seed_demo_workspace`, but it is deliberately not a
   full live-demo script: it creates a fictional one-second silent WAV and a
   manual working transcript; it creates no accounts, calls no AI provider,
   and does not create review, approval or publication handoffs. Run it only
   in a disposable `DJANGO_DEBUG=True` environment with its explicit
   `--confirm-development` option and an already-authorized Reporter. It is
   not suitable for demonstrating speech accuracy.

`public_source` audio may be used for automatic transcription only when
Parliament has approved the provider/data handling, the service is configured
and enabled, provider capabilities are healthy, the account is authorized, and
the user explicitly consents. This guide's preparation did not call a provider.
If any condition is missing, use the manual path below; do not enable external
processing just to make a demo work.

### Demo sequence

The app has the same Flutter screens across targets, but a separate web
operational frontend was not found. Use a browser for Admin setup and switch
to Android for this operational walk-through.

1. **Coordinator — browser, Django Admin:** create/confirm the five accounts
   and groups above. Say: “Access is assigned by role, and every sitting still
   has its own access boundary.”
2. **Coordinator — Android app:** sign in, open **Proceedings**, choose **New
   proceeding**, enter a short title, type `House sitting`, the demo date and a
   participating House, and choose a non-restricted classification. If using
   the automatic path, select `public_source` only for cleared audio and only
   after provider approval and configuration. Use **Save**. Expect the new proceeding in `draft` and the creator's default
   whole-proceeding assignment. Say: “The sitting is a distinct record, with
   its own reporting coverage.”
3. **Coordinator — Android app:** open the proceeding's `access` tab and
   grant the Reviewer, Editor and Publisher accounts access. In `assignments`,
   use **Add assignments**; choose **Demo reporter**, `whole_proceeding`, and
   set `replace_default_assignment` if replacing the creator's default
   assignment. Leave a suitable due date/instructions if useful. Expect one
   active whole-proceeding coverage assignment and the Reporter resource grant.
   Start the proceeding if the demo requires the in-session state. Say:
   “Assigning a reporter is separate from requesting a transcript.”
4. **Reporter — Android app:** sign in as **Demo reporter**, open **My work**,
   find the demo sitting and open it. Start the assignment if it is still
   `assigned`; open `recordings`. Choose **Import audio** → **Choose audio
   file** → select the prepared clip → **Start upload**. Watch **Private audio
   & upload recovery**, then open the recording and wait for `ready`. If you
   instead want to demonstrate microphone capture, choose **Record audio** →
   **Start recording** → **Finish recording** → confirm **Upload captured
   audio?**. Say: “The original is retained, and preparation creates a
   separate playable working copy.”
5. **Reporter — Android app, optional automatic path:** if the prerequisites
   are confirmed, choose **Transcribe** on the ready recording. Select the
   language/model/assignment, check the exact external-processing consent and
   press **Start transcription**. Open the job, wait for a terminal state, and
   inspect the raw transcript. Do not describe `partial` as complete. Say:
   “Machine transcription is a read-only starting point, not the approved
   record.”
6. **Reporter — Android app, manual fallback:** if transcription is not
   available or not authorized, go directly to **Create working transcript**.
   Choose **Author manually** or **Import pasted text**, enter only invented
   demo text (or a human-verified transcription of the authorized clip), and
   create the working document. The recording still must be `ready`; no
   provider request is made. Say: “The same editing and review workflow works
   without automatic transcription.”
7. **Reporter — Android app:** in the working editor, play the audio and
   compare/correct the text. Show the save status and a speaker or timing
   correction. In **Submissions**, check readiness, use **mark ready**, then
   **Submit for independent review**. Expect an immutable submitted revision.
   Say: “Submission freezes this exact revision for an independent check.”
8. **Editor — Android app:** sign in as **Demo editor**, open **Review** →
   **Coordinate submitted work**, open the contribution and assign
   **Demo reviewer**. The reviewer must already have proceeding access. Say:
   “The Editor coordinates the review; the Reviewer makes the independent
   decision.”
9. **Reviewer — Android app:** sign in as **Demo reviewer**, open **Review**,
   start the assigned review, inspect the exact text/source, and choose
   **General comment**. Enter an actionable finding and set **Finding** to
   **Required correction**, then **Post comment**. Choose **Return for
   correction**, enter the required decision statement and confirm. For a
   complete correction loop, return one clearly marked issue. Say: “A return
   does not alter the submitted
   snapshot.”
10. **Reporter, then Reviewer — Android app:** Reporter opens the returned
    work, opens a correction revision, addresses the issue, marks the new
    revision ready and resubmits. Reviewer confirms the required correction is
    resolved and accepts the contribution. Say: “The Reporter addresses a
    correction; the Reviewer confirms it.”
11. **Reporter/owner, then Editor — Android app:** conclude the proceeding
    when reporting is done. As Editor, open **Editorial workspace** →
    `compilation` (or **Create canonical report**), select the proceeding,
    compile accepted contributions and inspect `coverage`/`issues`. Resolve
    eligible blockers by making a new revision, not editing an old one. Request
    **Final approval…** against the exact compiled revision. Say: “Acceptance
    contributes the text; compilation and approval are separate controls.”
12. **Editor — Android app:** in **Document studio**, open `approved sources`
    and tap the authorized source. Choose a finalized template and template
    version, select **PDF** (or **Word and PDF** if desired), then choose
    **Generate**. Wait for the export job and open the generated PDF. Say:
    “Approval does not publish or export a file automatically.”
13. **Publisher — Android app:** sign in as **Demo publisher**, open that PDF's
    document detail and choose **Prepare publication**. Enter an **Authorized
    publication reference** and **Release register / authority**, keep
    **Release intent** at **Private authenticated archive**, then choose
    **Confirm publication**. Open **Parliamentary library** → `published` and
    show the result. Say:
    “Release is explicit, traceable and available only under the configured
    access policy.”
14. **Reporter — Android app, when enabled for the sitting:** return to **My
    work** and explicitly complete the assignment after its institutional
    acceptance and coverage checks pass. Expect the assignment status to
    become `completed`; it will not have completed merely because it was
    submitted.

Keep the demo short: use a short clip and one clearly identified correction.
For a manual-only demo, skip step 5 and use step 6. Do not promise a successful
PDF, provider response or background job until the deployment has been tested.

## 6. Common problems and how to diagnose them

| Symptom | Operator: check first | Administrator: check next |
| --- | --- | --- |
| **My work is empty** | Clear the status/search filters, refresh, and confirm the signed-in account. My work is the current user's assignments, not every proceeding. | Confirm the account is active, has `proceedings.view_proceeding` and `proceedings.view_reporterassignment`, and is the assigned Reporter. Check the proceeding is accessible. Group membership alone does not create an assignment. |
| **Assignment appears but audio cannot be opened** | Open the proceeding and check its **Recordings** tab. Confirm a recording exists and is `ready`, and use the audio player on recording detail. | Check current `ProceedingAccess`, `recordings.view_recording` and `recordings.play_recording`, audio preparation state, file availability and private storage. A recording being listed does not prove its prepared file exists. If segment-only coverage is expected to limit playback, verify the live endpoint: current code does not enforce assignment-range playback limits. |
| **A button/action is missing** | Refresh the page and check which account is active, the resource status and current tab. Actions disappear when the server does not list them as `permitted_actions`. | Verify actual group and direct permissions, current proceeding access, owner/assignee/reviewer relationship, classification and status. Check `/bootstrap/` capabilities/sections and API detail `permitted_actions`; Django Admin `is_staff` alone is not workflow access. |
| **Upload/preparation is stalled** | In **Private audio & upload recovery**, choose **Resume** and inspect the recording's **Preparation** tab. Ensure the app is foregrounded and the local recovery copy is still present. | Check upload session, missing parts, storage, disk, FFmpeg/FFprobe and worker/broker health. Preparation is a distinct durable job; verify it is queued/running/failed and use the server's bounded retry/recovery command only when eligible. Check `check_audio_infrastructure` and `recover_audio_jobs --dry-run` before recovery. |
| **Transcription is stalled/partial/failed** | Open the job detail and read its status, current step and error. `partial` has gaps. Do not click retry on an uncertain provider outcome without checking first; it may incur another charge. | Check backend transcription capability/configuration, external-processing setting, classification, user grant, assignment snapshot, ready chunks, quota, provider configuration, broker/workers and `recover_transcription_jobs --dry-run`. Restricted material cannot be sent externally. Manual editing is the supported fallback. |
| **Submission is blocked** | In the editor's **Submissions** panel, inspect the readiness findings. Save pending edits, resolve blockers, verify coverage/speakers/timing as relevant, then mark ready before submitting. | Check active assignment, ready/finalized recording, current alignment/duration, document lock, permissions, required fields and revision/version conflicts. Refresh and reconcile a conflict; do not reuse a stale revision blindly. |
| **Review is missing or blocked** | Check **Review** and confirm the signed-in Reviewer is assigned. Open the submission's current status and comments. | Confirm `editorial.view_review`, `editorial.review_submissions` and current proceeding access. Reviewer assignment does not grant resource access. Check self-review prohibition, reviewer eligibility, submission state, required comments and whether they were resolved (not merely addressed). |
| **Compilation or approval is blocked** | In **Compiled report**, inspect `coverage`, `issues`, the current revision and blocker list. | Confirm accepted contributions, exact revision/checksum, source scope/evidence, concluded proceeding, current access, `compile_report`/`resolve_compilation`, explicit approval grant and approver independence. A fix or changed source generally requires a new compilation revision. |
| **Export, PDF or publication is unavailable** | Check export job status and `available_formats`; `partial` is not full success. Confirm the selected source is approved for the chosen action. | Check finalized template/applicability, document generator and PDF converter health, document worker/storage, approved revision/checksum, Publisher grants and distribution policy. Publication requires an approved PDF and explicit publish action; no public/institutional mode works until its policy is configured. |

## Source-reference appendix

Paths are relative to the named repository root. Django routes below are
mounted under `/api/v1/` unless stated otherwise.

| Area | Repository-relative source |
| --- | --- |
| Flutter route table and route guards | `hansard_mobile/lib/core/routing/app_router.dart`; `hansard_mobile/lib/core/routing/destinations.dart` |
| Flutter responsive navigation / workspace index | `hansard_mobile/lib/features/workspace/workspace_shell.dart`; `hansard_mobile/lib/features/workspace/workspace_screen.dart` |
| Flutter overview, account, proceedings, recordings, transcription, editorial, review and reports screens | `hansard_mobile/lib/features/dashboard/operational_dashboard.dart`; `hansard_mobile/lib/features/profile/profile_screen.dart`; `hansard_mobile/lib/features/proceedings/proceedings_screens.dart`; `hansard_mobile/lib/features/recordings/recordings_screens.dart`; `hansard_mobile/lib/features/transcription/transcription_screens.dart`; `hansard_mobile/lib/features/editorial/editorial_workspace.dart`; `hansard_mobile/lib/features/editorial/editor_screen.dart`; `hansard_mobile/lib/features/editorial/review_screens.dart`; `hansard_mobile/lib/features/editorial/compilation_screens.dart`; `hansard_mobile/lib/features/reports/reports_screens.dart`; `hansard_mobile/lib/features/reports/archive_screen.dart`; `hansard_mobile/lib/features/reports/report_details.dart` |
| Django root API routes | `hansard/hansard/urls.py` |
| Default group setup and Admin account/group controls | `hansard/accounts/management/commands/setup_roles.py`; `hansard/accounts/admin.py`; `hansard/accounts/models.py` |
| Role permissions and resource rules | `hansard/proceedings/permissions.py`; `hansard/recordings/permissions.py`; `hansard/transcription/permissions.py`; `hansard/editorial/permissions.py`; `hansard/reports/permissions.py`; `hansard/accounts/permissions.py` |
| Capability sections and dashboard/search scopes | `hansard/hansard/capabilities.py`; `hansard/hansard/integration_queries.py`; `hansard/hansard/integration_views.py` |
| Proceeding/assignment status, access and transitions | `hansard/proceedings/models.py`; `hansard/proceedings/services/workflow.py`; `hansard/proceedings/urls.py` |
| Recording/upload/playback/preparation | `hansard/recordings/urls.py`; `hansard/recordings/views.py`; `hansard/recordings/services/uploads.py`; `hansard/recordings/services/processing.py`; `hansard/recordings/services/delivery.py`; `hansard/recordings/services/timeline.py` |
| Transcription job rules | `hansard/transcription/urls.py`; `hansard/transcription/services/jobs.py`; `hansard/transcription/models.py` |
| Working-document creation, edit lifecycle and readiness | `hansard/editorial/urls.py`; `hansard/editorial/services/creation.py`; `hansard/editorial/services/completion.py`; `hansard/editorial/services/submissions.py` |
| Submission, review, compilation and approval | `hansard/editorial/formal_urls.py`; `hansard/editorial/formal_views.py`; `hansard/editorial/formal_models.py`; `hansard/editorial/services/reviews.py`; `hansard/editorial/services/compilation.py`; `hansard/editorial/services/approval.py` |
| Exports, document generation, publication and archive | `hansard/reports/urls.py`; `hansard/reports/services/exports.py`; `hansard/reports/services/generation.py`; `hansard/reports/services/publication.py`; `hansard/reports/services/archive.py` |
| Backend and mobile supporting docs | `hansard/docs/api-endpoints.md`; `hansard/docs/frontend-integration.md`; `hansard/docs/review-and-compilation-api.md`; `hansard/docs/reports-api.md`; `hansard/docs/audio-deployment.md`; `hansard/docs/transcription-deployment.md`; `hansard_mobile/README.md`; `hansard_mobile/docs/stage4-backend-and-integration-checklist.md` |
| Supporting tests | `hansard/accounts/tests/test_models_and_admin.py`; `hansard/proceedings/tests/test_api_and_security.py`; `hansard/proceedings/tests/test_workflow.py`; `hansard/recordings/tests/test_api_timeline_admin.py`; `hansard/transcription/tests/test_jobs.py`; `hansard/editorial/tests/test_formal_workflow.py`; `hansard/editorial/tests/test_formal_coverage.py`; `hansard/reports/tests/test_api_publication.py`; `hansard_mobile/test/contracts_and_navigation_test.dart`; `hansard_mobile/test/stage3_editorial_test.dart`; `hansard_mobile/test/stage4_reports_test.dart` |

### Gaps to verify live

- No separate web operational frontend was present in the inspected workspaces;
  only Django Admin/API plus Flutter source and its web bootstrap were found.
  Browser-based Flutter workflows and real Android-device integration need a
  live check.
- No live deployment, database, device, permissions, groups, storage, workers,
  transcription provider or PDF converter was queried. Runtime configuration,
  actual deployed group permissions, operational health and UI labels may
  differ.
- Current backend recording playback does not enforce segment assignment
  boundaries, despite the mobile README describing segment-limited playback.
  Confirm the desired policy and verify/fix the deployed behavior before
  assigning sensitive segment-only audio.
- Confirm Parliament's operational policy for who captures sittings, whether
  external speech processing is approved, how much source scope is required
  for compilation, and what “assignment complete” means for each sitting.
- Verify that the live deployment has finalized templates, a working PDF
  renderer, enabled workers, valid reviewer/editor/publisher access and a
  configured publication policy before promising a complete end-to-end demo.
