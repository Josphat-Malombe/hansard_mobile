import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/errors/api_failure.dart';
import '../../core/widgets/studio_widgets.dart';
import 'domain.dart';
import 'operations.dart';
import 'widgets.dart';

Future<Json> loadContracts() async => object(
  jsonDecode(await rootBundle.loadString('assets/contracts/stage2.json')),
);
Future<Json?> editRecord(
  BuildContext context,
  Operations op, {
  required String title,
  required String schema,
  required String path,
  Json initial = const {},
  String method = 'POST',
  String? creationKey,
  String? parentPath,
  String? parentAction,
  List<String>? fields,
}) => showDialog<Json>(
  context: context,
  barrierDismissible: false,
  builder: (context) => ContractForm(
    op: op,
    title: title,
    schema: schema,
    path: path,
    initial: initial,
    method: method,
    creationKey: creationKey,
    parentPath: parentPath,
    parentAction: parentAction,
    fields: fields,
  ),
);

class ContractForm extends StatefulWidget {
  const ContractForm({
    super.key,
    required this.op,
    required this.title,
    required this.schema,
    required this.path,
    required this.initial,
    required this.method,
    this.creationKey,
    this.parentPath,
    this.parentAction,
    this.fields,
  });
  final Operations op;
  final String title, schema, path, method;
  final Json initial;
  final String? creationKey, parentPath, parentAction;
  final List<String>? fields;
  @override
  State<ContractForm> createState() => _ContractFormState();
}

class _ContractFormState extends State<ContractForm> {
  final form = GlobalKey<FormState>();
  final values = <String, dynamic>{};
  final controls = <String, TextEditingController>{};
  Json? contracts;
  ApiFailure? failure;
  bool busy = false;
  final houses = <Json>[];
  @override
  void initState() {
    super.initState();
    values.addAll(widget.initial);
    for (final h in objects(widget.initial['houses'])) {
      houses.add({
        'house': h['house'] ?? h['id'],
        'parliamentary_session': h['parliamentary_session'],
      });
    }
    loadContracts().then((value) {
      if (mounted) setState(() => contracts = value);
    });
  }

