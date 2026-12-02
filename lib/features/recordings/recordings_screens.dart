import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:record/record.dart';

import '../../core/errors/api_failure.dart';
import '../../core/widgets/studio_widgets.dart';
import '../operations/domain.dart';
import '../operations/forms.dart';
import '../operations/operations.dart';
import '../operations/widgets.dart';
import '../transcription/transcription_screens.dart';
import '../editorial/editorial_workspace.dart';
import 'studio_audio.dart';
import 'upload_service.dart';

final uploadsProvider = Provider<UploadService?>((ref) {
  final op = ref.watch(operationsProvider);
  if (op == null) return null;
  final uploads = UploadService(op);
  ref.onDispose(uploads.dispose);
  return uploads;
});

class RecordingListScreen extends ConsumerStatefulWidget {
  const RecordingListScreen({super.key, required this.proceeding});
  final String proceeding;
  @override
  ConsumerState<RecordingListScreen> createState() => _RecordingListState();
}

class _RecordingListState extends ConsumerState<RecordingListScreen> {
  final search = TextEditingController();
  Timer? debounce;
  String term = '', status = '', source = '';
  String get proceeding => widget.proceeding;
  @override
  void dispose() {
    search.dispose();
    debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final op = ref.watch(operationsProvider);
    if (op == null) return const SizedBox.shrink();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
          child: Column(
            children: [
              StudioSearchField(
                controller: search,
                hint: 'Search recording titles',
                onChanged: (value) {
                  debounce?.cancel();
                  debounce = Timer(const Duration(milliseconds: 350), () {
                    if (mounted) setState(() => term = value.trim());
                  });
                },
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final value in [
                    '',
                    'uploading',
                    'processing',
                    'ready',
                    'failed',
                    'archived',
                  ])
                    ChoiceChip(
                      label: Text(
                        value.isEmpty ? 'All statuses' : label(value),
                      ),
                      selected: status == value,
                      onSelected: (_) => setState(() => status = value),
                    ),
                  PopupMenuButton<String>(
                    tooltip: 'Recording source',
                    onSelected: (value) => setState(() => source = value),
                    itemBuilder: (_) => [
                      for (final value in [
                        '',
                        'recorded',
                        'imported',
                        'official_audio',
                      ])
                        PopupMenuItem(
                          value: value,
                          child: Text(
                            value.isEmpty ? 'Any source' : label(value),
                          ),
                        ),
                    ],
                    icon: const Icon(Icons.filter_list),
                  ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (op.access().hasAll([
                'recordings.add_recording',
                'recordings.upload_recording',
              ]))
                OutlinedButton.icon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    barrierDismissible: false,
                    builder: (context) => IngestDialog(proceeding: proceeding),
                  ),
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: const Text('Import audio'),
                ),
              if (op.access().hasAll([
                'recordings.add_recording',
                'recordings.upload_recording',
              ]))
                OutlinedButton.icon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    barrierDismissible: false,
                    builder: (context) => CaptureDialog(proceeding: proceeding),
                  ),
                  icon: const Icon(Icons.mic_none_outlined, size: 18),
                  label: const Text('Record audio'),
                ),
              TextButton(
                onPressed: () => context.go('/uploads'),
                child: const Text('Upload recovery'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ResourcePane(
            key: ValueKey('$term:$status:$source'),
            path: 'proceedings/$proceeding/recordings/',
            query: {
              if (term.isNotEmpty) 'search': term,
              if (status.isNotEmpty) 'status': status,
              if (source.isNotEmpty) 'source': source,
            },
            list: true,
            poll: true,
            builder: (context, c) => pageBody([
              if (c.items.isEmpty && !c.loading)
                const StudioEmptyState(
                  icon: Icons.graphic_eq_rounded,
                  title: 'No recordings yet',
                  description: 'Import a supported audio file or capture a recording with your microphone.',
                ),
              for (final item in c.items)
                RecordRow(
                  item,
                  icon: Icons.graphic_eq_rounded,
                  subtitle:
                      '${label(item['status'])} · ${label(item['source'])} · ${timeLabel(item['duration_ms'] as int?)}',
                  onTap: () => context.go('/recordings/${item['id']}'),
                ),
              pageMore(c),
            ]),
          ),
        ),
      ],
    );
  }
}

