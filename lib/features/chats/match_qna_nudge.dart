import 'package:flutter/material.dart';
import 'package:flatmates_app/core/theme/app_semantic_colors.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_spacing.dart';
import '../../l10n/gen/app_localizations.dart';
import '../shared/presentation/flatmates_card.dart';
import '../shared/presentation/flatmates_ui.dart';

class MatchQnANudge extends ConsumerStatefulWidget {
  const MatchQnANudge({required this.onComplete, super.key});

  /// Returns `true` when answers were saved and the sheet should dismiss.
  /// On failure the parent should toast; this sheet stays open for retry.
  final Future<bool> Function(Map<String, String> answers) onComplete;

  @override
  ConsumerState<MatchQnANudge> createState() => _MatchQnANudgeState();
}

class _MatchQnANudgeState extends ConsumerState<MatchQnANudge> {
  /// Height of the sheet's content from which the pinned actions still leave
  /// most of it to the questions: a 568 dp phone with the keyboard closed.
  static const double _minHeightToPinActions = 400;

  final _q1Controller = TextEditingController();
  int _q2Value = 3; // 1-5 scale, default middle
  final _q3Controller = TextEditingController();
  bool _isSubmitting = false;

  @override
  void dispose() {
    _q1Controller.dispose();
    _q3Controller.dispose();
    super.dispose();
  }

  String _q2Label(AppLocalizations locale, [int? value]) {
    return switch (value ?? _q2Value) {
      1 => locale.qnaVeryPrivate,
      2 => locale.qnaMostlyPrivate,
      3 => locale.qnaBalanced,
      4 => locale.qnaMostlySocial,
      5 => locale.qnaVerySocial,
      _ => locale.qnaBalanced,
    };
  }

  Future<void> _handleSubmit() async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      // Q2 is the numeric scale "1".."5" (not a localized label).
      final ok = await widget.onComplete({
        'q1': _q1Controller.text.trim(),
        'q2': _q2Value.toString(),
        'q3': _q3Controller.text.trim(),
      });
      if (!mounted) return;
      if (ok) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  // Both actions stay in view while only the questions scroll. With the
  // keyboard open or in landscape they would take the height of the field
  // being typed in, so there they scroll as the end of the form. The room is
  // measured: inside the tab shell MediaQuery does not show the keyboard.
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _form(
      context,
      pinActions: constraints.maxHeight >= _minHeightToPinActions,
    ),
  );

  Widget _form(BuildContext context, {required bool pinActions}) {
    final locale = AppLocalizations.of(context);
    final theme = Theme.of(context);

    final actions = Column(
      children: [
        const SizedBox(height: AppSpacing.screen),
        FlatmatesButton(
          label: locale.qnaAnswerCta,
          onPressed: _isSubmitting ? null : _handleSubmit,
          icon: Icons.check_rounded,
          fullWidth: true,
        ),
        const SizedBox(height: AppSpacing.sm),
        FlatmatesButton.tertiary(
          label: locale.qnaSkipCta,
          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
        ),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  locale.qnaNudgeTitle,
                  style: theme.textTheme.headlineMedium,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  locale.qnaNudgeSubtitle,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: AppSemanticColors.textSecondaryFor(theme.brightness),
                  ),
                ),
                const SizedBox(height: AppSpacing.screen),
                FlatmatesCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        locale.qnaQuestion1,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: _q1Controller,
                        maxLength: 100,
                        enabled: !_isSubmitting,
                        decoration: InputDecoration(
                          hintText: locale.qnaQuestion1Hint,
                          counterStyle: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                FlatmatesCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        locale.qnaQuestion2,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Slider(
                        value: _q2Value.toDouble(),
                        min: 1,
                        max: 5,
                        divisions: 4,
                        label: _q2Label(locale),
                        // Screen readers pass the value being announced, which can be ahead of
                        // the state while a drag or increment is in flight.
                        semanticFormatterCallback: (v) =>
                            _q2Label(locale, v.round()),
                        onChanged: _isSubmitting
                            ? null
                            : (v) => setState(() => _q2Value = v.round()),
                      ),
                      // End labels under the slider, so the track keeps its width
                      // on a narrow phone or at large text.
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              locale.qnaVeryPrivate,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: AppSemanticColors.textSecondaryFor(
                                  theme.brightness,
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              locale.qnaVerySocial,
                              textAlign: TextAlign.end,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: AppSemanticColors.textSecondaryFor(
                                  theme.brightness,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                FlatmatesCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        locale.qnaQuestion3,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: _q3Controller,
                        maxLength: 60,
                        enabled: !_isSubmitting,
                        decoration: InputDecoration(
                          hintText: locale.qnaQuestion3Hint,
                          counterStyle: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!pinActions) actions,
              ],
            ),
          ),
        ),
        if (pinActions) actions,
      ],
    );
  }
}
