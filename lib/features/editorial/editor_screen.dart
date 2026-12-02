import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/errors/api_failure.dart';
import '../../core/widgets/studio_widgets.dart';
import '../operations/domain.dart';
import '../recordings/studio_audio.dart';
import '../transcription/transcription_screens.dart';
import 'editorial_controller.dart';
import 'editorial_widgets.dart';
import '../reports/reports_screens.dart';
import 'editor_panels.dart';

Future<bool> leaveEditorial(
  BuildContext context,
  EditorialController? editor,
) async {
  if (editor == null || editor.revoked || editor.op.closed || !editor.dirty) {
    return true;
  }
  final choice = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Your changes need attention'),
      content: const Text(
        'Save before leaving, or retain your changes in this authorized session. Unsaved content cannot survive application termination. Logout clears it.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, 'stay'),
          child: const Text('Stay here'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, 'keep'),
          child: const Text('Keep in memory & leave'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, 'save'),
          child: const Text('Save & leave'),
        ),
      ],
    ),
  );
  return choice == 'keep' || (choice == 'save' && await editor.flush());
}

class TranscriptEditorScreen extends ConsumerStatefulWidget {
  const TranscriptEditorScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<TranscriptEditorScreen> createState() =>
      _TranscriptEditorScreenState();
}

