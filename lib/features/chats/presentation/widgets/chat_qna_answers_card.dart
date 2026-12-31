import 'package:flutter/material.dart';
import 'package:flatmates_app/core/theme/app_semantic_colors.dart';

import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../shared/presentation/flatmates_card.dart';
import '../../../shared/presentation/flatmates_ui.dart';
import '../../domain/chat_models.dart';

/// Banner at the top of the thread; a tap shows or hides the answers.
class ChatQnAAnswersCard extends StatefulWidget {
  const ChatQnAAnswersCard({
    required this.qna,
    required this.peerName,
    required this.onAnswer,
    required this.startExpanded,
    super.key,
  });

  final ConversationQnAState qna;
  final String peerName;

  /// Null when the server takes no more answers: the card then only shows them.
  final VoidCallback? onAnswer;

  /// Open until the first tap, for a thread without messages. Otherwise the
  /// answers would push the conversation off the screen.
  final bool startExpanded;

  @override
  State<ChatQnAAnswersCard> createState() => _ChatQnAAnswersCardState();
}

class _ChatQnAAnswersCardState extends State<ChatQnAAnswersCard> {
  /// The user's own choice; null until the first tap.
  bool? _expanded;

  @override
  Widget build(BuildContext context) {
    final qna = widget.qna;
    final peerName = widget.peerName;
    if (!qna.hasAnyAnswers) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final locale = AppLocalizations.of(context);
    final currentUserAnswers = qna.currentUser;
    final peerAnswers = qna.peer;

    final title = qna.bothAnswered
        ? locale.qnaBothAnsweredBanner
        : qna.hasPeerAnswers
        ? locale.qnaPeerAnsweredBanner(peerName)
        : locale.qnaYouAnsweredBanner;

    final asksForAnswers =
        widget.onAnswer != null &&
        qna.hasPeerAnswers &&
        !qna.hasCurrentUserAnswers;
    final expanded = _expanded ?? widget.startExpanded;

    return FlatmatesCard(
      key: const Key('chat_qna_answers'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.base,
        vertical: AppSpacing.md,
      ),
      onTap: () => setState(() => _expanded = !expanded),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.quiz_outlined,
                color: AppSemanticColors.clayFor(theme.brightness),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: AppSemanticColors.clayFor(theme.brightness),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (asksForAnswers) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        locale.qnaPeerAnsweredPrompt,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppSemanticColors.textSecondaryFor(
                            theme.brightness,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Semantics(
                expanded: expanded,
                child: AnimatedRotation(
                  turns: expanded ? 0.5 : 0,
                  duration: AppMotion.durationOrZero(
                    context,
                    AppMotion.chipSelect,
                  ),
                  curve: AppMotion.paperOut,
                  child: Icon(
                    Icons.expand_more,
                    color: AppSemanticColors.textSecondaryFor(theme.brightness),
                  ),
                ),
              ),
            ],
          ),
          if (expanded)
            // Never more than this part of the screen: the conversation below
            // stays in view and long answers scroll.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.4,
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (peerAnswers?.hasAnyAnswer ?? false) ...[
                      const SizedBox(height: AppSpacing.md),
                      _QnAAnswerSection(
                        title: locale.qnaTheirAnswers(peerName),
                        answers: peerAnswers!,
                      ),
                    ],
                    if (currentUserAnswers?.hasAnyAnswer ?? false) ...[
                      const SizedBox(height: AppSpacing.lg),
                      _QnAAnswerSection(
                        title: locale.qnaYourAnswers,
                        answers: currentUserAnswers!,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          if (asksForAnswers) ...[
            const SizedBox(height: AppSpacing.lg),
            FlatmatesButton.secondary(
              label: locale.qnaAnswerCta,
              onPressed: widget.onAnswer,
              icon: Icons.edit_outlined,
              fullWidth: true,
            ),
          ],
        ],
      ),
    );
  }
}

class _QnAAnswerSection extends StatelessWidget {
  const _QnAAnswerSection({required this.title, required this.answers});

  final String title;
  final ConversationQnAAnswer answers;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = AppLocalizations.of(context);
    final rows = [
      (question: locale.qnaQuestion1, answer: answers.q1),
      (
        question: locale.qnaQuestion2,
        answer: _socialScaleLabel(locale, answers.q2),
      ),
      (question: locale.qnaQuestion3, answer: answers.q3),
    ].where((row) => row.answer?.trim().isNotEmpty ?? false);

    final answerWidgets = rows.map((row) {
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              row.question,
              style: theme.textTheme.labelMedium?.copyWith(
                color: AppSemanticColors.textSecondaryFor(theme.brightness),
              ),
            ),
            Text(row.answer!.trim(), style: theme.textTheme.bodyMedium),
          ],
        ),
      );
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        ...answerWidgets,
      ],
    );
  }
}

/// Q2 is stored as the scale value "1".."5"; show its label. Older answers
/// saved as free text show unchanged.
String? _socialScaleLabel(AppLocalizations locale, String? raw) =>
    switch (raw?.trim()) {
      '1' => locale.qnaVeryPrivate,
      '2' => locale.qnaMostlyPrivate,
      '3' => locale.qnaBalanced,
      '4' => locale.qnaMostlySocial,
      '5' => locale.qnaVerySocial,
      _ => raw,
    };
