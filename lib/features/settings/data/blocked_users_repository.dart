import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/endpoints.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../../core/utils/paged_envelope.dart';
import 'blocked_user_model.dart';

class BlockedUsersRepository {
  const BlockedUsersRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  /// Fetches a single page of the user's blocked users using cursor pagination
  /// (`{ items, next_cursor, has_more, limit, total }`).
  Future<CursorPage<BlockedUser>> getBlockedUsersPage({
    String? cursor,
    int limit = 20,
  }) => fetchCursorPage(
    _apiClient,
    FlatmatesEndpoints.blocks,
    BlockedUser.fromJson,
    label: 'blockedUsers',
    limit: limit,
    cursor: cursor,
  );

  Future<void> unblockUser(int blockedUserId) async {
    await _apiClient.delete(FlatmatesEndpoints.block(blockedUserId));
  }
}

final blockedUsersRepositoryProvider = Provider<BlockedUsersRepository>(
  (ref) => BlockedUsersRepository(apiClient: ref.watch(apiClientProvider)),
);
