# Kenya Hansard Reporter: Proceeding details user guide

## What page is this?

The page is Flutter's `ProceedingDetailScreen` in
`lib/features/proceedings/proceedings_screens.dart`. Its route is
`/proceedings/:id`, declared in `lib/core/routing/app_router.dart`.

Users normally open it from **Proceedings** by tapping a proceeding row. On a
wide screen, selecting a row opens the same detail page beside the list. From
**My work**, tapping an assignment also opens its proceeding. A link from
recordings or other records can open it too. On phones, **Workspaces** opens
the Proceedings or My work list.

The screen fetches the proceeding from `GET proceedings/{id}/`. Relative API
paths in this guide are under the configured API base URL, which ends in
`/api/v1/`.

The heading shows the proceeding title, type, sitting date, status and
classification. **Overview** also displays these fields when present:

`sitting_number`, `venue`, `scheduled_start`, `actual_start`, `actual_end`,
`parliamentary_term`, `houses`, `sessions`, `committee`, `committee_name`,
`language_mode`, `notes`, and `metadata_completeness`.

## What is on the page?

The account's effective permissions and the proceeding's returned
`permitted_actions` determine which tabs and buttons appear. Some controls are
also restricted to draft proceedings. The page has no separate hidden
proceeding-details menu; actions are buttons, choice chips and row actions.

| UI element | What it does | Who uses it | What happens when clicked |
|---|---|---|---|
| **Editorial workspace** | Opens editorial work for this proceeding. | Anyone granted `editorial.view_workingtranscript`. | Opens `/editorial?proceeding=…`; it does not edit anything until the user selects or creates a working document. |
| **Compile & approve** | Opens the editorial workspace at compilation. | Anyone granted `editorial.view_compiledreport`. | Opens `/editorial?proceeding=…&tab=compilation`. Compilation and final approval are later, separate actions. |
| **Edit details** | Changes the proceeding's metadata. | A user with the proceeding's `update` action. | Opens an edit form and sends a `PATCH` to `proceedings/{id}/`. Fields such as type, term, committee, date, session number and houses are offered only while status is `draft`; title, venue, scheduled start, language and notes are also editable; classification appears only when `change_classification` is allowed. |
| **Start / Conclude / Cancel** | Moves the proceeding between lifecycle states. | Anyone for whom the server includes the corresponding `permitted_actions` item. | Confirms and posts to `proceedings/{id}/start/`, `/conclude/` or `/cancel/`. Cancel warns that new reporting and processing will be prevented. |
| **Overview** | Shows proceeding facts and the current user's assignments. | All users who can load the proceeding. | Each assignment row shows its scope, time offsets and status. Any action returned for that assignment (for example **Start**, **Complete**, or **Cancel**) posts to `proceedings/{id}/assignments/{assignment_id}/{action}/`. If completing an assignment with submissions, the editorial completion flow instead calls `editorial/proceedings/{id}/assignments/{assignment_id}/complete/` and checks the submission/coverage evidence. |
| **Participants** | Lists people participating in the proceeding. | Shown with `proceedings.view_participant`. | **Add participants**, **Edit**, and **Remove** appear only with the relevant model permission and while the proceeding is draft and updateable. Uses `proceedings/{id}/participants/`. |
| **Agenda** | Lists agenda items. | Shown with `proceedings.view_agendaitem`. | **Add agenda**, **Edit**, and **Remove** are gated like participants. Uses `proceedings/{id}/agenda/`. |
| **Assignments** | Lists reporter coverage for the proceeding. | Shown with `proceedings.view_reporterassignment`. | **Add assignments** opens a contract form; **Edit** and **Cancel assignment** appear only with the matching action and permissions. Uses `proceedings/{id}/assignments/` and its item/action routes. Segment coverage includes start/end offsets; the form also accepts instructions, due date and replacing the default assignment. |
| **Access** | Lists accounts with access to this proceeding. | Shown only if the proceeding advertises `manage_access` and the user has `proceedings.view_proceedingaccess`. | **Add access** opens the eligible-account picker (`proceedings/{id}/eligible-accounts/?purpose=access`) and posts a grant to `proceedings/{id}/access/`. **Revoke access** posts to `proceedings/{id}/access/{access_id}/revoke/`. |
| **Recordings** | Opens the audio records attached to the proceeding. | Shown with `recordings.view_recording`. | Opens the recording list described below. |
| **Activity** | Shows events, filtered to this proceeding from each loaded activity page. | All users who can load the detail. | Rows can open their related resource. The app fetches `activity/` and filters loaded rows locally; this is not a dedicated server-side proceeding activity query. |
| Refresh / **Load more** | Refreshes a resource list or loads its next page. | Anyone viewing a paged list. | Re-fetches the current page or appends the next API page. |

