import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets/studio_widgets.dart';
import '../operations/domain.dart';
import '../operations/forms.dart';
import '../operations/operations.dart';
import '../operations/widgets.dart';
import '../recordings/recordings_screens.dart';
import '../editorial/editorial_controller.dart';
import '../editorial/compilation_screens.dart';

class ProceedingsScreen extends ConsumerStatefulWidget {
  const ProceedingsScreen({super.key, this.mode = 'proceedings'});
  final String mode;
  @override
  ConsumerState<ProceedingsScreen> createState() => _ProceedingsScreenState();
}

class _ProceedingsScreenState extends ConsumerState<ProceedingsScreen> {
  final search = TextEditingController();
  Timer? debounce;
  Json filters = {};
  String? selected;
  int version = 0;
  String workSort = 'due';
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
    final myWork = widget.mode == 'my-work';
    final choose = widget.mode != 'proceedings' && !myWork;
    Widget listing() => Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              pageHeading(
                context,
                myWork
                    ? 'My work'
                    : choose
                    ? 'Choose a proceeding'
                    : 'Proceedings',
                description: myWork
                    ? 'Assignments, intervals and reporting responsibilities. Filters apply to loaded assignments.'
                    : choose
                    ? 'Recordings and transcription are organized by parliamentary proceeding.'
                    : null,
                actions: [
                  if (myWork &&
                      op.access().has('editorial.view_workingtranscript'))
                    TextButton.icon(
                      onPressed: () => context.go('/editorial'),
                      icon: const Icon(Icons.edit_note, size: 18),
                      label: const Text('Resume editorial work'),
                    ),
                  if (!myWork &&
                      !choose &&
                      op.access().can('create_proceeding'))
                    FilledButton.icon(
                      onPressed: () async {
                        final result = await editRecord(
                          context,
                          op,
                          title: 'Create proceeding',
                          schema: 'ProceedingInputRequest',
                          path: 'proceedings/',
                          creationKey: 'proceeding:new',
                        );
                        if (result != null && context.mounted) {
                          context.go('/proceedings/${result['id']}');
                        }
                      },
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('New proceeding'),
                    ),
                ],
              ),
              StudioSearchField(
                controller: search,
                hint: myWork
                    ? 'Filter loaded assignments'
                    : 'Search proceedings',
                onChanged: (_) {
                  debounce?.cancel();
                  debounce = Timer(const Duration(milliseconds: 350), () {
                    if (mounted) setState(() => version++);
                  });
                },
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final state
                      in (myWork
                          ? [
                              '',
                              'assigned',
                              'in_progress',
                              'completed',
                              'cancelled',
                            ]
                          : [
                              '',
                              'draft',
                              'in_progress',
                              'concluded',
                              'cancelled',
                            ]))
                    ChoiceChip(
                      label: Text(
                        state.isEmpty ? 'All statuses' : label(state),
                      ),
                      selected: (filters['status'] ?? '') == state,
                      onSelected: (_) => setState(() {
                        filters['status'] = state;
                        if (!myWork) version++;
                      }),
                    ),
                  if (myWork)
                    DropdownButton<String>(
                      value: workSort,
                      items: const [
                        DropdownMenuItem(value: 'due', child: Text('Due date')),
                        DropdownMenuItem(
                          value: 'status',
                          child: Text('Status'),
                        ),
                        DropdownMenuItem(
                          value: 'recent',
                          child: Text('Recently assigned'),
                        ),
                      ],
                      onChanged: (value) => setState(() => workSort = value!),
                    ),
                  if (!myWork)
                    TextButton.icon(
                      onPressed: () async {
                        final values = await showDialog<Json>(
                          context: context,
                          builder: (context) =>
                              _FiltersDialog(op: op, initial: filters),
                        );
                        if (values != null && mounted) {
                          setState(() {
                            filters = values;
                            version++;
                          });
                        }
                      },
                      icon: const Icon(Icons.tune, size: 18),
                      label: const Text('Filters'),
                    ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: ResourcePane(
            key: ValueKey('${widget.mode}:$version'),
            path: myWork ? 'proceedings/my-assignments/' : 'proceedings/',
            list: true,
            query: myWork
                ? {}
                : {
                    for (final entry in filters.entries)
                      if (entry.value != '' && entry.value != null)
                        entry.key: entry.value,
                    if (search.text.trim().isNotEmpty)
                      'search': search.text.trim(),
                  },
            builder: (context, c) {
              final rows = myWork
                  ? c.items
                        .where(
                          (a) =>
                              ((filters['status'] ?? '') == '' ||
                                  a['status'] == filters['status']) &&
                              '${titleOf(object(a['proceeding']))} ${a['status']} ${a['instructions']}'
                                  .toLowerCase()
                                  .contains(search.text.toLowerCase()),
                        )
                        .toList()
                  : c.items;
              if (myWork) {
                rows.sort((a, b) {
                  final key = workSort == 'due'
                      ? 'due_at'
                      : workSort == 'status'
                      ? 'status'
                      : 'created_at';
                  final result = (a[key]?.toString() ?? '9999').compareTo(
                    b[key]?.toString() ?? '9999',
                  );
                  return workSort == 'recent' ? -result : result;
                });
              }
              return pageBody([
                if (rows.isEmpty && !c.loading)
                  const StudioEmptyState(
                    icon: Icons.account_balance_outlined,
                    title: 'No matching work to show',
                    description: 'Change your filters or refresh to check current access.',
                  ),
                for (final row in rows)
                  RecordRow(
                    myWork
                        ? {
                            ...object(row['proceeding']),
                            'status': row['status'],
                          }
                        : row,
                    subtitle: myWork
                        ? '${label(row['scope'])} · ${label(row['status'])}${row['scope'] == 'segment' ? ' · ${timeLabel(row['start_offset_ms'] as int?)}–${timeLabel(row['end_offset_ms'] as int?)}' : ''}${row['due_at'] != null ? ' · Due ${dateLabel(row['due_at'])}' : ''}'
                        : null,
                    actions: [
                      if (myWork &&
                          op.access().has('editorial.view_workingtranscript'))
                        TextButton(
                          onPressed: () => context.go(
                            '/editorial?assignment=${row['id']}&proceeding=${object(row['proceeding'])['id']}',
                          ),
                          child: const Text('Editorial contributions'),
                        ),
                    ],
                    onTap: () {
                      final id = myWork
                          ? object(row['proceeding'])['id']
                          : row['id'];
                      if (MediaQuery.sizeOf(context).width >= 1250 &&
                          !myWork &&
                          !choose) {
                        setState(() => selected = id as String);
                      } else {
                        context.go(
                          '/proceedings/$id${choose ? '?tab=recordings' : ''}',
                        );
                      }
                    },
                  ),
                pageMore(c),
              ]);
            },
          ),
        ),
      ],
    );
    if (MediaQuery.sizeOf(context).width >= 1250 && !myWork && !choose) {
      return Row(
        children: [
          SizedBox(width: 400, child: listing()),
          const VerticalDivider(width: 1),
          Expanded(
            child: selected == null
                ? const Center(
                    child: Text('Select a proceeding to open its workspace.'),
                  )
                : ProceedingDetailScreen(
                    key: ValueKey(selected),
                    id: selected!,
                  ),
          ),
        ],
      );
    }
    return listing();
  }
}

