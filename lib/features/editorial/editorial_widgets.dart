import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../core/errors/api_failure.dart';
import '../../core/widgets/studio_widgets.dart';
import '../operations/domain.dart';
import '../operations/operations.dart';
import '../operations/widgets.dart';
import 'editorial_controller.dart';

class EditorialField {
  const EditorialField(
    this.name,
    this.label, {
    this.value = '',
    this.required = true,
    this.lines = 1,
    this.choices,
    this.integer = false,
    this.help,
  });
  final String name, label;
  final Object? value;
  final bool required, integer;
  final int lines;
  final Map<String, String>? choices;
  final String? help;
}

/// Shared forms keep operation data in the authorized session on uncertain
/// outcomes. The retry button cannot change either payload or operation UUID.
Future<Json?> editorialForm(
  BuildContext context, {
  required Operations op,
  required String title,
  String? description,
  List<EditorialField> fields = const [],
  required Future<Json> Function(Json) submit,
  String action = 'Continue',
  Widget? preview,
}) => showDialog<Json>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _EditorialForm(
    op: op,
    title: title,
    description: description,
    fields: fields,
    submit: submit,
    action: action,
    preview: preview,
  ),
);

class _EditorialForm extends StatefulWidget {
  const _EditorialForm({
    required this.op,
    required this.title,
    this.description,
    required this.fields,
    required this.submit,
    required this.action,
    this.preview,
  });
  final Operations op;
  final String title, action;
  final String? description;
  final List<EditorialField> fields;
  final Widget? preview;
  final Future<Json> Function(Json) submit;
  @override
  State<_EditorialForm> createState() => _EditorialFormState();
}

class _EditorialFormState extends State<_EditorialForm> {
  final form = GlobalKey<FormState>();
  final Map<String, TextEditingController> controllers = {};
  late Json values = {for (final f in widget.fields) f.name: f.value};
  Json? submitted;
  ApiFailure? failure;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      controllers[f.name] = TextEditingController(
        text: f.value?.toString() ?? '',
      );
    }
    widget.op.cleanup.add(clear);
    widget.op.accessLost.add(clear);
  }

  void clear() {
    for (final c in controllers.values) {
      c.clear();
    }
    values.clear();
    submitted = null;
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    widget.op.cleanup.remove(clear);
    widget.op.accessLost.remove(clear);
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> send() async {
    if (submitted == null && !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      failure = null;
    });
    submitted ??= detached(values);
    try {
      final result = await widget.submit(detached(submitted!));
      if (mounted && !widget.op.closed) Navigator.pop(context, result);
    } on Object catch (error) {
      final value = ApiFailure.from(error);
      if (mounted) {
        setState(() {
          failure = value;
          if ([400, 409, 413].contains(value.status)) submitted = null;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.description != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(widget.description!),
                  ),
                if (failure != null) FailureNotice(failure!),
                if (widget.preview != null)
                  SizedBox(height: 330, child: widget.preview),
                if (submitted != null && !busy)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'The outcome is unconfirmed. Retry sends the exact original request. Pending workflow actions remain available during this session.',
                    ),
                  ),
                for (final f in widget.fields)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: f.choices != null
                        ? DropdownButtonFormField<String>(
                            initialValue: f.value?.toString(),
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: f.label,
                              helperText: f.help,
                            ),
                            items: [
                              for (final e in f.choices!.entries)
                                DropdownMenuItem(
                                  value: e.key,
                                  child: Text(
                                    e.value,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: busy || submitted != null
                                ? null
                                : (v) => values[f.name] = v,
                            validator: (v) =>
                                f.required && (v == null || v.isEmpty)
                                ? 'Choose ${f.label.toLowerCase()}.'
                                : null,
                          )
                        : TextFormField(
                            controller: controllers[f.name],
                            readOnly: busy || submitted != null,
                            minLines: f.lines,
                            maxLines: f.lines > 1 ? f.lines + 4 : 1,
                            keyboardType: f.integer
                                ? TextInputType.number
                                : f.lines > 1
                                ? TextInputType.multiline
                                : TextInputType.text,
                            decoration: InputDecoration(
                              labelText: f.label,
                              helperText: f.help,
                            ),
                            onChanged: (v) => values[f.name] = f.integer
                                ? int.tryParse(v)
                                : v,
                            validator: (v) {
                              if (f.required && (v ?? '').trim().isEmpty) {
                                return 'Enter ${f.label.toLowerCase()}.';
                              }
                              if (f.integer &&
                                  (v ?? '').isNotEmpty &&
                                  (int.tryParse(v!) == null ||
                                      int.parse(v) < 0)) {
                                return 'Enter integer milliseconds, zero or greater.';
                              }
                              return null;
                            },
                          ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: busy || failure?.status == 409 ? null : send,
          child: Text(
            busy
                ? 'Sending…'
                : failure?.status == 409
                ? 'Close & refresh to reconcile'
                : submitted != null
                ? 'Retry identical request'
                : widget.action,
          ),
        ),
      ],
    ),
  );
}