class _TranscriptEditorScreenState
    extends ConsumerState<TranscriptEditorScreen> {
  EditorialController? editor;
  StudioAudioController? audio;
  final active = ValueNotifier<String?>(null);
  final Map<String, GlobalKey> visibleKeys = {};
  final Set<String> selected = {};
  final find = TextEditingController();
  final findFocus = FocusNode();
  String search = '', panel = '';
  bool follow = false, showFind = false;
  String? focusedId;
  String? caretBlockId;
  String? linkedBlock;
  int caret = 0;
  @override
  void dispose() {
    audio?.removeListener(syncAudio);
    audio?.dispose();
    active.dispose();
    find.dispose();
    findFocus.dispose();
    super.dispose();
  }

  void syncAudio() {
    final e = editor;
    final a = audio;
    if (e == null || a == null) return;
    final id =
        e.blocks
                .where((b) => TranscriptSegment(b).activeAt(a.positionMs))
                .firstOrNull?['id']
            as String?;
    if (active.value == id) return;
    active.value = id;
    final blockContext = visibleKeys[id]?.currentContext;
    if (follow && blockContext != null && focusedId == null) {
      Scrollable.ensureVisible(
        blockContext,
        alignment: .25,
        duration: const Duration(milliseconds: 180),
      );
    }
  }

  Future<void> seek(Json block) async {
    if (block['start_offset_ms'] == null) return;
    final a = audio!;
    if (a.recording == null) {
      await a.load(editor!.document!['recording'] as String);
    }
    if (!mounted) return;
    if (a.failure == null) {
      await a.seekRecording(block['start_offset_ms'] as int);
    }
    if (a.failure != null && mounted) {
      showStudioMessage(
        context,
        '${a.failure!.message} Choose an authorized prepared interval. Editing remains available.',
      );
    }
  }

  Future<void> showPanel(String name) async {
    if (MediaQuery.sizeOf(context).width >= 1050) {
      setState(() => panel = panel == name ? '' : name);
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * .88,
        child: tools(name),
      ),
    );
  }

  Widget tools(String name) => EditorPanel(
    key: ValueKey('$name:${editor!.revision}'),
    kind: name,
    editor: editor!,
    selected: selected,
    onJump: jumpTo,
    onClose: () {
      if (MediaQuery.sizeOf(context).width >= 1050) {
        setState(() => panel = '');
      } else {
        Navigator.pop(context);
      }
    },
    session: ref.read(editorialSessionProvider)!,
    onSeek: (ms) => seek({'start_offset_ms': ms}),
  );
  Future<void> jumpTo(String id) async {
    while (!editor!.blocks.any((b) => b['id'] == id) &&
        editor!.next != null &&
        !editor!.revoked) {
      await editor!.load(append: true);
      if (editor!.failure != null || editor!.state == SaveState.conflict) break;
    }
    if (!mounted) return;
    setState(() {
      search = '';
      find.clear();
      linkedBlock = id;
    });
  }

  Future<void> action(Json block, String kind) async {
    final e = editor!;
    final id = block['id'] as String;
    try {
      if (!await e.flush() || !mounted) return;
      block = e.blocks.where((b) => b['id'] == id).firstOrNull ?? block;
      Json? operation;
      final extraOperations = <Json>[];
      switch (kind) {
        case 'structure':
          final values = await editorialForm(
            context,
            op: e.op,
            title: 'Structure and language',
            description: block['block_type'] == 'procedural_event'
                ? 'Confirm the exact observed procedural event before saving.'
                : 'Change structural metadata without inventing timing.',
            fields: [
              EditorialField('text', 'Text', value: e.textFor(block), lines: 4),
              EditorialField(
                'language',
                'Language',
                value: block['language'] ?? '',
                required: false,
              ),
              if (block['block_type'] == 'heading') ...[
                EditorialField(
                  'heading_level',
                  'Heading level (1–6)',
                  value: block['heading_level'] ?? 1,
                  integer: true,
                ),
                EditorialField(
                  'heading_category',
                  'Category',
                  value: block['heading_category'] ?? 'custom',
                  choices: {
                    for (final c in [
                      'prayers',
                      'communication_from_chair',
                      'petitions',
                      'papers',
                      'notices_of_motion',
                      'questions',
                      'statements',
                      'motions',
                      'bills',
                      'committee_business',
                      'adjournment',
                      'custom',
                    ])
                      c: label(c),
                  },
                ),
              ],
              if (block['block_type'] == 'procedural_event')
                EditorialField(
                  'procedural_event_type',
                  'Observed procedural event',
                  value: block['procedural_event_type'] ?? 'custom',
                  choices: {
                    for (final c in [
                      'applause',
                      'laughter',
                      'interruption',
                      'inaudible',
                      'overlapping_speech',
                      'language_change',
                      'question_proposed',
                      'question_put',
                      'question_agreed',
                      'question_negatived',
                      'division',
                      'suspension',
                      'resumption',
                      'adjournment',
                      'custom',
                    ])
                      c: label(c),
                  },
                ),
            ],
            submit: (v) async => v,
            action: block['block_type'] == 'procedural_event'
                ? 'Confirm event & save'
                : 'Save structure',
          );
          if (values == null) return;
          operation = {
            'type': 'update_block',
            'block_id': id,
            'changes': {
              ...values,
              if (block['block_type'] == 'procedural_event')
                'event_confirmed': true,
            },
          };
        case 'verify':
          operation = {
            'type': 'verify_block',
            'block_id': id,
            'verified': block['verification_status'] != 'human_verified',
          };
        case 'delete':
          if (!await confirmAction(
                context,
                title: 'Delete this block?',
                message: 'The backend preserves its history and original source evidence.',
                action: 'Delete block',
              ) ||
              !mounted) {
            return;
          }
          operation = {'type': 'delete_block', 'block_id': id};
        case 'insert':
          await insertBlock(context, e, after: id);
          return;
        case 'timing':
          final values = await editorialForm(
            context,
            op: e.op,
            title: 'Correct recording-relative timing',
            description: 'Use observed integer milliseconds. Leave both offsets blank to keep this block untimed. Overlap must be a deliberate human decision.',
            fields: [
              EditorialField(
                'start_offset_ms',
                'Start (ms)',
                value: block['start_offset_ms'],
                integer: true,
                required: false,
              ),
              EditorialField(
                'end_offset_ms',
                'End (ms)',
                value: block['end_offset_ms'],
                integer: true,
                required: false,
              ),
              const EditorialField(
                'overlap',
                'Overlapping speech',
                value: 'no',
                choices: {
                  'no': 'No overlap authorization',
                  'yes': 'I confirm overlapping speech',
                },
              ),
            ],
            submit: (v) async => v,
          );
          if (values == null) return;
          operation = {
            'type': 'set_timing',
            'block_id': id,
            'start_offset_ms': values['start_offset_ms'] == ''
                ? null
                : values['start_offset_ms'],
            'end_offset_ms': values['end_offset_ms'] == ''
                ? null
                : values['end_offset_ms'],
            'allow_overlap': values['overlap'] == 'yes',
          };
        case 'speaker':
          final value = await pickSpeaker(context, e);
          if (value == null) return;
          operation = {
            'type': 'assign_speaker',
            'block_id': id,
            'working_speaker_id': value == 'none' ? null : value,
          };
        case 'split':
          final text = e.textFor(block);
          final offset = caretBlockId == id ? caret : 0;
          if (offset <= 0 || offset >= text.length) {
            showStudioMessage(
              context,
              'Place the text caret inside this speech block before splitting.',
            );
            return;
          }
          final cp = codePointOffset(text, offset);
          final values = await editorialForm(
            context,
            op: e.op,
            title: 'Split speech at the caret',
            description:
                'First part:\n${text.substring(0, offset)}\n\nSecond part:\n${text.substring(offset)}${block['start_offset_ms'] != null ? '\nSelect a real internal audio boundary; no word timing is inferred.' : '\nBoth new blocks remain untimed.'}',
            fields: [
              if (block['start_offset_ms'] != null)
                const EditorialField(
                  'split_offset_ms',
                  'Observed split time (ms)',
                  integer: true,
                ),
            ],
            submit: (v) async => v,
            action: 'Confirm split',
          );
          if (values == null) return;
          operation = {
            'type': 'split_block',
            'block_id': id,
            'split_index': cp,
            'new_block_id': const Uuid().v4(),
            ...values,
          };
        case 'merge':
          final index = e.blocks.indexWhere((b) => b['id'] == id);
          if (index + 1 >= e.blocks.length) {
            showStudioMessage(context, 'Load the next page before merging.');
            return;
          }
          final right = e.blocks[index + 1];
          if (right['block_type'] != 'speech' ||
              block['block_type'] != 'speech') {
            showStudioMessage(
              context,
              'Only adjacent speech blocks can be merged.',
            );
            return;
          }
          final values = await editorialForm(
            context,
            op: e.op,
            title: 'Merge adjacent speech',
            description: 'Original source relationships are combined. Mixing timed and untimed blocks clears timing. Existing overlap decisions are retained. Confirm the attribution for the combined speech.',
            fields: [
              EditorialField(
                'working_speaker_id',
                'Combined speaker',
                value: 'none',
                choices: {
                  'none': 'Leave unidentified',
                  for (final s in e.speakers) s['id'] as String: titleOf(s),
                },
              ),
              const EditorialField(
                'overlap',
                'Overlap decision',
                value: 'existing',
                choices: {
                  'existing': 'Keep existing source/human overlap decisions',
                  'confirmed': 'I explicitly confirm overlapping speech',
                },
              ),
            ],
            submit: (v) async => v,
            action: 'Confirm merge',
          );
          if (values == null) return;
          operation = {
            'type': 'merge_blocks',
            'left_id': id,
            'right_id': right['id'],
            'working_speaker_id': values['working_speaker_id'] == 'none'
                ? null
                : values['working_speaker_id'],
          };
          if (values['overlap'] == 'confirmed' &&
              block['start_offset_ms'] != null &&
              right['start_offset_ms'] != null) {
            final leftStart = block['start_offset_ms'] as int,
                rightStart = right['start_offset_ms'] as int,
                leftEnd = block['end_offset_ms'] as int,
                rightEnd = right['end_offset_ms'] as int;
            extraOperations.add({
              'type': 'set_timing',
              'block_id': id,
              'start_offset_ms': leftStart < rightStart
                  ? leftStart
                  : rightStart,
              'end_offset_ms': leftEnd > rightEnd ? leftEnd : rightEnd,
              'allow_overlap': true,
            });
          }
        case 'up' || 'down':
          while (e.next != null) {
            await e.load(append: true);
            if (e.failure != null ||
                e.revoked ||
                e.state == SaveState.conflict) {
              return;
            }
          }
          final ids = e.blocks.map((b) => b['id']).toList();
          final old = ids.indexOf(id),
              target = ids.indexOf(id) + (kind == 'up' ? -1 : 1);
          if (target < 0 || target >= ids.length) return;
          ids.removeAt(old);
          ids.insert(target, id);
          operation = {'type': 'reorder_blocks', 'block_ids': ids};
        case 'issue':
          final v = await editorialForm(
            context,
            op: e.op,
            title: 'Raise an editorial issue',
            fields: const [
              EditorialField('issue_type', 'Issue type', value: 'human_review'),
              EditorialField('description', 'Description', lines: 3),
              EditorialField(
                'severity',
                'Severity',
                value: 'warning',
                choices: {
                  'warning': 'Non-blocking warning',
                  'blocker': 'Blocking issue',
                },
              ),
            ],
            submit: (v) async => v,
          );
          if (v == null) return;
          operation = {
            'type': 'create_issue',
            'issue': {'affected_block_id': id, ...v},
          };
        case 'source':
          if (e.op.access().has('transcription.view_transcriptword')) {
            await evidenceDialog(
              context,
              'Original source word evidence · edited text is not realigned',
              '${e.base}blocks/$id/source-words/',
            );
          }
          return;
      }
      if (operation != null && mounted) {
        await e.operation([operation, ...extraOperations]);
      }
    } on Object catch (error) {
      if (mounted) showStudioMessage(context, ApiFailure.from(error).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(editorialSessionProvider);
    if (session == null) return const SizedBox.shrink();
    final current = session.editor(widget.id);
    if (editor != current) {
      find.clear();
      search = '';
      selected.clear();
      visibleKeys.clear();
      focusedId = null;
      editor = current;
      audio?.removeListener(syncAudio);
      audio?.dispose();
      audio = StudioAudioController(session.op)..addListener(syncAudio);
      if (current.document == null && !current.revoked) {
        unawaited(Future.microtask(current.load));
      }
    }
    final e = editor!;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () =>
            unawaited(e.save()),
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          setState(() => showFind = true);
          findFocus.requestFocus();
        },
        const SingleActivator(
          LogicalKeyboardKey.space,
          control: true,
          alt: true,
        ): () {
          if (audio!.recording != null && audio!.failure == null) {
            audio!.toggle();
          }
        },
      },
      child: ListenableBuilder(
        listenable: e,
        builder: (context, _) {
          if (e.revoked) {
            return const Center(
              child: Text(
                'This editorial session has ended or access has changed. Sensitive local content was cleared.',
              ),
            );
          }
          final doc = e.document;
          if (doc == null) {
            return Column(
              children: [
                if (e.loading) const LinearProgressIndicator(),
                if (e.failure != null)
                  FailureNotice(e.failure!, onRetry: e.load),
              ],
            );
          }
          final wide = MediaQuery.sizeOf(context).width >= 1050;
          final shownBlocks = e.blocks
              .where(
                (b) =>
                    (linkedBlock == null || b['id'] == linkedBlock) &&
                    (e.textFor(b).toLowerCase().contains(search) ||
                        b['id'].toString().contains(search)),
              )
              .toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 16, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SectionEyebrow('Working transcript'),
                          Text(
                            titleOf(doc),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Text(
                            '${label(doc['status'])} · revision ${e.revision}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: e.state == SaveState.saving
                          ? null
                          : e.pending != null && e.state != SaveState.conflict
                          ? e.retry
                          : e.save,
                      icon: Icon(
                        e.state == SaveState.saved
                            ? Icons.cloud_done_outlined
                            : Icons.save_outlined,
                        size: 18,
                      ),
                      label: Text(switch (e.state) {
                        SaveState.unsaved => 'Unsaved',
                        SaveState.saving => 'Saving…',
                        SaveState.saved => 'Saved',
                        SaveState.interrupted =>
                          'Connection interrupted · retry',
                        SaveState.conflict => 'Conflict',
                        SaveState.failed => 'Save failed · retry',
                        SaveState.readOnly => 'Read only',
                      }),
                    ),
                    if (e.op.access().has('reports.generate_draft'))
                      IconButton(
                        tooltip: 'Generate draft document',
                        icon: const Icon(Icons.file_download_outlined),
                        onPressed: () => generateDocument(
                          context,
                          ref.read(editorialSessionProvider)!,
                          workingId: widget.id,
                        ),
                      ),
                  ],
                ),
              ),
              if (e.loading) const LinearProgressIndicator(minHeight: 2),
              if (e.failure != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: FailureNotice(
                    e.failure!,
                    onRetry: e.state == SaveState.conflict
                        ? e.inspectConflict
                        : e.load,
                  ),
                ),
              if (e.state == SaveState.conflict)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      const Text(
                        'Your changes are preserved. Inspect the server revision before reconciling.',
                      ),
                      TextButton(
                        onPressed: () => reconcileDialog(context, e),
                        child: const Text('Compare & reconcile'),
                      ),
                    ],
                  ),
                ),
              if ([400, 413].contains(e.failure?.status))
                TextButton(
                  onPressed: e.releaseRejectedAttempt,
                  child: const Text('Keep text and correct rejected input'),
                ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    for (final item in [
                      if (e.op.access().has('editorial.view_workingspeaker'))
                        ('speakers', Icons.people_outline),
                      if (e.op.access().hasAll([
                        'editorial.view_reviewissue',
                        'editorial.view_transcriptblock',
                        'editorial.view_workingspeaker',
                      ]))
                        ('quality', Icons.fact_check_outlined),
                      if (e.op.access().has(
                        'editorial.view_editorialsuggestion',
                      ))
                        ('suggestions', Icons.auto_fix_high_outlined),
                      if (e.op.access().has('editorial.view_editoperation'))
                        ('history', Icons.history),
                      ('comparison', Icons.compare_arrows),
                      if (e.op.access().has('editorial.view_submission'))
                        ('submissions', Icons.send_outlined),
                      ('source', Icons.source_outlined),
                    ])
                      TextButton.icon(
                        onPressed: () => showPanel(item.$1),
                        icon: Icon(item.$2, size: 18),
                        label: Text(label(item.$1)),
                      ),
                    IconButton(
                      onPressed: () => setState(() => showFind = !showFind),
                      icon: const Icon(Icons.search),
                      tooltip: 'Find loaded text · Ctrl+F',
                    ),
                    IconButton(
                      onPressed: e.canChange
                          ? () => insertBlock(context, e)
                          : null,
                      icon: const Icon(Icons.add),
                      tooltip: 'Add structured block',
                    ),
                    IconButton(
                      onPressed: allows(doc, 'undo') && e.canChange
                          ? () => e.operation([], path: '${e.base}undo/')
                          : null,
                      icon: const Icon(Icons.undo),
                      tooltip: 'Undo persisted server history',
                    ),
                    IconButton(
                      onPressed: allows(doc, 'redo') && e.canChange
                          ? () => e.operation([], path: '${e.base}redo/')
                          : null,
                      icon: const Icon(Icons.redo),
                      tooltip: 'Redo persisted server history',
                    ),
                  ],
                ),
              ),
              if (showFind)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  child: TextField(
                    controller: find,
                    focusNode: findFocus,
                    decoration: const InputDecoration(
                      hintText: 'Find in loaded blocks',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (v) => setState(() => search = v.toLowerCase()),
                  ),
                ),
              if (selected.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('${selected.length} selected'),
                      TextButton(
                        onPressed: e.canChange
                            ? () async {
                                final speaker = await pickSpeaker(context, e);
                                if (speaker != null) {
                                  await e.operation([
                                    {
                                      'type': 'bulk_assign_speaker',
                                      'block_ids': selected.toList(),
                                      'working_speaker_id': speaker == 'none'
                                          ? null
                                          : speaker,
                                    },
                                  ]);
                                }
                              }
                            : null,
                        child: const Text('Assign speaker'),
                      ),
                      TextButton(
                        onPressed: () => setState(selected.clear),
                        child: const Text('Clear selection'),
                      ),
                    ],
                  ),
                ),
              if (linkedBlock != null)
                TextButton.icon(
                  onPressed: () => setState(() => linkedBlock = null),
                  icon: const Icon(Icons.article_outlined, size: 16),
                  label: const Text(
                    'Focused block · show entire loaded document',
                  ),
                ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 900),
                          child: ListView.builder(
                            key: PageStorageKey(
                              'editor:${widget.id}:${e.epoch}',
                            ),
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: const EdgeInsets.fromLTRB(8, 16, 8, 80),
                            itemCount: shownBlocks.length + 1,
                            itemBuilder: (context, i) {
                              if (i == shownBlocks.length) {
                                return Column(
                                  children: [
                                    Text(
                                      '${e.blocks.length} of ${e.count} blocks',
                                    ),
                                    if (e.next != null)
                                      TextButton(
                                        onPressed: e.loading
                                            ? null
                                            : () => e.load(append: true),
                                        child: const Text(
                                          'Load next document page',
                                        ),
                                      ),
                                  ],
                                );
                              }
                              final block = {
                                ...shownBlocks[i],
                                if (e.drafts.containsKey(shownBlocks[i]['id']))
                                  'verification_status': 'unverified',
                              };
                              final id = block['id'] as String;
                              if (!e
                                      .textFor(block)
                                      .toLowerCase()
                                      .contains(search) &&
                                  !id.contains(search)) {
                                return const SizedBox.shrink();
                              }
                              return _EditableParagraph(
                                key: ValueKey('$id:${e.epoch}'),
                                anchorKey: visibleKeys.putIfAbsent(
                                  id,
                                  GlobalKey.new,
                                ),
                                block: block,
                                text: e.textFor(block),
                                speaker: e.speakers
                                    .where(
                                      (s) =>
                                          s['id'] == block['working_speaker'],
                                    )
                                    .firstOrNull,
                                editable: e.editable,
                                active: active,
                                selected: selected.contains(id),
                                onSelect: () => setState(() {
                                  if (selected.contains(id)) {
                                    selected.remove(id);
                                  } else if (selected.length < 200) {
                                    selected.add(id);
                                  }
                                }),
                                onChanged: (text) => e.editText(id, text),
                                onCaret: (offset, focused) {
                                  if (focused) {
                                    focusedId = id;
                                    caretBlockId = id;
                                    caret = offset;
                                  } else if (focusedId == id) {
                                    focusedId = null;
                                  }
                                },
                                onAction: (kind) => action(block, kind),
                                onSeek: () => seek(block),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                    if (wide && panel.isNotEmpty)
                      SizedBox(
                        width: 340,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                color: Theme.of(context)
                                    .colorScheme
                                    .outlineVariant,
                              ),
                            ),
                          ),
                          child: tools(panel),
                        ),
                      ),
                  ],
                ),
              ),
              if (MediaQuery.viewInsetsOf(context).bottom == 0) ...[
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: () => chooseAudioInterval(
                        context,
                        e.op,
                        audio!,
                        doc['recording'] as String,
                      ),
                      icon: const Icon(Icons.headphones, size: 16),
                      label: const Text('Audio interval'),
                    ),
                    IconButton(
                      onPressed: () => adjacent(-1),
                      icon: const Icon(Icons.skip_previous),
                      tooltip: 'Previous timed block',
                    ),
                    IconButton(
                      onPressed: () => adjacent(1),
                      icon: const Icon(Icons.skip_next),
                      tooltip: 'Next timed block',
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () => setState(() => follow = !follow),
                      isSelected: follow,
                      icon: const Icon(Icons.my_location),
                      tooltip: 'Follow playback for visible blocks',
                    ),
                  ],
                ),
                StudioAudioPlayer(
                  controller: audio!,
                  recording: doc['recording'] as String,
                  compact: true,
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  void adjacent(int direction) {
    final timed = editor!.blocks
        .where((b) => b['start_offset_ms'] != null)
        .toList();
    final index = timed.indexWhere((b) => b['id'] == active.value);
    final target = (index + direction).clamp(
      0,
      (timed.length - 1).clamp(0, timed.length),
    );
    if (timed.isNotEmpty) {
      seek(timed[target]);
      jumpTo(timed[target]['id'] as String);
    }
  }
}

