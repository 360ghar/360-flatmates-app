# Realtime

One private Supabase Realtime Broadcast channel per user, `flatmates:user:{id}`, tells the app that something changed. An event never carries the data to show: the app reads it again over HTTP. No table is streamed.

## Connection

`FlatmatesRealtimeService` (`lib/core/network/flatmates_realtime_service.dart`) owns the channel.

- `connect(channelName, tokenRefresher)` opens it. A repeat call for the same channel does nothing. The callback gives a fresh JWT for every attempt.
- `setNetworkAvailable(false)` closes it while the device is offline; `true` opens it again.
- `disconnect()` closes it on logout, with no reconnect. `dispose()` is final.
- Only the newest connect attempt may subscribe. A failed one is retried with a growing delay of up to 60 seconds.

`lib/core/network/realtime_providers.dart` holds the service and the stream of its events. `lib/app/app.dart` connects once the bootstrap has the profile id.

## Routing

`flatmatesRealtimeEventRouterProvider` (`lib/app/realtime_event_router.dart`) is watched in `App.build()`. It keeps rows on screen while a list reloads.

| Event | What reloads |
|---|---|
| `new_match` | Conversations and both like lists |
| `new_message`, `conversation_updated` | Conversations, and the thread if it is open |
| `new_notification` | Notifications and the unread count; for a match, also the chat and like lists |
| `visit_updated` | Visits |
| `listing_status_changed` | Nothing here: the listing review page listens for it |

An open thread merges the page it reads with messages still being sent (`MessagesController`).

Nothing tells of events that were missed while the device was offline. Back online, `App` reads the open lists again and an open thread reads itself again.
