import 'package:flatmates_app/core/utils/paged_envelope.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('readAllPages', () {
    test('follows the cursor to the last page', () async {
      final asked = <String?>[];
      final all = await readAllPages<int>((cursor) async {
        asked.add(cursor);
        return switch (cursor) {
          null => (items: [1, 2], nextCursor: 'b', hasMore: true),
          _ => (items: [3], nextCursor: null, hasMore: false),
        };
      });

      expect(all, [1, 2, 3]);
      expect(asked, [null, 'b']);
    });

    test('stops when the server repeats a cursor', () async {
      var reads = 0;
      final all = await readAllPages<int>((cursor) async {
        reads++;
        return (items: [reads], nextCursor: 'same', hasMore: true);
      });

      expect(all, [1, 2]);
      expect(reads, 2);
    });
  });
}