class _EditableParagraph extends StatefulWidget {
  const _EditableParagraph({
    super.key,
    required this.anchorKey,
    required this.block,
    required this.text,
    this.speaker,
    required this.editable,
    required this.active,
    required this.selected,
    required this.onSelect,
    required this.onChanged,
    required this.onCaret,
    required this.onAction,
    required this.onSeek,
  });
  final GlobalKey anchorKey;
  final Json block;
  final Json? speaker;
  final String text;
  final bool editable, selected;
  final ValueNotifier<String?> active;
  final VoidCallback onSelect, onSeek;
  final ValueChanged<String> onChanged, onAction;
  final void Function(int, bool) onCaret;
  @override
  State<_EditableParagraph> createState() => _EditableParagraphState();
}

class _EditableParagraphState extends State<_EditableParagraph> {
  late final text = TextEditingController(text: widget.text);
  final focus = FocusNode();
  @override
  void initState() {
    super.initState();
    text.addListener(caret);
    focus.addListener(caret);
  }

  void caret() => widget.onCaret(text.selection.extentOffset, focus.hasFocus);
  @override
  void didUpdateWidget(covariant _EditableParagraph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != text.text) {
      final offset = text.selection.extentOffset.clamp(0, widget.text.length);
      text.value = TextEditingValue(
        text: widget.text,
        selection: TextSelection.collapsed(offset: offset),
      );
    }
  }

  @override
  void dispose() {
    text.removeListener(caret);
    focus.removeListener(caret);
    text.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: widget.active,
    builder: (context, active, _) {
      final block = widget.block, type = block['block_type'];
      return Container(
        key: widget.anchorKey,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        decoration: BoxDecoration(
          color: active == block['id']
              ? Theme.of(context).colorScheme.primary.withValues(alpha: .07)
              : null,
          border: Border(
            left: BorderSide(
              color: widget.selected
                  ? Theme.of(context).colorScheme.secondary
                  : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: widget.onSelect,
                  tooltip: 'Select block for bulk actions',
                  icon: Icon(
                    widget.selected
                        ? Icons.check_box_outlined
                        : Icons.check_box_outline_blank,
                    size: 18,
                  ),
                ),
                Expanded(
                  child: Text(
                    type == 'speech'
                        ? titleOf(
                            widget.speaker ?? {'title': 'Unidentified speaker'},
                          )
                        : type == 'editorial_note'
                        ? 'Internal editorial note'
                        : label(type),
                    style: Theme.of(context).textTheme.labelLarge,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (block['verification_status'] == 'human_verified')
                  const Tooltip(
                    message: 'Human verified',
                    child: Icon(Icons.verified_outlined, size: 16),
                  ),
                if (block['start_offset_ms'] != null)
                  TextButton(
                    onPressed: widget.onSeek,
                    child: Text(timeLabel(block['start_offset_ms'] as int?)),
                  ),
                PopupMenuButton<String>(
                  tooltip: 'Block actions',
                  onSelected: widget.onAction,
                  itemBuilder: (_) => [
                    for (final a in [
                      if (widget.editable) ...[
                        'structure',
                        'verify',
                        'speaker',
                        'timing',
                        'split',
                        'merge',
                        'insert',
                        'up',
                        'down',
                        'issue',
                        'delete',
                      ],
                      'source',
                    ])
                      PopupMenuItem(
                        value: a,
                        child: Text(switch (a) {
                          'verify' =>
                            block['verification_status'] == 'human_verified'
                                ? 'Remove verification'
                                : 'Verify after checking',
                          'up' => 'Move up',
                          'down' => 'Move down',
                          'source' => 'Original word evidence',
                          _ => label(a),
                        }),
                      ),
                  ],
                ),
              ],
            ),
            TextField(
              controller: text,
              focusNode: focus,
              readOnly: !widget.editable || type == 'procedural_event',
              minLines: 1,
              maxLines: null,
              onChanged: widget.onChanged,
              style: TextStyle(
                fontFamily: 'SourceSerif4',
                fontSize: type == 'heading' ? 23 : 19,
                height: 1.65,
                fontWeight: type == 'heading' ? FontWeight.w600 : null,
                fontStyle: ['editorial_note', 'procedural_event'].contains(type)
                    ? FontStyle.italic
                    : null,
              ),
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 8,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: 'Write this part of the record…',
              ),
            ),
            if (type == 'editorial_note')
              const Text(
                'Private working note · excluded from publishable documents',
                style: TextStyle(fontSize: 11),
              ),
            if (block['word_alignment_status'] == 'stale')
              const Text(
                'Edited text · original word timings are source evidence only',
                style: TextStyle(fontSize: 11),
              ),
          ],
        ),
      );
    },
  );
}

