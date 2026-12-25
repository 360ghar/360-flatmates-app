# Discover

Active contributors: Saksham Mittal, Ravi Sahu

The home feed feature. Displays a paginated list of property listings as horizontal cards, with filter chips, a search/filter bottom sheet, a map view, and a flat details page. Supports optimistic likes, location-based filtering, and deal-breaker filtering.

## Directory layout

```text
lib/features/discover/
  discover_page.dart            # Home feed page with greeting, search, cards
  discover_repository.dart      # API calls for listings, likes, visits, society tags
  flat_details_page.dart        # Full listing detail with contact/schedule actions
  map_view_page.dart            # Map-based listing browser
  change_location_page.dart     # Location change page
  share_listing_card.dart       # Share listing bottom sheet
  application/
    discover_feed_controller.dart # Paginated feed state + filter orchestration
    map_listings_controller.dart  # Map-view listing state
    move_in_filter.dart           # Move-in timeline filter normalization
  data/
    property_listing_dto.dart     # Backend JSON -> PropertyListing mapping
  domain/
    property_listing.dart         # PropertyListing freezed model
  presentation/
    widgets/                      # Card, header, filter sheet, staggered appear, etc.
```

## Key abstractions

| Abstraction | Role |
|-------------|------|
| `DiscoverFeedController` | `Notifier<DiscoverFeedState>` managing paginated loading, filter updates, and optimistic like toggles. |
| `DiscoverRepository` | Fetches listings (`GET /properties`), toggles likes (`POST /swipes`), schedules visits, and votes on society tags. |
| `DiscoverFilters` | Immutable filter object: query, location, price range, sharing type, gender, features, bedrooms, pets, smoking, vibe, move-in timeline, geo coordinates + radius. |
| `PropertyListing` | Freezed domain model for a listing (id, title, price, images, features, preferences, owner, etc.). |
| `PropertyListingController` | `FamilyAsyncNotifier<PropertyListing, int>` for single-listing detail page. |
| `filteredListingsProvider` | Derived `Provider` that applies client-side filtering (query, bedrooms, features, vibe, move-in) on top of the feed. |

## How it works

### Paginated feed

```mermaid
flowchart TD
    A[DiscoverFeedController.build] -->|Future.microtask| B[load]
    B --> C[DiscoverRepository.fetchListingsPage]
    C --> D{offset + limit request}
    D --> E[Backend: GET /properties]
    E --> F[PropertyListingDto.fromJson]
    F --> G[Client-side move-in filter]
    G --> H[Deal-breaker filter via user non-negotiables]
    H --> I[Update DiscoverFeedState]
    I --> J{rawCount >= pageSize?}
    J -->|yes| K[hasMore = true]
    J -->|no| L[hasMore = false]

    M[Scroll reaches threshold] -->|loadMore| B
```

Pagination follows the server cursor, not the filtered item count. A load reads up to five pages until one row passes the filters that run in the app, so a page of hidden rows does not look like the end of the feed.

### Filter system

Filters flow through `DiscoverFeedController`:

1. User interacts with filter chips or the filter sheet.
2. Controller updates `DiscoverFilters` via `updateFilters()`, `updateSearchQuery()`, `updateBedrooms()`, `updateFeature()`, `updateVibe()`, or `updateMoveInTimeline()`.
3. Controller calls `load()` to refetch with new server-side filters.
4. `filteredListingsProvider` applies additional client-side filtering (query text, bedrooms, features, vibe, move-in).
5. Location filters are persisted across filter changes via `_mergePersistentLocation()`.

### Stale-load protection

Every filter change, load and refresh of `DiscoverFeedController` bumps one version number. A request that finds another version after its await drops its answer, and a first-page load that was running starts over by itself.

### Likes

`ListingLikes` (`lib/features/discover/application/listing_likes.dart`) is the one way to like or unlike a listing. `toggle()` flips the heart at once on every loaded surface (feed, map, details), then calls `DiscoverRepository.setLiked()`. When the request fails, the listing flips back on all of them. A second tap while a request is in flight is dropped.

### Deal-breaker filtering

Both `DiscoverRepository` and `SwipeRepository` apply user non-negotiables as client-side filters. Supported deal-breakers: `food_veg_only`, `food_vegan_only`, `no_smoking`, `no_drinking`, `no_overnight_guests`, `no_pets`, `gender_female_only`, `gender_male_only`, `no_parties`, `min_tidy`.

### Flat details page

`FlatDetailsPage` uses `PropertyListingController` (a `FamilyAsyncNotifier` keyed by listing ID). It supports:

- Image carousel with full-screen gallery.
- Like/shortlist toggle (optimistic).
- Contact action (ensures liked, navigates to chat thread).
- Schedule visit (date picker + time slot picker).
- Owner profile bottom sheet.
- Society tag voting.
- Share listing bottom sheet.

## Integration points

- **Bootstrap**: reads the current user's profile for greeting, mode, city, and non-negotiables.
- **Location**: `LocationController` provides GPS-based location for geo-filtering.
- **Swipe**: shares `discoverFiltersProvider` so filter changes in Discover affect the Swipe deck and vice versa.
- **Chats**: like actions refresh the chat lists in place; contact navigates to `/chats/:id`.
- **Router**: flat details at `/flat-details/:id`, browse listings at `/discover/browse-listings`.

## Key source files

| File | Purpose |
|------|---------|
| `lib/features/discover/discover_page.dart` | Home feed page |
| `lib/features/discover/discover_repository.dart` | Listing fetch, likes, visits, society tags |
| `lib/features/discover/flat_details_page.dart` | Listing detail page |
| `lib/features/discover/application/discover_feed_controller.dart` | Paginated feed + filter orchestration |
| `lib/features/discover/application/move_in_filter.dart` | Move-in timeline normalization |
| `lib/features/discover/data/property_listing_dto.dart` | Backend JSON DTO |
| `lib/features/discover/domain/property_listing.dart` | `PropertyListing` domain model |
| `lib/features/discover/map_view_page.dart` | Map-based listing browser |