class _FiltersDialog extends StatefulWidget {
  const _FiltersDialog({required this.op, required this.initial});
  final Operations op;
  final Json initial;
  @override
  State<_FiltersDialog> createState() => _FiltersDialogState();
}

class _FiltersDialogState extends State<_FiltersDialog> {
  late Json filters = Map.from(widget.initial);
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Filter proceedings'),
    content: SizedBox(
      width: 430,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: filters['proceeding_type'] as String?,
              decoration: const InputDecoration(labelText: 'Type'),
              items: [
                for (final type in [
                  'house_sitting',
                  'committee_meeting',
                  'joint_sitting',
                  'state_opening',
                  'other',
                ])
                  DropdownMenuItem(value: type, child: Text(label(type))),
              ],
              onChanged: (v) => filters['proceeding_type'] = v,
            ),
            const SizedBox(height: 16),
            for (final entry in {
              'house': 'houses',
              'parliamentary_term': 'terms',
              'committee': 'committees',
            }.entries)
              ListTile(
                title: Text(label(entry.key)),
                subtitle: Text(
                  filters['${entry.key}_label']?.toString() ?? 'Any',
                ),
                trailing: const Icon(Icons.search),
                onTap: () async {
                  final result = await showDialog<Json>(
                    context: context,
                    builder: (context) =>
                        ReferencePicker(op: widget.op, kind: entry.value),
                  );
                  if (result != null && mounted) {
                    setState(() {
                      filters[entry.key] = result['id'];
                      filters['${entry.key}_label'] = titleOf(result);
                    });
                  }
                },
              ),
            for (final key in ['date_from', 'date_to'])
              ListTile(
                title: Text(label(key)),
                subtitle: Text(filters[key]?.toString() ?? 'Any date'),
                trailing: const Icon(Icons.calendar_today_outlined),
                onTap: () async {
                  final date = await showDatePicker(
                    context: context,
                    firstDate: DateTime(1900),
                    lastDate: DateTime(2200),
                    initialDate: DateTime.now(),
                  );
                  if (date != null && mounted) {
                    setState(
                      () => filters[key] = date.toIso8601String().substring(
                        0,
                        10,
                      ),
                    );
                  }
                },
              ),
            SwitchListTile(
              title: const Text('Assigned to me'),
              value: filters['assigned_to_me'] == true,
              onChanged: (v) =>
                  setState(() => filters['assigned_to_me'] = v ? true : null),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, <String, dynamic>{}),
        child: const Text('Reset'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, {
          for (final e in filters.entries)
            if (!e.key.endsWith('_label')) e.key: e.value,
        }),
        child: const Text('Apply'),
      ),
    ],
  );
}