### Inside the Recordings tab

The recording list has title search, status chips (**All statuses**,
**Uploading**, **Processing**, **Ready**, **Failed**, **Archived**) and a
source menu (**Any source**, **Recorded**, **Imported**, **Official audio**).
The list comes from
`GET proceedings/{id}/recordings/`; tapping a row opens
`/recordings/{recording_id}`.

| UI element | What it does | Who uses it | What happens when clicked |
|---|---|---|---|
| **Import audio** | Selects an existing supported audio file for this proceeding. | Requires `recordings.add_recording` and `recordings.upload_recording`. | Choose a file and optional title, then **Start upload**. The app creates a recording, uploads verified chunks, and finalizes it. **Upload recovery** can resume an interrupted transfer. |
| **Record audio** | Captures audio with the device microphone. | Same permissions as Import audio; microphone/device support is needed. | **Start recording**, pause/resume, then finish; the captured private copy can be uploaded to this proceeding. |
| **Upload recovery** | Opens pending upload/capture recovery. | The router requires `recordings.upload_recording`. | **Resume**, **Pause**, **Cancel upload**, **Remove copy**, or **Open recording** manage the app's retained copy or server upload. Removing the app copy does not delete the user's original imported file. |
| Recording row | Shows title, status, source and duration. | Users permitted to view recordings. | Opens recording detail, where playback, preparation, transcription and transcript-version controls may appear. |

## How the workflow connects

These are separate steps and records, not one automatic wizard:

1. **Assign reporting work.** A proceeding owner with the required assignment
   permissions adds Reporter 2 in **Assignments**. The assignment may cover
   the whole proceeding or a time interval. The detail page shows Reporter 2's
   own assignment and any permitted start/complete actions. The app's form
   sends the assignment request; it does not itself prove the server accepted
   the assignment or granted proceeding access.
2. **Capture or import audio.** In **Recordings**, choose **Import audio** or
   **Record audio**. Uploading the original is separate from preparing playable
   audio. The upload client uses recording creation, upload sessions, part
   transfer and finalization endpoints, including
   `proceedings/{id}/recordings/`,
   `recordings/{id}/uploads/`,
   `uploads/{upload_id}/parts/{part_number}/`, and
   `uploads/{upload_id}/complete/`.
3. **Prepare the audio.** Open the recording and use **Process** when the
   recording's `permitted_actions` includes it. The recording detail polls
   preparation jobs at `recordings/{id}/jobs/`; it also exposes **Retry** or
   **Archive** only when advertised by the server.
4. **Optionally request AI transcription.** On a ready recording, **Transcribe**
   opens a dialog that reads `bootstrap/`, `transcription/capabilities/` and
   the proceeding. The user chooses language, model and reporting assignment,
   optionally anonymous diarization, and must affirm external-processing
   consent. If enabled, it posts to
   `recordings/{id}/transcription-jobs/` and opens
   `/transcription/jobs/{job_id}`. A job is not the edited transcript. The
   retry UI posts to `transcription/jobs/{job_id}/retry/` if the server says
   retry is eligible.
5. **Inspect the raw transcript or create a working copy.** Raw transcript
   pages use `transcripts/{id}/`, `/segments/`, `/speakers/` and `/quality/`.
   Raw text is displayed read-only. **Create editorial working copy** makes a
   distinct working document from a pinned raw version, manually entered text
   or pasted text. This requires an eligible recording and the user's active
   assignment.
6. **Edit and identify speakers.** The working editor is
   `/editorial/working/{id}`, not a tab on the proceeding page. It supports
   saved text/block changes, timing and speaker attribution; speaker,
   suggestions, quality, history, comparison, source and submission panels
   are shown according to permissions. AI diarization can supply anonymous
   speaker labels, but identifying the real person is a separate editorial
   task.
7. **Submit for review.** In the working editor's **Submissions** panel, check
   readiness, mark ready, then choose **Submit for independent review**. The
   app checks readiness again and posts to
   `editorial/working-transcripts/{id}/submit/`. This creates an immutable
   snapshot; it does not approve a report or complete the assignment.
