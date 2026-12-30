# Compatibility

The compatibility system computes a match percentage between two users based on 7 lifestyle dimensions. The backend engine (`app/services/flatmates/compatibility.py`) is the reference: `test/unit/core/compatibility_golden_test.dart` runs its golden cases through the Dart engine. The app scores on the device in `lib/core/compatibility/` and renders the result as an animated ring widget.

## Key abstractions

### CompatibilityEngine

**File:** `lib/core/compatibility/compatibility_engine.dart`

A stateless calculator with a single static entry point:

```dart
CompatibilityResult calculate({
  required Map<String, String?> user,
  required Map<String, String?> peer,
})
```

It evaluates the dimensions both people answered, computes a weighted percentage, and returns the top 3 matching chips for display.

### The 7 dimensions

| Dimension | Key | Weight | Values | Scoring |
|-----------|-----|--------|--------|---------|
| **Sleep Schedule** | `sleep_schedule` | 0.20 | `early_bird`, `flexible`, `night_owl` | Same=100, adjacent=50, opposite=0 |
| **Cleanliness** | `cleanliness` | 0.20 | `minimal`, `tidy`, `spotless` | Same=100, 1-step=50, 2-step=0 |
| **Food Habits** | `food_habits` | 0.15 | `vegetarian`, `vegan`, `non_vegetarian`, `eggetarian`, `no_preference` | Same=100, both strict=100, one strict+one not=0, one no_preference=70, otherwise 80 |
| **Smoking** | `smoking` | 0.10 | `never`, `occasionally`, `regularly` | Same=100, adjacent=70, opposite=40 |
| **Drinking** | `drinking` | 0.10 | `never`, `occasionally`, `regularly` | Same=100, adjacent=70, opposite=40 |
| **Guests Policy** | `guests_policy` | 0.15 | `no_overnight_guests`, `occasional_ok`, `open_house` | Same=100, 1-step=60, 2-step=20 |
| **Work Style** | `work_style` | 0.10 | `wfh`, `office`, `hybrid` | Same=100, otherwise 70 |

**Weighted calculation:**
```text
percentage = (sum of dimension.score * dimension.weight) / (sum of weights)
```

**Color thresholds:**
- >= 70% -- green
- 40-69% -- amber
- < 40% -- red

**Missing answers:** a question that one of the two left open is not in the result and does not count. With no question in common the percentage is null. A null percentage and a score of 0% both show as "New" (`shownScore`). A tie rounds to the even number, like Python's `round()`. A score of 60 or more is a match.

### CompatibilityResult

The return type containing:
- `percentage` -- the overall match score (0-100), or null when the two have no answered question in common
- `dimensions` -- one `CompatibilityDimension` for each question both people answered (with key, weight, user/peer values, score, isMatch, summary)
- `topMatchChips` -- up to 3 summary strings from the highest-scoring matching dimensions (e.g., "Sleep habits", "Food preferences")

### CompatibilityRing

**File:** `lib/core/compatibility/compatibility_ring.dart`

A `ConsumerStatefulWidget` that renders an animated circular progress ring:

- Uses `CustomPaint` with `_ArcPainter` for the arc drawing
- Animates from 0 to the target percentage over 300ms (ease-out)
- Color is determined by the score threshold (green/amber/red)
- When `percentage` is null (no score yet) or 0%, shows "New" label instead of a number
- Re-animates when `percentage` changes via `didUpdateWidget`

Default size: 72px, stroke width: 5px.

## How it works

1. The backend returns `user_preferences` and `peer_preferences` as `Map<String, String>` in the bootstrap/profile data
2. The controller or widget calls `CompatibilityEngine.calculate(user:, peer:)`
3. The engine evaluates each dimension, computes weighted scores, and returns a `CompatibilityResult`
4. The `CompatibilityRing` widget displays the percentage with an animated arc
5. `CompatBreakdownSection` (`features/shared/presentation/profile_sections.dart`) shows the per-dimension details

## Integration points

- **Bootstrap/profile data** -- user and peer preference maps come from the backend
- **Discover feed** -- listing cards show `CompatibilityRing` for each property owner
- **Swipe deck** -- swipe cards show compatibility scores
- **Flat details** -- the owner sheet shows `CompatBreakdownSection` for the property owner
- **Profile grid** -- `ProfileGridCard` shows the ring in the top-right corner of the photo

## Key source files

| File | Purpose |
|------|---------|
| `lib/core/compatibility/compatibility_engine.dart` | 7-dimension scoring algorithm |
| `lib/core/compatibility/compatibility_ring.dart` | Animated ring + breakdown widgets |