class ProceedingDetailScreen extends ConsumerStatefulWidget {
  const ProceedingDetailScreen({
    super.key,
    required this.id,
    this.initialTab = 'overview',
  });
  final String id, initialTab;
  @override
  ConsumerState<ProceedingDetailScreen> createState() =>
      _ProceedingDetailScreenState();
}

class _ProceedingDetailScreenState
    extends ConsumerState<ProceedingDetailScreen> {
  late String tab = widget.initialTab;
  int revision = 0;
  @override
  Widget build(BuildContext context) {
    final op = ref.watch(operationsProvider);
    if (op == null) return const SizedBox.shrink();
    final base = 'proceedings/${widget.id}/';
    return ResourcePane(
      key: ValueKey('${widget.id}:$revision'),
      path: base,
      builder: (context, c) {
        final data = c.detail;
        if (data == null) return pageBody([]);
        final permissions = op.access();
        final tabs = <String>[
          'overview',
          if (permissions.has('proceedings.view_participant')) 'participants',
          if (permissions.has('proceedings.view_agendaitem')) 'agenda',
          if (permissions.has('proceedings.view_reporterassignment'))
            'assignments',
          if (allows(data, 'manage_access') &&
              permissions.has('proceedings.view_proceedingaccess'))
            'access',
          if (permissions.has('recordings.view_recording')) 'recordings',
          'activity',
        ];
        if (!tabs.contains(tab)) tab = 'overview';
        Future<void> edit() async {
          await editRecord(
            context,
            op,
            title: 'Edit proceeding',
            schema: 'PatchedProceedingUpdateRequest',
            path: base,
            initial: data,
            method: 'PATCH',
            parentPath: base,
            parentAction: 'update',
            fields: [
              'title',
              if (data['status'] == 'draft') ...[
                'proceeding_type',
                'parliamentary_term',
                'committee',
                'committee_name',
                'sitting_date',
                'sitting_number',
                'sitting_period',
                'houses',
              ],
              'venue',
              'scheduled_start',
              'language_mode',
              'notes',
              if (allows(data, 'change_classification')) 'classification',
            ],
          );
          if (mounted) setState(() => revision++);
        }

        final heading = pageHeading(
          context,
          titleOf(data),
          description:
              '${label(data['proceeding_type'])} · ${dateLabel(data['sitting_date'])} · ${label(data['status'])} · ${label(data['classification'])}',
          actions: [
            if (permissions.has('editorial.view_workingtranscript'))
              TextButton.icon(
                onPressed: () =>
                    context.go('/editorial?proceeding=${widget.id}'),
                icon: const Icon(Icons.edit_note, size: 18),
                label: const Text('Editorial workspace'),
              ),
            if (permissions.has('editorial.view_compiledreport'))
              TextButton(
                onPressed: () => context.go(
                  '/editorial?proceeding=${widget.id}&tab=compilation',
                ),
                child: const Text('Compile & approve'),
              ),
            if (allows(data, 'update'))
              OutlinedButton.icon(
                onPressed: edit,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Edit details'),
              ),
            for (final action in ['start', 'conclude', 'cancel'])
              if (allows(data, action))
                OutlinedButton(
                  onPressed: () async {
                    if (action == 'cancel') {
                      await performAction(
                        context,
                        op,
                        '$base$action/',
                        title: 'Cancel proceeding?',
                        message:
                            'This prevents new reporting work and processing.',
                        onSuccess: () => setState(() => revision++),
                      );
                    } else {
                      await editRecord(
                        context,
                        op,
                        title: '${label(action)} proceeding',
                        schema: 'TransitionInputRequest',
                        path: '$base$action/',
                        parentPath: base,
                        parentAction: action,
                      );
                      if (mounted) setState(() => revision++);
                    }
                  },
                  child: Text(label(action)),
                ),
          ],
        );
        Widget content;
        if (tab == 'overview') {
          content = pageBody([
            DetailFacts(data, [
              'sitting_number',
              'venue',
              'scheduled_start',
              'actual_start',
              'actual_end',
              'parliamentary_term',
              'houses',
              'sessions',
              'committee',
              'committee_name',
              'language_mode',
              'notes',
              'metadata_completeness',
            ]),
            const SizedBox(height: 20),
            const SectionEyebrow('My assignments'),
            for (final assignment in objects(data['current_user_assignments']))
              RecordRow(
                {'title': label(assignment['scope']), ...assignment},
                subtitle:
                    '${timeLabel(assignment['start_offset_ms'] as int?)} – ${timeLabel(assignment['end_offset_ms'] as int?)} · ${label(assignment['status'])}',
                actions: [
                  for (final action
                      in (assignment['permitted_actions'] as List? ?? []))
                    TextButton(
                      onPressed: () async {
                        if (action == 'complete' &&
                            op.access().has('editorial.view_submission')) {
                          await completeEditorialAssignment(
                            context,
                            ref.read(editorialSessionProvider)!,
                            widget.id,
                            assignment['id'] as String,
                          );
                          if (mounted) setState(() => revision++);
                          return;
                        }
                        await performAction(
                          context,
                          op,
                          '${base}assignments/${assignment['id']}/$action/',
                          title: '${label(action)} assignment?',
                          onSuccess: () => setState(() => revision++),
                        );
                      },
                      child: Text(label(action)),
                    ),
                ],
              ),
          ]);
        } else if (tab == 'recordings') {
          content = RecordingListScreen(proceeding: widget.id);
        } else if (tab == 'activity') {
          content = ResourcePane(
            path: 'activity/',
            list: true,
            builder: (context, a) => pageBody([
              const Text(
                'Activity for this proceeding, filtered from each loaded activity page.',
              ),
              for (final item in a.items.where(
                (i) => i['proceeding'] == widget.id,
              ))
                RecordRow(
                  {'title': label(item['event']), ...item},
                  subtitle:
                      '${label(item['status'])} · ${dateLabel(item['occurred_at'])}',
                  onTap: () => openResource(context, item),
                ),
              pageMore(a),
            ]),
          );
        } else {
          final schema = {
            'participants': 'ParticipantInputRequest',
            'agenda': 'AgendaInputRequest',
            'assignments': 'AssignmentInputRequest',
          }[tab];
          final canManage = tab == 'assignments'
              ? allows(data, 'assign_reporters')
              : data['status'] == 'draft' && allows(data, 'update');
          final canAdd = tab == 'participants'
              ? data['status'] == 'draft' &&
                    allows(data, 'update') &&
                    permissions.has('proceedings.add_participant')
              : tab == 'agenda'
              ? data['status'] == 'draft' &&
                    allows(data, 'update') &&
                    permissions.has('proceedings.add_agendaitem')
              : tab == 'assignments'
              ? allows(data, 'assign_reporters') &&
                    permissions.has('proceedings.add_reporterassignment')
              : allows(data, 'manage_access');
          content = Column(
            children: [
              if (canAdd)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () async {
                      if (tab == 'access') {
                        final account = await showDialog<Json>(
                          context: context,
                          builder: (_) => ReferencePicker(
                            op: op,
                            kind: 'accounts',
                            path: '${base}eligible-accounts/',
                            query: const {'purpose': 'access'},
                          ),
                        );
                        if (account != null && context.mounted) {
                          await performAction(
                            context,
                            op,
                            '${base}access/',
                            body: {'user': account['id']},
                            title: 'Grant access to this proceeding?',
                          );
                        }
                      } else {
                        await editRecord(
                          context,
                          op,
                          title: 'Add ${label(tab)}',
                          schema: schema!,
                          path: '$base$tab/',
                          parentPath: base,
                          parentAction: tab == 'assignments'
                              ? 'assign_reporters'
                              : 'update',
                        );
                      }
                      if (mounted) setState(() => revision++);
                    },
                    icon: const Icon(Icons.add, size: 18),
                    label: Text('Add ${label(tab)}'),
                  ),
                ),
              Expanded(
                child: ResourcePane(
                  path: '$base$tab/',
                  list: true,
                  builder: (context, rows) => pageBody([
                    if (rows.items.isEmpty && !rows.loading)
                      const Text('No entries.'),
                    for (final item in rows.items)
                      RecordRow(
                        item,
                        subtitle: tab == 'assignments'
                            ? '${item['reporter']} · ${label(item['scope'])} · ${label(item['status'])}'
                            : tab == 'access'
                            ? '${item['user']} · ${item['is_active'] == true ? 'Active' : 'Revoked'}'
                            : valueLabel(
                                item[tab == 'agenda'
                                    ? 'description'
                                    : 'designation'],
                              ),
                        actions: [
                          if (tab == 'assignments' &&
                              [
                                'assigned',
                                'in_progress',
                              ].contains(item['status']) &&
                              allows(data, 'assign_reporters') &&
                              permissions.has(
                                'proceedings.change_reporterassignment',
                              ))
                            TextButton(
                              onPressed: () => performAction(
                                context,
                                op,
                                '$base$tab/${item['id']}/cancel/',
                                title: 'Cancel this reporter assignment?',
                                onSuccess: () => setState(() => revision++),
                              ),
                              child: const Text('Cancel assignment'),
                            ),
                          if (schema != null &&
                              canManage &&
                              permissions.has(
                                'proceedings.change_${tab == 'participants'
                                    ? 'participant'
                                    : tab == 'agenda'
                                    ? 'agendaitem'
                                    : 'reporterassignment'}',
                              ))
                            TextButton(
                              onPressed: () async {
                                await editRecord(
                                  context,
                                  op,
                                  title: 'Edit ${label(tab)}',
                                  schema: tab == 'assignments'
                                      ? 'PatchedAssignmentUpdateRequest'
                                      : tab == 'participants'
                                      ? 'PatchedParticipantInputRequest'
                                      : 'PatchedAgendaInputRequest',
                                  path: '$base$tab/${item['id']}/',
                                  method: 'PATCH',
                                  initial: item,
                                  parentPath: base,
                                  parentAction: tab == 'assignments'
                                      ? 'assign_reporters'
                                      : 'update',
                                );
                                if (mounted) setState(() => revision++);
                              },
                              child: const Text('Edit'),
                            ),
                          if (['participants', 'agenda'].contains(tab) &&
                              canManage &&
                              permissions.has(
                                'proceedings.delete_${tab == 'participants' ? 'participant' : 'agendaitem'}',
                              ))
                            TextButton(
                              onPressed: () => performAction(
                                context,
                                op,
                                '$base$tab/${item['id']}/',
                                method: 'DELETE',
                                title: 'Remove this entry?',
                                onSuccess: () => setState(() => revision++),
                              ),
                              child: const Text('Remove'),
                            ),
                          if (tab == 'access' &&
                              item['is_active'] == true &&
                              allows(data, 'manage_access'))
                            TextButton(
                              onPressed: () => performAction(
                                context,
                                op,
                                '${base}access/${item['id']}/revoke/',
                                title: 'Revoke access?',
                                onSuccess: () => setState(() => revision++),
                              ),
                              child: const Text('Revoke access'),
                            ),
                        ],
                      ),
                    pageMore(rows),
                  ]),
                ),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              child: heading,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Wrap(
                spacing: 6,
                children: [
                  for (final item in tabs)
                    ChoiceChip(
                      label: Text(label(item)),
                      selected: tab == item,
                      onSelected: (_) => setState(() => tab = item),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: KeyedSubtree(key: ValueKey('$base$tab'), child: content),
            ),
          ],
        );
      },
    );
  }
}