  @override
  void dispose() {
    for (final c in controls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Json get definition => object(contracts?[widget.schema]);
  Json resolve(Json field) => field.containsKey(r'$ref')
      ? object(contracts?[field[r'$ref'].toString().split('/').last])
      : field;
  TextEditingController control(String name) => controls.putIfAbsent(
    name,
    () => TextEditingController(
      text: values[name] is Map
          ? object(values[name])['id']?.toString()
          : values[name]?.toString() ?? '',
    ),
  );
  String? reference(String name) => switch (name) {
    'parliamentary_term' => 'terms',
    'committee' => 'committees',
    'member_mandate' => 'members',
    'reporter' => 'accounts',
    _ => null,
  };
  Future<void> pick(String name, String kind) async {
    final result = await showDialog<Json>(
      context: context,
      builder: (context) => ReferencePicker(
        op: widget.op,
        kind: kind,
        path: kind == 'accounts'
            ? '${widget.path.split('/').take(2).join('/')}/eligible-accounts/'
            : null,
        query: {
          if (kind == 'accounts') 'purpose': 'reporter',
          if (values['sitting_date'] != null) 'as_of': values['sitting_date'],
          if (values['parliamentary_term'] != null)
            'parliamentary_term': values['parliamentary_term'] is Map
                ? object(values['parliamentary_term'])['id']
                : values['parliamentary_term'],
        },
      ),
    );
    if (result == null || !mounted) return;
    final id = name == 'member_mandate'
        ? object(result['identity'])['id']
        : result['id'];
    if (id == null) return;
    setState(() {
      values[name] = id;
      control(name).text = id.toString();
      values['${name}_label'] = titleOf(result);
    });
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      failure = null;
    });
    try {
      final payload = <String, dynamic>{};
      for (final entry in object(definition['properties']).entries) {
        final name = entry.key;
        if (name == 'client_creation_id' ||
            (widget.fields != null && !widget.fields!.contains(name))) {
          continue;
        }
        final field = resolve(object(entry.value));
        if (name == 'houses') {
          if (houses.isEmpty) {
            throw const ApiFailure('Choose at least one participating House.');
          }
          payload[name] = houses
              .map(
                (h) => {
                  'house': h['house'],
                  if (h['parliamentary_session'] != null)
                    'parliamentary_session': h['parliamentary_session'],
                },
              )
              .toList();
          continue;
        }
        if (field['type'] == 'boolean') {
          if (values.containsKey(name)) payload[name] = values[name];
          continue;
        }
        final text = control(name).text.trim();
        if (text.isEmpty) {
          if (widget.method == 'PATCH' && field['nullable'] == true) {
            payload[name] = null;
          } else if (widget.method == 'PATCH' &&
              field['type'] == 'string' &&
              field['format'] == null) {
            payload[name] = '';
          }
          continue;
        }
        payload[name] = field['type'] == 'integer' ? int.parse(text) : text;
      }
      if (widget.parentPath != null) {
        final fresh = await widget.op.get(widget.parentPath!);
        if (widget.parentAction != null &&
            !allows(fresh, widget.parentAction!)) {
          throw const ApiFailure(
            'Your permissions or the resource state changed. Refresh before continuing.',
          );
        }
      }
      final result = widget.creationKey != null
          ? await widget.op.create(widget.creationKey!, widget.path, payload)
          : await widget.op.mutate(widget.path, payload, method: widget.method);
      if (mounted) Navigator.pop(context, result);
    } on Object catch (error) {
      if (mounted) setState(() => failure = ApiFailure.from(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(String name, Json raw) {
    final spec = resolve(raw);
    final required = (definition['required'] as List? ?? []).contains(name);
    final type = spec['type'];
    final choices = (spec['enum'] as List?)?.where((choice) {
      if (name != 'classification' ||
          choice != 'restricted' ||
          widget.initial['classification'] == 'restricted') {
        return true;
      }
      return widget.op.access().explicitSensitivePermissions.containsAll({
        'access_restricted',
        'manage_restricted_access',
      });
    }).toList();
    if (type == 'boolean') {
      return CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label(name)),
        value: values[name] as bool? ?? spec['default'] as bool? ?? false,
        onChanged: busy ? null : (v) => setState(() => values[name] = v),
      );
    }
    if (name == 'houses') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionEyebrow('Participating Houses and sessions'),
          for (final house in houses)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${house['label'] ?? house['house']}\nSession: ${house['session_label'] ?? house['parliamentary_session'] ?? 'Unresolved'}',
                    ),
                  ),
                  IconButton(
                    tooltip: 'Choose session',
                    onPressed: busy
                        ? null
                        : () async {
                            final session = await showDialog<Json>(
                              context: context,
                              builder: (context) => ReferencePicker(
                                op: widget.op,
                                kind: 'sessions',
                                query: {
                                  'house': house['house'],
                                  if (values['parliamentary_term'] != null)
                                    'parliamentary_term':
                                        values['parliamentary_term'] is Map
                                        ? object(
                                            values['parliamentary_term'],
                                          )['id']
                                        : values['parliamentary_term'],
                                },
                              ),
                            );
                            if (session != null && mounted) {
                              setState(() {
                                house['parliamentary_session'] = session['id'];
                                house['session_label'] = titleOf(session);
                              });
                            }
                          },
                    icon: const Icon(Icons.calendar_month_outlined),
                  ),
                  IconButton(
                    tooltip: 'Remove House',
                    onPressed: busy
                        ? null
                        : () => setState(() => houses.remove(house)),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
            ),
          TextButton.icon(
            onPressed: busy
                ? null
                : () async {
                    final house = await showDialog<Json>(
                      context: context,
                      builder: (context) =>
                          ReferencePicker(op: widget.op, kind: 'houses'),
                    );
                    if (house != null &&
                        mounted &&
                        !houses.any((h) => h['house'] == house['id'])) {
                      setState(
                        () => houses.add({
                          'house': house['id'],
                          'label': titleOf(house),
                        }),
                      );
                    }
                  },
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add House'),
          ),
        ],
      );
    }
    final controller = control(name);
    if (choices != null) {
      return DropdownButtonFormField<String>(
        initialValue: choices.contains(controller.text)
            ? controller.text
            : null,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label(name),
          errorText: failure?.fields[name],
        ),
        items: [
          for (final choice in choices)
            DropdownMenuItem(
              value: choice.toString(),
              child: Text(label(choice)),
            ),
        ],
        onChanged: busy
            ? null
            : (v) {
                controller.text = v ?? '';
                values[name] = v;
              },
        validator: (v) => required && (v == null || v.isEmpty)
            ? 'Choose ${label(name)}.'
            : null,
      );
    }
    final ref = reference(name);
    return TextFormField(
      controller: controller,
      enabled: !busy,
      readOnly: ref != null,
      maxLines: ['notes', 'description', 'instructions'].contains(name) ? 3 : 1,
      keyboardType: type == 'integer'
          ? TextInputType.number
          : TextInputType.text,
      maxLength: spec['maxLength'] as int?,
      onTap: ref == null ? null : () => pick(name, ref),
      decoration: InputDecoration(
        labelText: label(name),
        helperText:
            values['${name}_label']?.toString() ??
            (spec['format'] == 'uuid'
                ? 'UUID from the authorized directory or administrator'
                : spec['format'] == 'date-time'
                ? 'ISO timestamp with timezone, e.g. 2026-11-30T09:00:00+03:00'
                : spec['format'] == 'date'
                ? 'YYYY-MM-DD'
                : null),
        errorText: failure?.fields[name],
        suffixIcon: ref != null
            ? const Icon(Icons.search, size: 18)
            : spec['format'] == 'date'
            ? IconButton(
                tooltip: 'Choose date',
                icon: const Icon(Icons.calendar_today_outlined, size: 18),
                onPressed: () async {
                  final date = await showDatePicker(
                    context: context,
                    firstDate: DateTime(1900),
                    lastDate: DateTime(2200),
                    initialDate:
                        DateTime.tryParse(controller.text) ?? DateTime.now(),
                  );
                  if (date != null) {
                    controller.text = date.toIso8601String().substring(0, 10);
                    values[name] = controller.text;
                  }
                },
              )
            : null,
      ),
      onChanged: (v) => values[name] = v,
      validator: (value) {
        final text = value?.trim() ?? '';
        if (required && text.isEmpty) return 'Enter ${label(name)}.';
        if (text.isNotEmpty &&
            type == 'integer' &&
            (int.tryParse(text) == null ||
                int.parse(text) < (spec['minimum'] as num? ?? 0))) {
          return 'Enter a valid non-negative integer.';
        }
        if (text.isNotEmpty &&
            spec['format'] == 'uuid' &&
            !RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F-]{27}$').hasMatch(text)) {
          return 'Enter a valid UUID.';
        }
        if (text.isNotEmpty &&
            ['date', 'date-time'].contains(spec['format']) &&
            DateTime.tryParse(text) == null) {
          return 'Enter a valid date.';
        }
        return null;
      },
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 560,
        child: contracts == null
            ? const LinearProgressIndicator()
            : SingleChildScrollView(
                child: Form(
                  key: form,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (failure != null) ...[
                        FailureNotice(failure!),
                        const SizedBox(height: 16),
                      ],
                      for (final entry in object(
                        definition['properties'],
                      ).entries)
                        if (entry.key != 'client_creation_id' &&
                            (widget.fields == null ||
                                widget.fields!.contains(entry.key)))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 20),
                            child: field(entry.key, object(entry.value)),
                          ),
                    ],
                  ),
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: busy || contracts == null ? null : save,
          child: Text(busy ? 'Saving…' : 'Save'),
        ),
      ],
    ),
  );
}