class IngestDialog extends ConsumerStatefulWidget {
  const IngestDialog({super.key, required this.proceeding});
  final String proceeding;
  @override
  ConsumerState<IngestDialog> createState() => _IngestDialogState();
}

class _IngestDialogState extends ConsumerState<IngestDialog> {
  final title = TextEditingController();
  bool busy = false;
  String? path, name;
  ApiFailure? failure;
  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final op = ref.watch(operationsProvider);
    final uploads = ref.watch(uploadsProvider);
    if (op == null || uploads == null) return const SizedBox.shrink();
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: const Text('Import audio'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (failure != null) ...[
                FailureNotice(failure!),
                const SizedBox(height: 16),
              ],
              TextField(
                controller: title,
                decoration: const InputDecoration(labelText: 'Recording title'),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () async {
                        try {
                          final bootstrap = await op.get('bootstrap/');
                          final result = await FilePicker.pickFile(
                            type: FileType.custom,
                            allowedExtensions:
                                (object(bootstrap['recording'])['formats']
                                        as List)
                                    .cast<String>(),
                          );
                          if (result != null && mounted) {
                            setState(() {
                              path = result.path;
                              name = result.name;
                            });
                          }
                        } on Object catch (error) {
                          if (mounted) {
                            setState(() => failure = ApiFailure.from(error));
                          }
                        }
                      },
                icon: const Icon(Icons.audio_file_outlined),
                label: Text(name ?? 'Choose audio file'),
              ),
              const SizedBox(height: 16),
              const Text(
                'A private recovery copy is retained while uploading. Your source file is never deleted. Uploads pause when the app becomes inactive.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: busy || path == null
                ? null
                : () async {
                    setState(() => busy = true);
                    try {
                      final bootstrap = await op.get('bootstrap/');
                      final item = await uploads.importFile(
                        path!,
                        name!,
                        widget.proceeding,
                        title.text,
                        object(bootstrap['recording']),
                      );
                      unawaited(uploads.run(item));
                      if (context.mounted) {
                        Navigator.pop(context);
                        context.go('/uploads');
                      }
                    } on Object catch (error) {
                      if (mounted) {
                        setState(() => failure = ApiFailure.from(error));
                      }
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            child: Text(busy ? 'Preparing…' : 'Start upload'),
          ),
        ],
      ),
    );
  }
}

