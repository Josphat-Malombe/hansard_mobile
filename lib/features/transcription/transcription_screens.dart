import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/api_failure.dart';
import '../../core/widgets/studio_widgets.dart';
import '../operations/domain.dart';
import '../operations/operations.dart';
import '../operations/widgets.dart';
import '../recordings/studio_audio.dart';
import '../editorial/editorial_workspace.dart';

class TranscriptionDialog extends ConsumerStatefulWidget {
  const TranscriptionDialog({super.key, required this.recording});
  final Json recording;
  @override
  ConsumerState<TranscriptionDialog> createState() =>
      _TranscriptionDialogState();
}

class _TranscriptionDialogState extends ConsumerState<TranscriptionDialog> {
  Json? bootstrap, capabilities, proceeding;
  String language = 'mixed';
  String? model, assignment;
  bool diarization = false, busy = false, consent = false;
  ApiFailure? failure;
  @override
  void initState() {
    super.initState();
    Future.microtask(load);
  }

  Future<void> load() async {
    try {
      final op = ref.read(operationsProvider)!;
      final data = await Future.wait([
        op.get('bootstrap/'),
        op.get('transcription/capabilities/'),
        op.get('proceedings/${widget.recording['proceeding']}/'),
      ]);
      if (mounted) {
        setState(() {
          bootstrap = data[0];
          capabilities = data[1];
          proceeding = data[2];
          final own = objects(proceeding!['current_user_assignments'])
              .where(
                (a) => [
                  'assigned',
                  'in_progress',
                  'completed',
                ].contains(a['status']),
              )
              .toList();
          if (own.length == 1) assignment = own.single['id'] as String;
          if (own.isEmpty && proceeding!['created_by'] == op.access().user.id) {
            assignment = 'owner';
          }
          model = capabilities!['default_model'] as String?;
        });
      }
    } on Object catch (error) {
      if (mounted) setState(() => failure = ApiFailure.from(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final op = ref.watch(operationsProvider);
    if (op == null) return const SizedBox.shrink();
    final assignments = objects(proceeding?['current_user_assignments'])
        .where(
          (a) => ['assigned', 'in_progress', 'completed'].contains(a['status']),
        )
        .toList();
    final permitted =
        capabilities?['configured'] == true &&
        capabilities?['external_enabled'] == true &&
        object(bootstrap?['transcription'])['permitted'] == true &&
        (object(
              object(bootstrap?['transcription'])['classification_eligibility'],
            ).isEmpty ||
            object(
                  object(
                    bootstrap?['transcription'],
                  )['classification_eligibility'],
                )[proceeding?['classification']] ==
                true) &&
        proceeding?['classification'] != 'restricted' &&
        (proceeding?['classification'] != 'public_source' ||
            op.access().has('transcription.process_external_public'));

    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: const Text('Transcribe prepared audio'),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  titleOf(widget.recording),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                if (failure != null) FailureNotice(failure!),
                if (capabilities == null) const LinearProgressIndicator(),
                if (capabilities != null) ...[
                  if (!permitted)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'External transcription is unavailable for this recording, account or deployment. Restricted proceedings are never eligible.',
                      ),
                    ),
                  DropdownButtonFormField<String>(
                    initialValue: language,
                    decoration: const InputDecoration(labelText: 'Language'),
                    items: [
                      for (final lang
                          in (capabilities!['languages'] as List? ?? []))
                        DropdownMenuItem(
                          value: lang.toString(),
                          child: Text(switch (lang) {
                            'en' => 'English',
                            'sw' => 'Kiswahili',
                            'mixed' => 'Mixed English / Kiswahili',
                            _ => 'Automatic',
                          }),
                        ),
                    ],
                    onChanged: busy ? null : (v) => language = v ?? 'mixed',
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue:
                        (capabilities!['models'] as List? ?? []).contains(model)
                        ? model
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Transcription model',
                    ),
                    items: [
                      for (final name in capabilities!['models'] as List? ?? [])
                        DropdownMenuItem(
                          value: name.toString(),
                          child: Text(name.toString()),
                        ),
                    ],
                    onChanged: busy ? null : (v) => model = v,
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: assignment,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Reporting assignment',
                    ),
                    items: [
                      if (proceeding?['created_by'] == op.access().user.id &&
                          assignments.isEmpty)
                        const DropdownMenuItem(
                          value: 'owner',
                          child: Text('Proceeding owner coverage'),
                        ),
                      for (final a in assignments)
                        DropdownMenuItem(
                          value: a['id'] as String,
                          child: Text(
                            '${label(a['scope'])} ${a['scope'] == 'segment' ? '${timeLabel(a['start_offset_ms'] as int?)}–${timeLabel(a['end_offset_ms'] as int?)}' : ''}',
                          ),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (v) => setState(() => assignment = v),
                  ),
                  if (object(capabilities!['diarization'])['enabled'] == true)
                    CheckboxListTile(
                      title: const Text(
                        'Request anonymous speaker diarization',
                      ),
                      value: diarization,
                      onChanged: busy
                          ? null
                          : (v) => setState(() => diarization = v ?? false),
                    ),
                  const SizedBox(height: 16),
                  const Text(
                    'The backend selects eligible audio for this assignment and applies its vocabulary and classification policy. Processing may incur provider charges. An uncertain outcome must be checked before retrying.',
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: consent,
                    onChanged: busy
                        ? null
                        : (v) => setState(() => consent = v ?? false),
                    title: const Text(
                      'I authorize external AI processing of this permitted audio interval.',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: busy || !permitted || !consent || assignment == null
                ? null
                : () async {
                    setState(() => busy = true);
                    try {
                      final fresh = await op.get(
                        'proceedings/${widget.recording['proceeding']}/',
                      );
                      if (fresh['classification'] == 'restricted') {
                        throw const ApiFailure(
                          'Restricted material cannot be sent for external transcription.',
                        );
                      }
                      final job = await op.create(
                        'transcription:${widget.recording['id']}',
                        'recordings/${widget.recording['id']}/transcription-jobs/',
                        {
                          if (assignment != 'owner')
                            'reporter_assignment': assignment,
                          'language_mode': language,
                          if (model != null) 'model_name': model,
                          'diarization': diarization,
                        },
                      );
                      if (context.mounted) {
                        Navigator.pop(context);
                        context.go('/transcription/jobs/${job['id']}');
                      }
                    } on Object catch (error) {
                      if (mounted) {
                        setState(() => failure = ApiFailure.from(error));
                      }
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            child: Text(busy ? 'Submitting…' : 'Start transcription'),
          ),
        ],
      ),
    );
  }
}

class TranscriptionJobScreen extends ConsumerWidget {
  const TranscriptionJobScreen({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final op = ref.watch(operationsProvider);
    if (op == null) return const SizedBox.shrink();
    return ResourcePane(
      path: 'transcription/jobs/$id/',
      poll: true,
      builder: (context, c) {
        final job = c.detail;
        if (job == null) return pageBody([]);
        return pageBody([
          pageHeading(
            context,
            'Transcription job',
            description:
                '${label(job['status'])} · ${label(job['current_step'])}',
            actions: [
              TextButton(
                onPressed: () => context.go('/recordings/${job['recording']}'),
                child: const Text('Open recording'),
              ),
              if (activeJob(job) &&
                  op.access().has('transcription.cancel_transcription'))
                OutlinedButton(
                  onPressed: () => performAction(
                    context,
                    op,
                    'transcription/jobs/$id/cancel/',
                    title: 'Cancel transcription?',
                    message: 'Completed work may remain available. Provider outcomes already in flight may be billable.',
                    onSuccess: () => c.refresh(),
                  ),
                  child: const Text('Cancel job'),
                ),
            ],
          ),
          if (job['progress'] is num)
            LinearProgressIndicator(
              value: ((job['progress'] as num).toDouble() / 100).clamp(0, 1),
            ),
          DetailFacts(job, [
            'model_name',
            'language_mode',
            'detected_language',
            'reporter_assignment',
            'total_units',
            'completed_units',
            'failed_units',
            'attempt_count',
            'max_attempts',
            'diarization_status',
            'error_code',
            'error_message',
            'not_before',
            'started_at',
            'finished_at',
          ]),
          if (job['retry_eligible'] == true &&
              op.access().has('transcription.retry_transcription'))
            OutlinedButton(
              onPressed: () => performAction(
                context,
                op,
                'transcription/jobs/$id/retry/',
                title: 'Retry eligible transcription work?',
                message: 'Only failed eligible intervals are retried. Provider processing may incur charges.',
                onSuccess: () => c.refresh(),
              ),
              child: const Text('Retry eligible intervals'),
            ),
          const SizedBox(height: 20),
          const SectionEyebrow('Processing intervals'),
          SizedBox(
            height: 350,
            child: ResourcePane(
              path: 'transcription/jobs/$id/chunks/',
              list: true,
              poll: activeJob(job),
              builder: (context, units) => pageBody([
                for (final unit in units.items)
                  RecordRow(
                    {
                      ...unit,
                      'title':
                          '${timeLabel(unit['start_offset_ms'] as int?)} – ${timeLabel(unit['end_offset_ms'] as int?)}',
                    },
                    subtitle:
                        '${label(unit['status'])} · ${unit['error_message'] ?? ''}',
                  ),
                pageMore(units),
              ]),
            ),
          ),
          const SizedBox(height: 20),
          TextButton(
            onPressed: () => context.go('/recordings/${job['recording']}'),
            child: const Text(
              'Open recording to view available transcript versions',
            ),
          ),
        ]);
      },
    );
  }
}

class TranscriptScreen extends ConsumerStatefulWidget {
  const TranscriptScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<TranscriptScreen> createState() => _TranscriptScreenState();
}

class _TranscriptScreenState extends ConsumerState<TranscriptScreen> {
  StudioAudioController? audio;
  final search = TextEditingController();
  final Map<String, String> speakerLabels = {};
  String? speakerTranscript;
  String filter = '';
  @override
  void dispose() {
    audio?.dispose();
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final op = ref.watch(operationsProvider);
    if (op == null) return const SizedBox.shrink();
    if (audio?.op != op) {
      audio?.dispose();
      audio = StudioAudioController(op);
    }
    return ResourcePane(
      path: 'transcripts/${widget.id}/',
      builder: (context, detail) {
        final transcript = detail.detail;
        if (transcript == null) return pageBody([]);
        if (speakerTranscript != widget.id &&
            op.access().has('transcription.view_speaker')) {
          speakerTranscript = widget.id;
          op
              .page('transcripts/${widget.id}/speakers/')
              .then((page) {
                if (mounted) {
                  setState(() {
                    for (final speaker in page.items) {
                      speakerLabels[speaker['id'] as String] =
                          (speaker['display_label'] ??
                                  speaker['diarization_label'] ??
                                  'Unidentified speaker')
                              .toString();
                    }
                  });
                }
              })
              .catchError((Object _) {});
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              child: pageHeading(
                context,
                'Raw transcript · version ${transcript['version']}',
                description:
                    'Read only · ${label(transcript['status'])} · ${label(transcript['source'])}',
                actions: [
                  if (op.access().has('editorial.add_workingtranscript'))
                    FilledButton.icon(
                      onPressed: () => createWorkingTranscript(
                        context,
                        op,
                        recordingId: transcript['recording'] as String,
                        rawTranscriptId: widget.id,
                      ),
                      icon: const Icon(Icons.edit_note, size: 18),
                      label: const Text('Create editorial working copy'),
                    ),
                  if (op.access().has('editorial.view_workingtranscript'))
                    TextButton(
                      onPressed: () => context.go(
                        '/editorial?recording=${transcript['recording']}',
                      ),
                      child: const Text('Existing human work'),
                    ),
                  TextButton(
                    onPressed: () => chooseAudioInterval(
                      context,
                      op,
                      audio!,
                      transcript['recording'] as String,
                    ),
                    child: const Text('Choose audio interval'),
                  ),
                  TextButton(
                    onPressed: () => chooseTranscriptVersion(
                      context,
                      transcript['recording'] as String,
                    ),
                    child: const Text('Choose version'),
                  ),

                  TextButton(
                    onPressed: () =>
                        context.go('/recordings/${transcript['recording']}'),
                    child: const Text('Recording & versions'),
                  ),
                  TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Quality and coverage'),
                        content: SizedBox(
                          width: 600,
                          height: 500,
                          child: ResourcePane(
                            path: 'transcripts/${widget.id}/quality/',
                            builder: (context, c) => pageBody([
                              if (c.detail != null)
                                DetailFacts(c.detail!, ['summary', 'coverage']),
                            ]),
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    ),
                    child: const Text('Quality & gaps'),
                  ),
                  TextButton(
                    onPressed: () =>
                        _evidence(context, op, 'speakers', 'Speaker labels'),
                    child: const Text('Speakers'),
                  ),
                  TextButton(
                    onPressed: () => _evidence(
                      context,
                      op,
                      'speaker-turns',
                      'Speaker turns and overlaps',
                    ),
                    child: const Text('Speaker turns'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: StudioAudioPlayer(
                controller: audio!,
                recording: transcript['recording'] as String,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: StudioSearchField(
                controller: search,
                hint: 'Search loaded segments only',
                onChanged: (v) => setState(() => filter = v.toLowerCase()),
              ),
            ),
            Expanded(
              child: ResourcePane(
                path: 'transcripts/${widget.id}/segments/',
                list: true,
                builder: (context, segments) => ListenableBuilder(
                  listenable: audio!,
                  builder: (context, _) => ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    itemCount: segments.items.length + 1,
                    itemBuilder: (context, index) {
                      if (index == segments.items.length) {
                        return pageMore(segments);
                      }
                      final segment = TranscriptSegment(segments.items[index]);
                      if (!segment.text.toLowerCase().contains(filter)) {
                        return const SizedBox.shrink();
                      }
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: segment.activeAt(audio!.positionMs)
                              ? Theme.of(context).colorScheme.primary
                                    .withValues(alpha: .08)
                              : Theme.of(context).colorScheme.surface,
                          border: Border.all(
                            color: Theme.of(context).colorScheme.outlineVariant,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  TextButton(
                                    onPressed: segment.start == null
                                        ? null
                                        : () async {
                                            if (audio!.recording == null) {
                                              await audio!.load(
                                                transcript['recording']
                                                    as String,
                                              );
                                            }
                                            if (audio!.failure == null) {
                                              await audio!.seekRecording(
                                                segment.start!,
                                              );
                                            }
                                          },
                                    child: Text(
                                      '${timeLabel(segment.start)} – ${timeLabel(segment.end)}',
                                    ),
                                  ),
                                  if (segment.data['speaker'] != null)
                                    Text(
                                      speakerLabels[segment.data['speaker']] ??
                                          'Speaker label not loaded',
                                    ),
                                  if (segment.data['language'] != null &&
                                      segment.data['language'] != '')
                                    StatusLabel(
                                      segment.data['language'].toString(),
                                    ),
                                ],
                              ),
                              SelectableText(
                                segment.text,
                                style: Theme.of(context).textTheme.bodyLarge,
                              ),
                              if (valueLabel(segment.data['quality_flags'])
                                  .isNotEmpty)
                                Text(
                                  valueLabel(segment.data['quality_flags']),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              if (op.access().has(
                                    'transcription.view_transcriptword',
                                  ) &&
                                  (segment.data['word_count'] as int? ?? 0) > 0)
                                TextButton(
                                  onPressed: () => _evidence(
                                    context,
                                    op,
                                    'segments/${segment.id}/words',
                                    'Word timings',
                                  ),
                                  child: const Text('Word timings'),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _evidence(
    BuildContext context,
    Operations op,
    String suffix,
    String title,
  ) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 620,
        height: 500,
        child: ResourcePane(
          path: 'transcripts/${widget.id}/$suffix/',
          list: true,
          builder: (context, c) => pageBody([
            for (final row in c.items)
              RecordRow(
                {
                  ...row,
                  'title':
                      row['display_label'] ??
                      row['diarization_label'] ??
                      row['text'] ??
                      '${timeLabel(row['start_offset_ms'] as int?)} – ${timeLabel(row['end_offset_ms'] as int?)}',
                },
                subtitle:
                    row['identification_status']?.toString() ??
                    '${timeLabel(row['start_offset_ms'] as int?)} – ${timeLabel(row['end_offset_ms'] as int?)}${row['overlap'] == true ? ' · Overlap' : ''}',
              ),
            pageMore(c),
          ]),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

Future<void> chooseAudioInterval(
  BuildContext context,
  Operations op,
  StudioAudioController audio,
  String recording,
) => showDialog<void>(
  context: context,
  builder: (dialogContext) => AlertDialog(
    title: const Text('Choose prepared audio interval'),
    content: SizedBox(
      width: 600,
      height: 460,
      child: ResourcePane(
        path: 'recordings/$recording/chunks/',
        list: true,
        builder: (context, c) => pageBody([
          const Text(
            'Only chunks fully contained within your reporting scope can be opened. Physical chunk padding is included in the scope check.',
          ),
          for (final chunk in c.items)
            RecordRow(
              {
                'title':
                    '${timeLabel(chunk['start_offset_ms'] as int?)} – ${timeLabel(chunk['end_offset_ms'] as int?)}',
              },
              onTap: () async {
                await audio.load(recording, chunk: chunk);
                if (dialogContext.mounted) {
                  if (audio.failure == null) {
                    Navigator.pop(dialogContext);
                  } else {
                    showStudioMessage(dialogContext, audio.failure!.message);
                  }
                }
              },
            ),
          pageMore(c),
        ]),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialogContext),
        child: const Text('Close'),
      ),
    ],
  ),
);
Future<void> chooseTranscriptVersion(BuildContext context, String recording) =>
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Transcript versions'),
        content: SizedBox(
          width: 560,
          height: 440,
          child: ResourcePane(
            path: 'recordings/$recording/transcripts/',
            list: true,
            builder: (context, c) => pageBody([
              for (final transcript in c.items)
                RecordRow(
                  {...transcript, 'title': 'Version ${transcript['version']}'},
                  onTap: () {
                    Navigator.pop(dialogContext);
                    context.go('/transcripts/${transcript['id']}');
                  },
                ),
              pageMore(c),
            ]),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
