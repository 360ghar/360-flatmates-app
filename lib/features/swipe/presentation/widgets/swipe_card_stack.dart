import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/compatibility/compatibility_engine.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_shadows.dart';
import '../../../../core/theme/app_semantic_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../swipe_repository.dart';
import 'swipe_profile_card.dart';

/// Renders the swipe deck: one interactive card plus up to two preloaded layers.
///
/// **At rest only the foreground card is visible.** Next/third profiles stay
/// mounted (opacity 0) so Flutter can promote them by stable
/// `ValueKey(profile.id)` without remounting — preserving decoded hero images
/// and carousel state for a flicker-free advance.
///
/// During drag / fly-off, the next card fades in under the leaving foreground
/// so the stack never blanks mid-swipe. The third layer stays invisible and is
/// only for preload continuity.
///
/// The Maestro selector `Key('swipe_card')` is owned by this widget (passed in
/// from the page) rather than by the foreground gesture detector, so it never
/// appears/disappears on a promotion (which would force a remount).
class SwipeCardStack extends StatelessWidget {
  const SwipeCardStack({
    required this.item,
    required this.compatibility,
    required this.nextItem,
    required this.nextCompatibility,
    this.thirdItem,
    this.thirdCompatibility,
    required this.dragOffset,
    required this.dragProgress,
    required this.currentRotation,
    required this.isDragging,
    required this.onHorizontalDragStart,
    required this.onHorizontalDragUpdate,
    required this.onHorizontalDragEnd,
    super.key,
  });

  final SwipeProfile item;
  final CompatibilityResult compatibility;
  final SwipeProfile? nextItem;
  final CompatibilityResult? nextCompatibility;
  final SwipeProfile? thirdItem;
  final CompatibilityResult? thirdCompatibility;
  final Offset dragOffset;
  final double dragProgress;
  final double currentRotation;
  final bool isDragging;

  final void Function(DragStartDetails) onHorizontalDragStart;
  final void Function(DragUpdateDetails) onHorizontalDragUpdate;
  final void Function(DragEndDetails) onHorizontalDragEnd;

  @override
  Widget build(BuildContext context) {
    final progress = dragProgress;
    return Stack(
      children: <Widget>[
        if (thirdItem != null && thirdCompatibility != null)
          _SwipeCardLayer(
            key: ValueKey<int>(thirdItem!.id),
            profile: thirdItem!,
            compatibility: thirdCompatibility!,
            depth: 2,
            progress: progress,
          ),
        if (nextItem != null && nextCompatibility != null)
          _SwipeCardLayer(
            key: ValueKey<int>(nextItem!.id),
            profile: nextItem!,
            compatibility: nextCompatibility!,
            depth: 1,
            progress: progress,
          ),
        _SwipeCardLayer(
          key: ValueKey<int>(item.id),
          profile: item,
          compatibility: compatibility,
          depth: 0,
          dragOffset: dragOffset,
          progress: progress,
          rotation: currentRotation,
          isDragging: isDragging,
          onHorizontalDragStart: onHorizontalDragStart,
          onHorizontalDragUpdate: onHorizontalDragUpdate,
          onHorizontalDragEnd: onHorizontalDragEnd,
        ),
      ],
    );
  }
}

/// A single card in the swipe stack. The same widget structure is used for
/// every depth so elements reconcile cleanly across promotions.
///
/// Background cards park at the foreground's resting geometry (full size) with
/// opacity 0 so promotion has zero layout jump. Depth-1 fades in with
/// [progress] under a dragging / flying foreground; depth-2 stays preloaded
/// but invisible.
class _SwipeCardLayer extends StatelessWidget {
  const _SwipeCardLayer({
    super.key,
    required this.profile,
    required this.compatibility,
    required this.depth,
    required this.progress,
    this.dragOffset = Offset.zero,
    this.rotation = 0,
    this.isDragging = false,
    this.onHorizontalDragStart,
    this.onHorizontalDragUpdate,
    this.onHorizontalDragEnd,
  });

  final SwipeProfile profile;
  final CompatibilityResult compatibility;
  final int depth; // 0 = foreground, 1 = next, 2 = third
  final double progress;
  final Offset dragOffset;
  final double rotation;
  final bool isDragging;
  final void Function(DragStartDetails)? onHorizontalDragStart;
  final void Function(DragUpdateDetails)? onHorizontalDragUpdate;
  final void Function(DragEndDetails)? onHorizontalDragEnd;

