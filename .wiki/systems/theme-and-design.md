# Theme & Design

The app follows the Paper Diorama design system. `DESIGN.md` at the repo root is the canonical specification for colour, type, spacing, radii, shadows, motion and components; this page only says where the code lives. It is all under `lib/core/theme/`, barrel-exported by `theme.dart`.

| File | Purpose |
|------|---------|
| `app_theme.dart` | `AppTheme.build(brightness:)`, the Material 3 `ThemeData` factory |
| `paper_theme.dart` | `PaperTheme` theme extension |
| `app_semantic_colors.dart` | Colour tokens and the brightness-aware `*For(brightness)` helpers |
| `app_brand_colors.dart` | Third-party brand colours |
| `app_typography.dart` | Type scale constants |
| `app_spacing.dart` | Spacing scale |
| `app_radius.dart` | Border radius tokens |
| `app_shadows.dart` | Paper shadows `e1` to `e3` |
| `app_motion.dart` | Duration and curve tokens, reduced-motion helpers |
| `app_breakpoints.dart` | Width breakpoints |

## How it works

1. The user picks a theme mode in Settings; it is persisted via `AppPreferences`
2. `App.build()` reads `settingsControllerProvider` for the current theme mode
3. `AppTheme.build()` is called twice (light and dark themes) and passed to `MaterialApp.router`
4. Widgets read the brightness-aware tokens; shared `Flatmates*` components use them internally

`scripts/banned_patterns.sh` rejects raw colours and light-only tokens in feature code.