class ReferencePicker extends StatefulWidget {
  const ReferencePicker({
    super.key,
    required this.op,
    required this.kind,
    this.query = const {},
    this.path,
  });
  final Operations op;
  final String kind;
  final String? path;
  final Json query;
  @override
  State<ReferencePicker> createState() => _ReferencePickerState();
}

class _ReferencePickerState extends State<ReferencePicker> {
  final search = TextEditingController();
  String term = '';
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Dialog(
    child: SizedBox(
      width: 560,
      height: 600,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Choose ${label(widget.kind)}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          if ([
            'members',
            'committees',
            'glossary',
            'accounts',
          ].contains(widget.kind))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: TextField(
                controller: search,
                decoration: const InputDecoration(
                  labelText: 'Search directory',
                  suffixIcon: Icon(Icons.search),
                ),
                textInputAction: TextInputAction.search,
                onSubmitted: (value) => setState(() => term = value.trim()),
              ),
            ),
          Expanded(
            child: ResourcePane(
              key: ValueKey(term),
              path: widget.path ?? 'parliament/${widget.kind}/',
              query: {
                ...widget.query,
                if (term.isNotEmpty)
                  (widget.kind == 'accounts' ? 'q' : 'search'): term,
              },
              list: true,
              builder: (context, c) => pageBody([
                if (c.items.isEmpty && !c.loading)
                  const Text('No applicable reference entries.'),
                for (final item in c.items)
                  RecordRow(
                    item,
                    onTap: () => Navigator.pop(context, item),
                    subtitle: item['start_date'] != null
                        ? '${dateLabel(item['start_date'])} – ${dateLabel(item['end_date'])}'
                        : null,
                  ),
                pageMore(c),
              ]),
            ),
          ),
        ],
      ),
    ),
  );
}