  bool get isForeground => depth == 0;

  /// Foreground resting insets — also used for preloaded layers so promotion
  /// does not animate scale/inset jumps.
  static ({double top, double left, double right, double bottom})
  get _foregroundInsets => (
    top: 0.0,
    left: AppSpacing.screen,
    right: AppSpacing.screen,
    bottom: AppSpacing.xs,
  );

  @override
  Widget build(BuildContext context) {
    final locale = AppLocalizations.of(context);
    final foreground = isForeground;

    // Single visual card at rest; preloaded layers share full-size geometry.
    const scale = 1.0;
    final opacity = swipeLayerOpacity(depth: depth, progress: progress);
    final insets = _foregroundInsets;
    final top = insets.top;
    final left = insets.left;
    final right = insets.right;
    final bottom = insets.bottom;

    // Foreground-only drag derived values.
    final Offset translate = foreground ? dragOffset : Offset.zero;
    final double angle = foreground ? rotation : 0.0;

    // Shadow: the foreground "lifts" as it is dragged away; preloaded cards
    // keep a light elevation so they look ready when they fade in.
    // Paper shadows: e2 at rest, lerped toward e3 as the card is dragged
    // (a lifted sheet), e1 for the cards behind. Never a symmetric bloom.
    final brightness = Theme.of(context).brightness;
    final shadows = foreground
        ? BoxShadow.lerpList(
                AppShadows.e2(brightness),
                AppShadows.e3(brightness),
                progress.clamp(0.0, 1.0),
              ) ??
              AppShadows.e2(brightness)
        : AppShadows.e1(brightness);

    return Positioned(
      top: top,
      left: left,
      right: right,
      bottom: bottom,
      child: IgnorePointer(
        // Only the foreground card is interactive; background cards never
        // claim gestures.
        ignoring: !foreground,
        child: GestureDetector(
          // NOTE: no key here. Keying this gesture detector (per the old code)
          // would make it appear only on the foreground card, forcing a
          // remount of the whole subtree (and the decoded image) on every
          // promotion. The Maestro `swipe_card` selector lives on the
          // SwipeCardStack ancestor instead.
          onHorizontalDragStart: foreground ? onHorizontalDragStart : null,
          onHorizontalDragUpdate: foreground ? onHorizontalDragUpdate : null,
          onHorizontalDragEnd: foreground ? onHorizontalDragEnd : null,
          child: Transform.translate(
            offset: translate,
            child: Transform.rotate(
              angle: angle,
              child: Opacity(
                opacity: opacity,
                child: Transform.scale(
                  scale: scale,
                  child: Stack(
                    children: <Widget>[
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: AppRadius.cardBorder,
                          boxShadow: shadows,
                        ),
                        child: _StillCard(
                          profile: profile,
                          compatibility: compatibility,
                        ),
                      ),
                      if (foreground && isDragging && dragOffset.dx != 0)
                        _DirectionalTint(
                          dragOffset: dragOffset,
                          dragProgress: progress,
                        ),
                      if (foreground && dragOffset.dx > 0)
                        _SwipeOverlay(
                          label: locale.swipeLikeLabel,
                          alignment: SwipeOverlayAlignment.like,
                          opacity: progress,
                        ),
                      if (foreground && dragOffset.dx < 0)
                        _SwipeOverlay(
                          label: locale.swipeNopeLabel,
                          alignment: SwipeOverlayAlignment.nope,
                          opacity: progress,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Hands out the same [SwipeProfileCard] widget until the person changes, so a
/// drag frame moves the card and does not build the whole profile again.
class _StillCard extends StatefulWidget {
  const _StillCard({required this.profile, required this.compatibility});

  final SwipeProfile profile;
  final CompatibilityResult compatibility;

  @override
  State<_StillCard> createState() => _StillCardState();
}

class _StillCardState extends State<_StillCard> {
  late Widget _card = _build();

  Widget _build() => RepaintBoundary(
    child: SwipeProfileCard(
      item: widget.profile,
      compatibility: widget.compatibility,
    ),
  );

  @override
  void didUpdateWidget(_StillCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile != widget.profile ||
        oldWidget.compatibility != widget.compatibility) {
      _card = _build();
    }
  }

  @override
  Widget build(BuildContext context) => _card;
}

enum SwipeOverlayAlignment { like, nope }

class _SwipeOverlay extends StatelessWidget {
  const _SwipeOverlay({
    required this.label,
    required this.alignment,
    required this.opacity,
  });

  final String label;
  final SwipeOverlayAlignment alignment;
  final double opacity;

  IconData get _icon {
    return alignment == SwipeOverlayAlignment.like
        ? Icons.favorite_rounded
        : Icons.close_rounded;
  }

  double get _angle {
    return alignment == SwipeOverlayAlignment.like ? 0.15 : -0.15;
  }

  @override
  Widget build(BuildContext context) {
    final isLike = alignment == SwipeOverlayAlignment.like;
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final fill = isLike
        ? AppSemanticColors.pineFor(brightness)
        : AppSemanticColors.dangerFor(brightness);
    final onFill = isLike
        ? AppSemanticColors.onPineFor(brightness)
        : AppSemanticColors.onClayFor(brightness);
    // A solid stamp in sentence case: no tracked caps, no glow.
    return Positioned(
      top: AppSpacing.s40,
      right: isLike ? AppSpacing.lg : null,
      left: isLike ? null : AppSpacing.lg,
      child: Opacity(
        opacity: opacity,
        child: Transform.rotate(
          angle: _angle,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              borderRadius: AppRadius.mdBorder,
              boxShadow: AppShadows.e2(brightness),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.base,
                vertical: AppSpacing.sm,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(_icon, color: onFill, size: 22),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    label,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: onFill,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DirectionalTint extends StatelessWidget {
  const _DirectionalTint({
    required this.dragOffset,
    required this.dragProgress,
  });

  final Offset dragOffset;
  final double dragProgress;

  @override
  Widget build(BuildContext context) {
    final isLike = dragOffset.dx > 0;
    final color = isLike
        ? AppSemanticColors.pineFor(Theme.of(context).brightness)
        : AppSemanticColors.dangerFor(Theme.of(context).brightness);
    final alpha = dragProgress * 0.15;
    return Positioned.fill(
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            borderRadius: AppRadius.cardBorder,
            gradient: LinearGradient(
              begin: isLike ? Alignment.centerRight : Alignment.centerLeft,
              end: isLike ? Alignment.centerLeft : Alignment.centerRight,
              colors: <Color>[
                color.withValues(alpha: alpha),
                color.withValues(alpha: alpha * 0.2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

double calculateRotation(Offset dragOffset, double screenWidth) {
  if (dragOffset.dx == 0) return 0;
  final rotationFactor = (dragOffset.dx / screenWidth).clamp(-1.0, 1.0);
  const maxDegrees = 15.0;
  return rotationFactor * maxDegrees * math.pi / 180;
}

/// Finger travel that commits a swipe, in logical points.
///
/// A fixed distance, not a fraction of the viewport: 20 % of the width is
/// 93 dp on a 466 dp phone but 190 dp on the 951 dp foldable, so the same flick
/// that commits on a phone snapped back on the foldable. 96 dp keeps the phone
/// feel (93 dp before) and makes every display commit at the same drag.
///
/// Also the denominator of [calculateDragProgress], so the next card is fully
/// faded in exactly when a drag is far enough to commit.
const double kSwipeCommitDistance = AppSpacing.xxl * 2;

/// How far through a swipe the drag is, 0..1.
///
/// Measured against [kSwipeCommitDistance] rather than the viewport, so
/// progress 1.0 and "this drag would commit" are the same point on every
/// display.
double calculateDragProgress(Offset dragOffset) {
  return (dragOffset.dx.abs() / kSwipeCommitDistance).clamp(0.0, 1.0);
}

/// Layer visibility for the single-card-at-rest deck.
///
/// - depth 0 (foreground): always fully visible
/// - depth 1 (next): hidden at rest; fades in with [progress] during swipe
/// - depth ≥ 2 (preload only): always hidden
double swipeLayerOpacity({required int depth, required double progress}) {
  if (depth <= 0) return 1.0;
  if (depth == 1) return progress.clamp(0.0, 1.0);
  return 0.0;
}