8. **Review.** Reviewers use **Review** and their assigned review; Editors with
   reviewer-coordination permission can choose **Coordinate submitted work**
   and assign a reviewer. Review routes use
   `editorial/my-review-queue/`, `editorial/reviews/` and
   `editorial/submissions/`. Reviewers can comment, return or accept when the
   server allows it. A returned contribution needs a new correction revision
   and resubmission.
9. **Compile and approve.** An Editor creates/opens a canonical report in the
   editorial compilation workspace, compiles accepted contributions, checks
   coverage and issues, then requests approval on an exact revision. Routes
   include `editorial/compiled-reports/`, `/compile/` and `/approve/`.
   Approval is not publication.
10. **Generate, download and publish.** Document Studio uses
    `reports/approved-sources/`, `reports/templates/` and `reports/exports/`.
    An authorized user selects an exact source and template and requests
    document generation. A document can be privately read/downloaded through
    `reports/documents/{id}/`; publication is a separate explicit action to
    `reports/publications/`, and withdrawal is separate again. These routes
    are not buttons on the proceeding details page.

## What each role can do

The Flutter code does **not** check role names such as Reporter, Editor,
Reviewer or Publisher. It checks effective permissions (`auth/me/` /
bootstrap-derived access), resource `permitted_actions`, and sometimes
workflow state. The API remains the final authority; hiding a button is not
proof that the server permits or implements an action.

The repository includes a user guide describing the intended default group
permissions, but this workspace has no Django source, setup_roles output, or
live API response to verify those group grants. The practical rules below are
therefore conditional:

| Account | What the Flutter page can show/do, if its permissions and resource actions are granted | Important limit |
|---|---|---|
| **Reporter** | Can open the detail if allowed, see **My assignments**, and may get assignments/access/recordings tabs and the add/edit controls. Recording upload, transcription, and working-document creation each require their own permissions and eligible resource state. | Being called a Reporter does not itself grant access to every proceeding. A Reporter can submit a contribution but does not thereby accept it, approve the compiled report, or publish it. |
| **Editor** | Can open the detail and, when allowed, use **Editorial workspace** and **Compile & approve**; may coordinate reviewers and compile/approve in the separate editorial workspace. | Detail-page edit, assignment management, audio, and access controls are not automatically granted to Editors. They depend on the exact permissions and returned actions. |
| **Reviewer** | Can open the detail and see any tabs granted to the account; a reviewer with the appropriate proceeding/recording rights can inspect evidence. Review decisions are made in the separate **Review** flow, for an assigned review. | Reviewer assignment does not inherently grant access to the proceeding. Reviewers do not get reporter editing or publisher controls merely from the role label. |
| **Publisher** | Can open this detail only if the account can read the proceeding; may also see **Compile & approve** only if it has the relevant compiled-report view permission. Publishing/document actions are in Document Studio and require their own grants. | The checked-in guide says the default Publisher group has narrow approved-document/publication permissions and no default raw-transcript or audio playback rights. Actual deployed grants were not verifiable here. |

When a user lacks detail access, the direct proceeding route does not by itself
guarantee the proceeding data will load: the API request can fail. The
workspace shell and other routes also hide or guard destinations based on
permissions.

## Implementation status (what this repository proves)

The Flutter source contains API calls for these workflows, but the Django
backend was not included in this workspace. The following statuses describe
the checked-in mobile UI/integration and explicitly separate backend
verification. **No end-to-end backend functionality can be certified from
this checkout alone.**

| Functionality | Status | Evidence / qualification |
|---|---|---|
| Proceeding detail, facts, tabs and editing | **Fully implemented in Flutter; backend unverified** | Detail GET, conditional tabs/forms, permitted-action buttons and refresh paths are present. |
| Reporter assignment and access management | **Partially implemented end to end** | Forms and API mutations are wired, with permission/action checks. Django assignment validation, access grant behavior and permissions are not present to inspect. |
| Audio capture/import, resumable upload and recovery | **Fully implemented in the Flutter client; backend unverified** | Device capture, private recovery, checksums, multipart upload, resume and finalize calls are implemented. Server storage, validation and finalization were not tested. |
| Audio processing and preparation retry | **Partially implemented** | Process/retry controls and polling are wired to API job routes. Actual workers and retry behavior cannot be checked here. |
| AI transcription | **Partially implemented** | Consent/options/capability checks and job creation/detail UI are wired. Provider setup, backend eligibility and execution are unverified. The integration checklist reports a backend retry defect (`transcription/views.py:RetryView.post` references undefined `nTranscriptionJob`); the UI retry button alone does not establish that retry works. |
| Transcript viewing and editor/speaker tools | **Partially implemented end to end** | Raw transcript inspection and working-editor operations are present in Flutter. Server persistence, access scope and real diarization results cannot be verified. |
| Submission and editorial review | **Partially implemented end to end** | Readiness, submission, review queues, comments and action requests are wired to API routes. Server-side immutable snapshots, reviewer independence and state validation are unverified. |
| Compilation and approval | **Partially implemented end to end** | Compile/coverage/issues/revision/approval UI and API requests exist. Backend acceptance, approval eligibility and persistence are unverified. |
| Document generation/download/publication | **Partially implemented end to end** | Export generation, private download, PDF preview and publication/withdrawal UI/API calls exist. Workers, converters, file delivery, publication policy and server authorization are unverified. |

