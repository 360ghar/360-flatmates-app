import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'flatmates_realtime_service.dart';

export 'flatmates_realtime_service.dart';

/// The one Supabase Broadcast connection of the app. `lib/app` opens it and
/// routes its events (see `realtime_event_router.dart`).
final flatmatesRealtimeServiceProvider = Provider<FlatmatesRealtimeService>((
  ref,
) {
  final service = FlatmatesRealtimeService();
  ref.onDispose(() => service.dispose());
  return service;
});

final flatmatesRealtimeEventProvider = StreamProvider<FlatmatesRealtimeEvent>((
  ref,
) {
  final service = ref.watch(flatmatesRealtimeServiceProvider);
  return service.events;
});