Future<String?> pickSpeaker(BuildContext context, EditorialController e) async {
  final value = await editorialForm(
    context,
    op: e.op,
    title: 'Attribute speech',
    description: 'Anonymous audio labels do not establish identity. Confirm identities in the Speakers panel.',
    fields: [
      EditorialField(
        'speaker',
        'Working speaker',
        value: 'none',
        choices: {
          'none': 'Leave unidentified',
          for (final s in e.speakers)
            s['id'] as String:
                '${titleOf(s)} · ${label(s['identification_status'])}',
        },
      ),
    ],
    submit: (v) async => v,
  );
  return value?['speaker'] as String?;
}

Future<void> insertBlock(
  BuildContext context,
  EditorialController e, {
  String? after,
}) async {
  final type = await editorialForm(
    context,
    op: e.op,
    title: 'Add to the document',
    fields: const [
      EditorialField(
        'type',
        'Block type',
        value: 'speech',
        choices: {
          'speech': 'Speech',
          'heading': 'Heading',
          'procedural_event': 'Confirmed procedural annotation',
          'editorial_note': 'Internal editorial note',
        },
      ),
    ],
    submit: (v) async => v,
  );
  if (type == null || !context.mounted) return;
  final kind = type['type'];
  final value = await editorialForm(
    context,
    op: e.op,
    title: 'Add ${label(kind)}',
    description: kind == 'procedural_event'
        ? 'Confirm the observed event. Use an internal note for an unconfirmed observation.'
        : 'New blocks have no fabricated audio timing.',
    fields: [
      const EditorialField('text', 'Text', lines: 4),
      if (kind == 'heading') ...[
        const EditorialField(
          'heading_level',
          'Heading level (1–6)',
          value: 1,
          integer: true,
        ),
        EditorialField(
          'heading_category',
          'Heading category',
          value: 'custom',
          choices: {
            for (final c in [
              'prayers',
              'communication_from_chair',
              'petitions',
              'papers',
              'notices_of_motion',
              'questions',
              'statements',
              'motions',
              'bills',
              'committee_business',
              'adjournment',
              'custom',
            ])
              c: label(c),
          },
        ),
      ],
      if (kind == 'procedural_event')
        EditorialField(
          'procedural_event_type',
          'Confirmed event',
          value: 'custom',
          choices: {
            for (final c in [
              'applause',
              'laughter',
              'interruption',
              'inaudible',
              'overlapping_speech',
              'language_change',
              'question_proposed',
              'question_put',
              'question_agreed',
              'question_negatived',
              'division',
              'suspension',
              'resumption',
              'adjournment',
              'custom',
            ])
              c: label(c),
          },
        ),
    ],
    submit: (v) async => v,
    action: kind == 'procedural_event'
        ? 'Confirm event & insert'
        : 'Insert block',
  );
  if (value != null) {
    await e.operation([
      {
        'type': 'insert_block',
        'block_id': const Uuid().v4(),
        'after_block_id': ?after,
        'block': {
          'block_type': kind,
          ...value,
          if (kind == 'procedural_event') 'event_confirmed': true,
        },
      },
    ]);
  }
}