“UI only” is not an accurate blanket description: the Flutter code actually
sends API requests. “Fully implemented” is limited above to the mobile-client
side; a running backend is necessary for the workflow to succeed.

## Practical walkthrough: Reporter 2 was assigned by Reporter 1

1. Sign in as Reporter 2. Open **My work**, find the assigned sitting and tap
   its row. Alternatively use **Editorial contributions** on that row to go
   directly to editorial work.
2. On the proceeding page, read the title, date, status, classification and
   your assignment scope/time range. In **Overview**, click **Start** if that
   action is offered and the assignment is still assigned. This records that
   you have begun; it does not start audio processing or transcription.
3. Click **Recordings**. If the correct recording is already there, tap it. If
   not, use **Import audio** for a supplied file or **Record audio** to capture
   one, then follow the upload/recovery screen until the recording appears.
4. Open the recording. Wait for status **Ready**. If the recording offers
   **Process**, use it and wait for preparation to finish. Play the authorized
   recording/chunks to check that the source is usable.
5. If external transcription is enabled and authorized for this proceeding,
   use **Transcribe**, select your assignment/language/model, give the explicit
   consent and start the job. Inspect its result as a read-only raw transcript.
   If unavailable, skip this optional step; do not assume assignment creates
   a transcript.
6. Click **Create working transcript** on the recording (or use **New working
   transcript** in Editorial workspace). Choose your active assignment and a
   starting point: pinned raw AI version, manual text, or pasted text. This
   creates a separate editable document.
7. In the working editor, listen and correct the text, timing and speaker
   attribution. Wait for **Saved**. Use **Submissions** to check blockers,
   click **mark ready**, then **Submit for independent review**. Submission
   freezes that revision; it does not complete your assignment.
8. If it is returned, open the correction revision, address the findings,
   mark the new version ready and resubmit. The Reviewer, not the Reporter,
   confirms that required corrections are resolved.
9. After the work is accepted and reporting is complete, return to the
   proceeding's **Overview** and use **Complete** only when offered. The
   app's institutional completion flow may check accepted work, coverage and
   unresolved corrections. Compilation, final approval, document generation
   and publication are later roles/workspaces, not steps that happen
   automatically when you submit.

## Verification limits and source pointers

- The checked-out workspace contains Flutter/Dart, tests and documentation;
  it does not contain the Hansard Django source or a live API connection.
  Consequently, Django endpoint existence, response schemas, role grants,
  permissions, workers, provider behavior and persisted outcomes cannot be
  confirmed here. The `/api/v1/` paths above are the paths used by Flutter,
  not independent proof of server routes.
- `docs/stage4-backend-and-integration-checklist.md` records known backend
  integration concerns, including transcription retry and audio scope. Treat
  those as documented findings, not a fresh Django source review.
- `HANSARD_USER_GUIDE.md` describes intended workflows and default roles; its
  role table is not proof of the current deployment's group assignments.
- Main Flutter references: `lib/features/proceedings/proceedings_screens.dart`
  (`ProceedingDetailScreen`, `ProceedingsScreen`),
  `lib/core/routing/app_router.dart`,
  `lib/features/recordings/recordings_screens.dart`,
  `lib/features/recordings/upload_service.dart`,
  `lib/features/transcription/transcription_screens.dart`,
  `lib/features/editorial/editorial_workspace.dart`,
  `lib/features/editorial/editor_panels.dart`,
  `lib/features/editorial/review_screens.dart`,
  `lib/features/editorial/compilation_screens.dart`,
  `lib/features/reports/reports_screens.dart`, and
  `lib/features/reports/report_details.dart`.
