# Consolidated Stage 2–3 correction and integration checklist

Reviewed 30 November 2026 (Africa/Nairobi). Backend remains read-only. Items below
distinguish source-confirmed defects, missing contracts and deferred infrastructure
verification. They are not claims of new live deployment checks.

| ID | Finding/evidence | Current mobile behavior | Stage 4 action |
| --- | --- | --- | --- |
| B2-01 | `transcription/views.py:RetryView.post` references undefined `nTranscriptionJob` | Retry is explicitly unavailable; no duplicate job is created | Correct backend identifier; test scoped retry end to end |
| B2-02 | Private audio delivery has no assignment-specific clipped playback endpoint | Only prepared chunks physically contained in assignment scope can play; editing remains available | Add/test a properly authorized clipping contract, or prepare contained chunks; never enable whole-recording fallback |
| B2-03 | No standalone audio preparation job detail/cancel endpoint | Existing scoped job lists and supported parent actions only | Decide whether a dedicated contract is needed |
| B2-04 | No account/user-directory endpoint | Assignment/access/reviewer coordination accepts administrator-supplied UUIDs | Provide a resource-eligible directory if desired; assignment must not grant proceeding access |
| B2-05 | No global recordings/job list, proceeding-session filter, My Work server search/sort, or proceeding activity filter | Parent navigation, real supported filters, explicitly loaded-page filtering | Add contracts only where required; keep pagination/scope |
| B2-06 | Internal external-transcription grant/configuration not fully advertised | Stage 2 conservative policy remains | Advertise current explicit grants and deployment authorization without trusting superuser wildcard |
| B3-01 | `hansard/capabilities.py` obtains `explicit_sensitive_permissions` from proceeding policy only; editorial bootstrap exposes enabled/configured/permitted but omits `EDITORIAL_ALLOW_INTERNAL` and explicit `editorial.process_external_internal` | Public-source external suggestions can require consent; internal external suggestions show unavailable; restricted content is always refused | Expose a trustworthy classification-specific eligibility contract/explicit editorial grant; test internal ordinary, explicitly granted and superuser cases |
| B3-02 | Report serializer's `request_approval_validation` action is coarse and does not establish independence or the explicit grant; no dedicated read-only full approval-eligibility endpoint | Fresh capability/report/immutable-author/accepting-reviewer checks precede exact approval; final Django service remains authority | Consider a read-only complete eligibility response; retain POST-time revalidation and explicit grant/independence checks |
| B3-03 | Working/review/submission metadata lists omit friendly proceeding/recording/actor context; no actor directory | Working context is fetched lazily in-session; immutable previews retain frozen identities; some queues display actor/source references | Add bounded display projections if needed; never use mutable identity to render frozen snapshot speakers |
| B3-04 | No arbitrary historical snapshot restoration/comparison endpoint; actual comparison is bounded raw-original versus current | Linear server undo/redo and labeled bounded comparison only | Do not invent arbitrary restoration; extend backend explicitly if required |
| B3-05 | No narrow dependency-discovery endpoint for accepted-source invalidation | Requires the exact explicitly supplied dependent revision UUID list, including an explicit empty list | Consider an authorized dependency projection; preserve approved-source prohibition and exact-list validation |

## Infrastructure and native acceptance still required

- [ ] Recheck Redis, workers/recovery scheduler and distributed audio/ASR operation.
  Earlier backend reports recorded an unavailable broker; Stage 3 did not probe it.
- [ ] Validate private filesystem/S3/signed delivery, byte ranges, token rotation,
  authorization revocation and physical chunk boundaries on actual devices.
- [ ] Verify microphone interruptions, background/foreground behavior, native FLAC
  seeking/rate, secure token/creation storage, screenshot/privacy protections and
  process-death behavior. Do not promise recovery of memory-only editing drafts.
- [ ] Test PostgreSQL row-lock/idempotency races, uncertain mutations, concurrent
  reporter sessions, historical correction cycles, stale compilations and approval
  independence across custom/multiple roles and superuser accounts.
- [ ] Perform full device/responsive/accessibility/golden review and comprehensive
  regression. Run native builds separately; no APK/emulator/Gradle check occurred here.
- [ ] Validate performance with approved representative multi-hour documents and
  deployment limits. Synthetic pagination/lazy-field tests are not load benchmarks.
- [ ] Confirm deployment stability for the backend report's Windows native Python
  combined-process test crash; isolated backend passes do not resolve that runtime
  issue. No Python/dependency/environment changes occurred in mobile Stage 3.
- [ ] Keep external editorial inference disabled until authorized configuration,
  spending limits, classification policy, representative fidelity evaluation and
  explicit human consent are verified. Stage 3 made zero provider calls.
- [ ] Integrate `reports/approved-sources/` and exact approved revision/checksum
  capture for generation. Keep PDF/Word export, private delivery, publication,
  publication withdrawal, formal amendment and archive workflows distinct.

## Frontend follow-up boundaries

- [ ] Evaluate encrypted editor-draft recovery only with an institutional key and
  lifecycle policy. Current editing drafts/uncertain workflow attempts are memory
  only; protected creation recovery continues to use platform secure storage.
- [ ] Consider friendlier selectors for advanced compilation block-order/range and
  explicit invalidation dependencies. Ordinary creation/edit/review/compile/approve
  navigation does not require manually finding resource UUIDs.
- [ ] Evaluate automatic follow into unloaded document pages without losing
  selection, edit focus, authorization or bounded rendering. Current follow works
  for mounted neighboring blocks; linked issues focus stable blocks directly.
- [ ] Add the Stage 4 reports/export/publication/archive screens, retaining current
  route guards and approved-source projection boundaries.