class UploadRecoveryScreen extends ConsumerWidget {
  const UploadRecoveryScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uploads = ref.watch(uploadsProvider);
    if (uploads == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: uploads,
      builder: (context, _) => FutureBuilder<List<Json>>(
        future: uploads.pending(),
        builder: (context, snapshot) => pageBody([
          pageHeading(
            context,
            'Private audio & upload recovery',
            description: 'Recovery metadata is protected. Audio stays in private application storage. Uploads run only while the app is active. Resume checks server-accepted parts before transmitting.',
          ),
          if (snapshot.hasError)
            FailureNotice(ApiFailure.from(snapshot.error!)),
          if (snapshot.data?.isEmpty == true)
            const StudioEmptyState(
              icon: Icons.cloud_done_outlined,
              title: 'No interrupted uploads',
              description: 'Import or capture audio from a proceeding to start an upload.',
            ),
          const RecoveryExtras(),
          for (final item in snapshot.data ?? <Json>[])
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      item['name'].toString(),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      uploads.messages[item['local_id']] ??
                          'Ready to resume · Saved ${dateLabel(item['created_at'])}',
                    ),
                    if (uploads.accepted[item['local_id']] != null) ...[
                      const SizedBox(height: 12),
                      LinearProgressIndicator(
                        value:
                            uploads.accepted[item['local_id']]! /
                            (item['size'] as int),
                      ),
                      Text(
                        '${uploads.accepted[item['local_id']]} of ${item['size']} bytes accepted',
                      ),
                    ],
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: uploads.busy.contains(item['local_id'])
                              ? () => uploads.pause(item['local_id'] as String)
                              : () => uploads.run(item),
                          child: Text(
                            uploads.busy.contains(item['local_id'])
                                ? 'Pause'
                                : 'Resume',
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            if (await confirmAction(
                              context,
                              title: 'Cancel server upload?',
                              message: 'The private recovery copy will remain on this device.',
                              action: 'Cancel upload',
                            )) {
                              try {
                                await uploads.abort(item);
                              } on Object catch (e) {
                                if (context.mounted) {
                                  showStudioMessage(
                                    context,
                                    ApiFailure.from(e).message,
                                  );
                                }
                              }
                            }
                          },
                          child: const Text('Cancel upload'),
                        ),
                        TextButton(
                          onPressed: () async {
                            if (await confirmAction(
                              context,
                              title: 'Remove private recovery copy?',
                              message: 'This removes only the app-owned copy and recovery metadata. Your imported source file remains unchanged.',
                              action: 'Remove copy',
                            )) {
                              try {
                                await uploads.discard(item);
                              } on Object catch (e) {
                                if (context.mounted) {
                                  showStudioMessage(
                                    context,
                                    ApiFailure.from(e).message,
                                  );
                                }
                              }
                            }
                          },
                          child: const Text('Remove copy'),
                        ),
                        if (item['recording'] != null)
                          TextButton(
                            onPressed: () =>
                                context.go('/recordings/${item['recording']}'),
                            child: const Text('Open recording'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class RecordingDetailScreen extends ConsumerStatefulWidget {
  const RecordingDetailScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<RecordingDetailScreen> createState() =>
      _RecordingDetailScreenState();
}

class _RecordingDetailScreenState extends ConsumerState<RecordingDetailScreen> {
  StudioAudioController? audio;
  String tab = 'overview';
  int revision = 0;
  @override
  void dispose() {
    audio?.dispose();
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
    final path = 'recordings/${widget.id}/';
    return ResourcePane(
      key: ValueKey('${widget.id}:$revision'),
      path: path,
      poll: true,
      builder: (context, c) {
        final data = c.detail;
        if (data == null) return pageBody([]);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              child: pageHeading(
                context,
                titleOf(data),
                description:
                    '${label(data['source'])} · ${label(data['status'])}',
                actions: [
                  TextButton(
                    onPressed: () => context.go(
                      '/proceedings/${data['proceeding']}?tab=recordings',
                    ),
                    child: const Text('Open proceeding'),
                  ),
                  if (op.access().has('editorial.view_workingtranscript'))
                    TextButton(
                      onPressed: () =>
                          context.go('/editorial?recording=${widget.id}'),
                      child: const Text('Human editorial work'),
                    ),
                  if (op.access().has('editorial.add_workingtranscript'))
                    OutlinedButton.icon(
                      onPressed: data['status'] != 'ready'
                          ? null
                          : () => createWorkingTranscript(
                              context,
                              op,
                              recordingId: widget.id,
                            ),
                      icon: const Icon(Icons.edit_note, size: 18),
                      label: const Text('Create working transcript'),
                    ),
                  if (allows(data, 'update'))
                    TextButton(
                      onPressed: () async {
                        await editRecord(
                          context,
                          op,
                          title: 'Edit recording metadata',
                          schema: 'PatchedRecordingUpdateRequest',
                          path: path,
                          method: 'PATCH',
                          initial: data,
                          parentPath: path,
                          parentAction: 'update',
                        );
                        if (mounted) setState(() => revision++);
                      },
                      child: const Text('Edit metadata'),
                    ),
                  for (final action in ['process', 'retry', 'archive'])
                    if (allows(data, action))
                      OutlinedButton(
                        onPressed: () => performAction(
                          context,
                          op,
                          '$path$action/',
                          title: '${label(action)} recording?',
                          message: action == 'archive'
                              ? 'Archiving can cancel active preparation. Continue?'
                              : 'The backend will validate preparation and retry eligibility.',
                          onSuccess: () => setState(() => revision++),
                        ),
                        child: Text(label(action)),
                      ),
                  if (op.access().has('transcription.add_transcriptionjob'))
                    FilledButton.icon(
                      onPressed: data['status'] == 'ready'
                          ? () => showDialog<void>(
                              context: context,
                              barrierDismissible: false,
                              builder: (context) =>
                                  TranscriptionDialog(recording: data),
                            )
                          : null,
                      icon: const Icon(Icons.subtitles_outlined, size: 18),
                      label: const Text('Transcribe'),
                    ),
                ],
              ),
            ),
            if (allows(data, 'playback'))
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: StudioAudioPlayer(
                  controller: audio!,
                  recording: widget.id,
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 6,
                children: [
                  for (final item in [
                    'overview',
                    if (op.access().has('recordings.view_audioprocessingjob'))
                      'preparation',
                    if (op.access().has('recordings.view_audiochunk')) 'chunks',
                    if (op.access().has('transcription.view_transcriptionjob'))
                      'transcription',
                    if (op.access().has('transcription.view_transcript'))
                      'transcripts',
                  ])
                    ChoiceChip(
                      label: Text(label(item)),
                      selected: tab == item,
                      onSelected: (_) => setState(() => tab = item),
                    ),
                ],
              ),
            ),
            Expanded(
              child: tab == 'overview'
                  ? pageBody([
                      DetailFacts(data, [
                        'original_filename',
                        'file_size',
                        'duration_ms',
                        'mime_type',
                        'codec',
                        'sample_rate',
                        'channels',
                        'recorded_at',
                        'timeline_offset_ms',
                        'alignment',
                        'upload',
                        'processing',
                      ]),
                      if (allows(data, 'upload'))
                        TextButton(
                          onPressed: () => context.go('/uploads'),
                          child: const Text('Resume retained upload'),
                        ),
                    ])
                  : ResourcePane(
                      key: ValueKey(tab),
                      path: tab == 'preparation'
                          ? '${path}jobs/'
                          : tab == 'transcription'
                          ? '${path}transcription-jobs/'
                          : '$path$tab/',
                      list: true,
                      poll: tab == 'transcription' || tab == 'preparation',
                      builder: (context, rows) => pageBody([
                        if (rows.items.isEmpty && !rows.loading)
                          const Text('No entries available.'),
                        for (final item in rows.items)
                          RecordRow(
                            {
                              ...item,
                              'title': tab == 'transcripts'
                                  ? 'Transcript version ${item['version']}'
                                  : tab == 'chunks'
                                  ? 'Audio interval ${timeLabel(item['start_offset_ms'] as int?)} – ${timeLabel(item['end_offset_ms'] as int?)}'
                                  : label(
                                      item['current_step'] ?? item['status'],
                                    ),
                            },
                            subtitle: tab == 'preparation'
                                ? '${label(item['status'])} · ${item['progress']} · ${item['error_message'] ?? ''}'
                                : label(item['status']),
                            onTap: tab == 'transcripts'
                                ? () => context.go('/transcripts/${item['id']}')
                                : tab == 'transcription'
                                ? () => context.go(
                                    '/transcription/jobs/${item['id']}',
                                  )
                                : tab == 'preparation'
                                ? () => showDialog<void>(
                                    context: context,
                                    builder: (context) => AlertDialog(
                                      title: const Text(
                                        'Audio preparation job',
                                      ),
                                      content: SizedBox(
                                        width: 480,
                                        child: SingleChildScrollView(
                                          child: DetailFacts(item, [
                                            'status',
                                            'current_step',
                                            'progress',
                                            'attempt_count',
                                            'max_attempts',
                                            'processing_version',
                                            'error_code',
                                            'error_message',
                                            'started_at',
                                            'finished_at',
                                            'updated_at',
                                          ]),
                                        ),
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(context),
                                          child: const Text('Close'),
                                        ),
                                      ],
                                    ),
                                  )
                                : null,
                            actions: tab == 'chunks'
                                ? [
                                    TextButton(
                                      onPressed: () async {
                                        await audio!.load(
                                          widget.id,
                                          chunk: item,
                                        );
                                        if (audio!.failure == null) {
                                          audio!.toggle();
                                        }
                                      },
                                      child: const Text(
                                        'Play authorized chunk',
                                      ),
                                    ),
                                  ]
                                : [],
                          ),
                        pageMore(rows),
                      ]),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class CaptureDialog extends ConsumerStatefulWidget {
  const CaptureDialog({super.key, required this.proceeding});
  final String proceeding;
  @override
  ConsumerState<CaptureDialog> createState() => _CaptureDialogState();
}

class _CaptureDialogState extends ConsumerState<CaptureDialog>
    with WidgetsBindingObserver {
  final recorder = AudioRecorder();
  final watch = Stopwatch();
  final title = TextEditingController();
  Timer? ticker;
  bool recording = false, paused = false, busy = false;
  String? path;
  ApiFailure? failure;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && recording) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && recording && !paused) {
      recorder.pause();
      watch.stop();
      if (mounted) setState(() => paused = true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ticker?.cancel();
    watch.stop();
    unawaited(recorder.dispose());
    title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final op = ref.watch(operationsProvider);
    final uploads = ref.watch(uploadsProvider);
    if (op == null || uploads == null) return const SizedBox.shrink();
    return PopScope(
      canPop: !recording && !busy,
      child: AlertDialog(
        title: const Text('Capture audio'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (failure != null) FailureNotice(failure!),
              TextField(
                controller: title,
                enabled: !recording,
                decoration: const InputDecoration(labelText: 'Recording title'),
              ),
              const SizedBox(height: 24),
              Text(
                timeLabel(watch.elapsedMilliseconds),
                style: Theme.of(context).textTheme.displaySmall,
              ),
              const SizedBox(height: 12),
              Text(
                recording
                    ? (paused
                          ? 'Paused · audio retained privately'
                          : 'Recording microphone audio')
                    : 'Recording starts only when you press Start.',
              ),
            ],
          ),
        ),
        actions: [
          if (!recording)
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          if (recording)
            TextButton(
              onPressed: () async {
                if (paused) {
                  await recorder.resume();
                  watch.start();
                } else {
                  await recorder.pause();
                  watch.stop();
                }
                if (mounted) setState(() => paused = !paused);
              },
              child: Text(paused ? 'Resume' : 'Pause'),
            ),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setState(() => busy = true);
                    try {
                      if (!recording) {
                        if (!await recorder.hasPermission()) {
                          throw const ApiFailure(
                            'Microphone access is required to capture audio. Enable it in device settings.',
                          );
                        }
                        path = await uploads.privatePath('m4a');
                        await uploads.saveCapture(
                          path!,
                          widget.proceeding,
                          title.text,
                        );
                        await recorder.start(
                          const RecordConfig(encoder: AudioEncoder.aacLc),
                          path: path!,
                        );
                        watch.start();
                        if (mounted) setState(() => recording = true);
                      } else {
                        await recorder.stop();
                        watch.stop();
                        recording = false;
                        final bootstrap = await op.get('bootstrap/');
                        final item = await uploads.importFile(
                          path!,
                          path!.split(Platform.pathSeparator).last,
                          widget.proceeding,
                          title.text,
                          object(bootstrap['recording']),
                          source: 'recorded',
                          alreadyPrivate: true,
                        );
                        if (context.mounted) {
                          Navigator.pop(context);
                          if (await confirmAction(
                            context,
                            title: 'Upload captured audio?',
                            message: 'Your microphone recording is retained privately. Upload it to this proceeding now?',
                            action: 'Upload',
                          )) {
                            unawaited(uploads.run(item));
                          }
                          if (context.mounted) context.go('/uploads');
                        }
                      }
                    } on Object catch (e) {
                      if (mounted) setState(() => failure = ApiFailure.from(e));
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            child: Text(
              busy
                  ? 'Working…'
                  : recording
                  ? 'Finish recording'
                  : 'Start recording',
            ),
          ),
        ],
      ),
    );
  }
}

class RecoveryExtras extends ConsumerStatefulWidget {
  const RecoveryExtras({super.key});
  @override
  ConsumerState<RecoveryExtras> createState() => _RecoveryExtrasState();
}

class _RecoveryExtrasState extends ConsumerState<RecoveryExtras> {
  int version = 0;
  bool busy = false;
  ApiFailure? failure;
  @override
  Widget build(BuildContext context) {
    final op = ref.watch(operationsProvider);
    final uploads = ref.watch(uploadsProvider);
    if (op == null || uploads == null) return const SizedBox.shrink();
    return FutureBuilder<void>(
      key: ValueKey(version),
      future: op.loadJournal(),
      builder: (context, snapshot) {
        final creations = object(op.journal['creations']);
        final captures = objects(op.journal['captures']);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (failure != null) FailureNotice(failure!),
            if (creations.isNotEmpty) ...[
              const SectionEyebrow('Requests awaiting confirmation'),
              const SizedBox(height: 12),
            ],
            for (final entry in creations.entries)
              RecordRow(
                {'title': titleOf(object(object(entry.value)['input']))},
                subtitle: 'Saved creation request. Rechecking uses its original identifier.',
                actions: [
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            if (!await confirmAction(
                              context,
                              title: 'Check this creation request?',
                              message: 'This reuses the saved details and original request identifier. A completed creation will not be duplicated.',
                              action: 'Check request',
                            )) {
                              return;
                            }
                            setState(() => busy = true);
                            try {
                              final result = await op.retryCreation(entry.key);
                              if (context.mounted) {
                                final path = object(
                                  entry.value,
                                )['path'].toString();
                                context.go(
                                  path.contains('transcription-jobs')
                                      ? '/transcription/jobs/${result['id']}'
                                      : path == 'proceedings/'
                                      ? '/proceedings/${result['id']}'
                                      : '/recordings/${result['id']}',
                                );
                              }
                            } on Object catch (e) {
                              if (mounted) {
                                setState(() => failure = ApiFailure.from(e));
                              }
                            } finally {
                              if (mounted) setState(() => busy = false);
                            }
                          },
                    child: const Text('Check request'),
                  ),
                ],
              ),
            if (captures.isNotEmpty) ...[
              const SizedBox(height: 20),
              const SectionEyebrow('Retained microphone originals'),
              const Text(
                'Interrupted captures may need review. Files stay private until you deliberately queue or remove them.',
              ),
            ],
            for (final capture in captures)
              RecordRow(
                {
                  'title': capture['title'] == ''
                      ? 'Captured audio'
                      : capture['title'] ?? 'Captured audio',
                },
                subtitle: 'Saved ${dateLabel(capture['created_at'])}',
                actions: [
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            setState(() => busy = true);
                            try {
                              final pending = await uploads.pending();
                              if (pending.any(
                                (p) => p['path'] == capture['path'],
                              )) {
                                throw const ApiFailure(
                                  'This capture is already in the upload queue. Use Resume above.',
                                );
                              }
                              final bootstrap = await op.get('bootstrap/');
                              await uploads.importFile(
                                capture['path'] as String,
                                (capture['path'] as String)
                                    .split(Platform.pathSeparator)
                                    .last,
                                capture['proceeding'] as String,
                                capture['title'] as String? ?? '',
                                object(bootstrap['recording']),
                                source: 'recorded',
                                alreadyPrivate: true,
                              );
                              if (context.mounted) {
                                setState(() => version++);
                                showStudioMessage(
                                  context,
                                  'Captured audio added to the private upload queue. Press Resume to upload.',
                                );
                              }
                            } on Object catch (e) {
                              if (mounted) {
                                setState(() => failure = ApiFailure.from(e));
                              }
                            } finally {
                              if (mounted) setState(() => busy = false);
                            }
                          },
                    child: const Text('Queue retained audio'),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            if (!await confirmAction(
                              context,
                              title: 'Remove captured audio permanently?',
                              message: 'This removes the app-owned microphone original from this device. Ensure it is no longer needed and any required server copy has been verified.',
                              action: 'Remove original',
                            )) {
                              return;
                            }
                            try {
                              if ((await uploads.pending()).any(
                                (p) => p['path'] == capture['path'],
                              )) {
                                throw const ApiFailure(
                                  'Remove or finish the pending upload before deleting its original.',
                                );
                              }
                              await uploads.removeCapture(capture);
                              if (mounted) setState(() => version++);
                            } on Object catch (e) {
                              if (mounted) {
                                setState(() => failure = ApiFailure.from(e));
                              }
                            }
                          },
                    child: const Text('Remove original'),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}
