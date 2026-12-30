import 'package:flatmates_app/features/shared/presentation/flatmates_profile_grid_card.dart';
import 'package:flatmates_app/features/swipe/presentation/widgets/swipe_card_components.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_helpers.dart';

void main() {
  testWidgets('a match of 0% is never written out', (tester) async {
    await tester.pumpWidget(
      testableWidget(
        child: Material(
          child: Row(
            children: [
              const MatchPill(percentage: 0),
              SizedBox(
                width: 200,
                height: 300,
                child: FlatmatesProfileGridCard(
                  name: 'Asha',
                  location: 'Koramangala',
                  profession: 'Designer',
                  matchPercentage: 0,
                  imageUrl: null,
                  matchButtonLabel: '',
                  onTap: () {},
                  onMatchTap: null,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('0%'), findsNothing);
    expect(find.text('New'), findsNWidgets(2));
  });
}
