import '../network/api_client.dart';
import 'safe_json_list.dart';

/// One page of a list route, with the cursor to send for the next one.
typedef CursorPage<T> = ({List<T> items, String? nextCursor, bool hasMore});

/// Largest page the API serves (`limit` above 100 is a 422).
const kMaxPageSize = 100;

/// Reads one page of the list route [path]. Without a [cursor] it is the first
/// page.
Future<CursorPage<T>> fetchCursorPage<T>(
  ApiClient client,
  String path,
  T Function(Map<String, dynamic> json) fromJson, {
  required String label,
  required int limit,
  String? cursor,
}) async {
  final response = await client.get(
    path,
    queryParameters: {
      'limit': limit,
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    },
  );
  final data = Map<String, dynamic>.from(response.data as Map? ?? const {});
  return parsePagedEnvelope(data, fromJson, label: label);
}

/// Every row of a list: follows the cursor until the list ends. A cursor that
/// comes back unchanged ends it too, so a server fault cannot loop for ever.
Future<List<T>> readAllPages<T>(
  Future<CursorPage<T>> Function(String? cursor) fetchPage,
) async {
  final all = <T>[];
  String? cursor;
  while (true) {
    final page = await fetchPage(cursor);
    all.addAll(page.items);
    final next = page.nextCursor;
    if (!page.hasMore || next == null || next == cursor) return all;
    cursor = next;
  }
}

/// Parses the `CursorPage` the backend serves for every list route:
/// `{ items, next_cursor, has_more, limit, total }`.
///
/// Returns the items plus the cursor to pass back, unchanged, for the next
/// page. A row that does not parse is skipped and logged (see [safeJsonList]).
/// A missing envelope reads as an empty last page.
CursorPage<T> parsePagedEnvelope<T>(
  Map<String, dynamic>? envelope,
  T Function(Map<String, dynamic> json) fromJson, {
  required String label,
}) {
  final root = envelope ?? const <String, dynamic>{};
  final rawItems = root['items'];
  final items = safeJsonList(
    rawItems is List ? rawItems : null,
    fromJson,
    label: label,
  );
  final rawNext = root['next_cursor'];
  final nextCursor = rawNext is String && rawNext.isNotEmpty ? rawNext : null;
  // `has_more` is always sent; a page that names a next cursor has more.
  final hasMore = root['has_more'] is bool
      ? root['has_more'] as bool
      : nextCursor != null;
  return (items: items, nextCursor: nextCursor, hasMore: hasMore);
}
