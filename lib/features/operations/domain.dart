import 'dart:math' as math;

typedef Json = Map<String, dynamic>;
Json object(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};
List<Json> objects(Object? value) =>
    value is List ? value.map(object).toList() : [];
String label(Object? value) => (value ?? '').toString().replaceAll('_', ' ');
String titleOf(Json item) =>
    [
          'title',
          'display_label',
          'display_name',
          'name',
          'full_name',
          'event',
          'id',
        ]
        .map((key) => item[key]?.toString() ?? '')
        .firstWhere((s) => s.isNotEmpty, orElse: () => 'Untitled');
String timeLabel(int? milliseconds) {
  if (milliseconds == null) return 'Unresolved';
  final seconds = milliseconds ~/ 1000;
  return '${(seconds ~/ 3600).toString().padLeft(2, '0')}:${(seconds ~/ 60 % 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
}

String dateLabel(Object? value) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  if (date == null) return 'Not set';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

String nairobiToday([DateTime? now]) => dateLabel(
  (now ?? DateTime.now())
      .toUtc()
      .add(const Duration(hours: 3))
      .toIso8601String(),
);
bool activeJob(Json item) => [
  'queued',
  'running',
  'uploaded',
  'processing',
  'uploading',
  'finalising',
].contains(item['status'] ?? object(item['job'])['status']);
bool allows(Json item, String action) =>
    (item['permitted_actions'] as List? ?? []).contains(action);

class RecordPage {
  const RecordPage(this.items, this.count, this.next);
  final List<Json> items;
  final int count;
  final String? next;
  factory RecordPage.parse(Object? data) {
    if (data is List) return RecordPage(objects(data), data.length, null);
    final json = object(data);
    return RecordPage(
      objects(json['results']),
      json['count'] as int? ?? 0,
      json['next'] as String?,
    );
  }
}

class AudioInterval {
  const AudioInterval(this.startMs, this.endMs);
  final int startMs;
  final int endMs;
  bool contains(int position) => position >= startMs && position < endMs;
  bool covers(int start, int end) =>
      start >= startMs && end <= endMs && start < end;
  static List<AudioInterval> fromAssignments(
    List<Json> assignments,
    int? alignment,
    int? duration,
  ) {
    if (alignment == null || duration == null) return [];
    return assignments
        .where(
          (a) => ['assigned', 'in_progress', 'completed'].contains(a['status']),
        )
        .map(
          (a) => a['scope'] == 'whole_proceeding'
              ? AudioInterval(0, duration)
              : AudioInterval(
                  math.max(0, (a['start_offset_ms'] as int) - alignment),
                  math.min(duration, (a['end_offset_ms'] as int) - alignment),
                ),
        )
        .where((i) => i.startMs < i.endMs)
        .toList();
  }
}

class TranscriptSegment {
  TranscriptSegment(this.data);
  final Json data;
  String get id => data['id'] as String;
  int? get start => data['start_offset_ms'] as int?;
  int? get end => data['end_offset_ms'] as int?;
  String get text => data['text'] as String? ?? '';
  bool activeAt(int position) =>
      start != null && end != null && position >= start! && position < end!;
}