Future<Json?> workflowAction(
  BuildContext context,
  EditorialSession session, {
  required String title,
  required String path,
  required String resourcePath,
  String? permittedAction,
  String counter = 'version',
  String? description,
  List<EditorialField> fields = const [],
  Json extra = const {},
  Future<Json> Function()? loadResource,
}) async {
  final mutation = session.workflow(path);
  final pending = mutation.pending;
  if (pending != null) {
    return editorialForm(
      context,
      op: session.op,
      title: 'Retry $title',
      description:
          'This is the original unconfirmed action. Its resource counter, content and UUID are unchanged.\n${valueLabel(pending.body)}',
      submit: (_) => mutation.send(session.op, path, pending.body),
      action: 'Retry identical request',
    );
  }
  // Fetch before presenting the decision, then pin the counter. A change while
  // the dialog is open returns 409 instead of authorizing a newer revision.
  Json fresh;
  try {
    fresh = loadResource != null
        ? await loadResource()
        : await session.op.get(resourcePath);
  } on Object catch (e) {
    if (context.mounted) showStudioMessage(context, ApiFailure.from(e).message);
    return null;
  }
  if (!context.mounted) return null;
  if (permittedAction != null && !allows(fresh, permittedAction)) {
    showStudioMessage(
      context,
      'This action is unavailable in the current server state.',
    );
    return null;
  }
  final expected = fresh[counter];
  var identity = const Uuid().v4();
  return editorialForm(
    context,
    op: session.op,
    title: title,
    description: description,
    fields: fields,
    submit: (values) async {
      try {
        return await mutation.send(session.op, path, {
          counter == 'revision_number'
                  ? 'expected_revision'
                  : 'expected_version':
              expected,
          'client_operation_id': identity,
          ...extra,
          ...values,
        });
      } on ApiFailure catch (e) {
        if ([400, 409, 413].contains(e.status)) {
          mutation.pending = null;
          identity = const Uuid().v4();
        }
        rethrow;
      }
    },
  );
}

Future<void> evidenceDialog(
  BuildContext context,
  String title,
  String path, {
  bool list = true,
}) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: SizedBox(
      width: 650,
      height: 500,
      child: ResourcePane(
        path: path,
        list: list,
        builder: (context, c) => list
            ? ListView.builder(
                itemCount: c.items.length + 1,
                itemBuilder: (context, i) => i == c.items.length
                    ? pageMore(c)
                    : Padding(
                        padding: const EdgeInsets.all(16),
                        child: SelectableText(valueLabel(c.items[i])),
                      ),
              )
            : pageBody([
                if (c.detail != null) SelectableText(valueLabel(c.detail)),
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

class Findings extends StatelessWidget {
  const Findings(this.data, {super.key});
  final Json data;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (data['verification'] != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text('Verification\n${valueLabel(data['verification'])}'),
        ),
      for (final kind in ['blockers', 'warnings', 'unresolved_coverage']) ...[
        SectionEyebrow(label(kind)),
        if ((data[kind] as List? ?? []).isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('None reported.'),
          ),
        for (final finding in data[kind] as List? ?? [])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              kind == 'blockers' ? Icons.block : Icons.info_outline,
            ),
            title: Text(valueLabel(finding)),
          ),
      ],
      const Text(
        'Readiness and interval coverage do not establish factual accuracy, independent review or final approval.',
      ),
    ],
  );
}

class DocumentParagraph extends StatelessWidget {
  const DocumentParagraph({
    super.key,
    required this.block,
    this.speaker,
    this.onSeek,
    this.onComment,
    this.onSelection,
  });
  final Json block;
  final Json? speaker;
  final VoidCallback? onSeek, onComment;
  final ValueChanged<TextSelection>? onSelection;
  @override
  Widget build(BuildContext context) {
    final type = block['block_type'];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (speaker != null)
                Text(
                  '${speaker!['display_name'] ?? 'Unidentified speaker'}${speaker!['designation'] == null || speaker!['designation'] == '' ? '' : ' · ${speaker!['designation']}'}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              if (block['start_offset_ms'] != null)
                TextButton(
                  onPressed: onSeek,
                  child: Text(timeLabel(block['start_offset_ms'] as int?)),
                ),
              if (type == 'editorial_note')
                const StatusLabel('Internal note · excluded from report'),
              if (onComment != null)
                IconButton(
                  onPressed: onComment,
                  tooltip: 'Comment on immutable block',
                  icon: const Icon(Icons.add_comment_outlined, size: 18),
                ),
            ],
          ),
          SelectableText(
            block['text'] as String? ?? '',
            onSelectionChanged: (selection, cause) =>
                onSelection?.call(selection),
            style: TextStyle(
              fontFamily: 'SourceSerif4',
              fontSize: type == 'heading' ? 23 : 19,
              height: 1.65,
              fontWeight: type == 'heading' ? FontWeight.w600 : null,
              fontStyle: type == 'procedural_event' || type == 'editorial_note'
                  ? FontStyle.italic
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
