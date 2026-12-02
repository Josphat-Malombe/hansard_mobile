class PageResult<T> {
  const PageResult({
    required this.count,
    required this.results,
    this.next,
    this.previous,
  });
  final int count;
  final List<T> results;
  final String? next;
  final String? previous;
  factory PageResult.fromJson(
    Map<String, dynamic> json,
    T Function(Map<String, dynamic>) decode,
  ) => PageResult(
    count: json['count'] as int,
    next: json['next'] as String?,
    previous: json['previous'] as String?,
    results: (json['results'] as List)
        .map((item) => decode(Map<String, dynamic>.from(item as Map)))
        .toList(growable: false),
  );
}