Future<void> reconcileDialog(
  BuildContext context,
  EditorialController e,
) async {
  if (!e.conflictLoaded) await e.inspectConflict();
  if (!context.mounted) return;
  final choices = <String, bool>{};
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: Text('Reconcile with revision ${e.revision}'),
        content: SizedBox(
          width: 740,
          height: 500,
          child: ListView(
            children: [
              const Text(
                'Choose separately for each local text change. Structural operations are not reapplied automatically. Reapplication becomes a new, explicit operation against the retrieved revision.',
              ),
              if (!e.editable)
                const Text(
                  'The working document is now read-only. Retain your local text in this session or explicitly choose the server version. Reapplication requires an eligible correction revision.',
                ),
              for (final entry in e.drafts.entries) ...[
                const Divider(),
                Text(
                  'Block ${entry.key}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SectionEyebrow('Before your edit'),
                SelectableText(e.originals[entry.key] ?? ''),
                const SectionEyebrow('Current server text'),
                SelectableText(
                  e.serverBlocks
                              .where((b) => b['id'] == entry.key)
                              .firstOrNull?['text']
                          as String? ??
                      '[Deleted on server]',
                ),
                const SectionEyebrow('Your local text'),
                SelectableText(entry.value),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Use server'),
                      selected: choices[entry.key] == false,
                      onSelected: (_) =>
                          update(() => choices[entry.key] = false),
                    ),
                    if (e.editable &&
                        e.serverBlocks.any((b) => b['id'] == entry.key))
                      ChoiceChip(
                        label: const Text('Explicitly reapply my text'),
                        selected: choices[entry.key] == true,
                        onSelected: (_) =>
                            update(() => choices[entry.key] = true),
                      ),
                  ],
                ),
              ],
              if (e.drafts.isEmpty)
                const Text(
                  'No local text changes. Dismiss the failed structural action and load this server revision before entering it again.',
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Keep unresolved'),
          ),
          FilledButton(
            onPressed: !e.conflictLoaded
                ? null
                : () async {
                    if (!e.reconcile(choices)) return;
                    Navigator.pop(context);
                    await e.flush();
                  },
            child: const Text('Apply these decisions'),
          ),
        ],
      ),
    ),
  );
}
