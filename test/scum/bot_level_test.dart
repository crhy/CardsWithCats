import 'dart:math';

import 'package:cards_with_cats/bot_level.dart';
import 'package:cards_with_cats/cards/card.dart';
import 'package:cards_with_cats/common_ui.dart';
import 'package:cards_with_cats/scum/scum.dart';
import 'package:cards_with_cats/scum/scum_ai.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ScumPlayRequest leadWith(String cards) => ScumPlayRequest(
      rules: ScumRuleSet(),
      hand: PlayingCard.cardsFromString(cards),
      seatOrder: [0, 1, 2, 3],
      scores: [0, 0, 0, 0],
      handCounts: [cards.split(' ').length, 5, 5, 5],
      seenCards: {},
      playerIndex: 0,
      currentTrick: ScumTrick(0),
    );

/// Cards led over many seeds, as "rank x count" strings.
Set<String> leads(String hand, BotLevel level) => {
      for (var seed = 0; seed < 200; seed++)
        PlayingCard.stringFromCards(chooseScumPlayAtLevel(leadWith(hand), Random(seed), level)),
    };

void main() {
  test('unknown or missing saved levels fall back to the default', () {
    expect(BotLevel.fromName(null), BotLevel.medium);
    expect(BotLevel.fromName('impossible'), BotLevel.medium);
    for (final level in BotLevel.values) {
      expect(BotLevel.fromName(level.name), level);
    }
  });

  test('easier cats vary their play more than Hard ones, always leading a legal set', () {
    const hand = '3C 5D 7H 9S JC KD AS';
    expect(leads(hand, BotLevel.easy).length, greaterThan(leads(hand, BotLevel.hard).length));
    expect(leads(hand, BotLevel.easy), isNot(contains('')));
  });

  test('a cat that can go out does so at every level', () {
    for (final level in BotLevel.values) {
      expect(leads('4C 4D', level).every((play) => play.split(' ').length == 2), isTrue);
    }
  });

  testWidgets('the difficulty menu offers every level and reports the choice', (tester) async {
    BotLevel? chosen;
    await tester.pumpWidget(MaterialApp(
        home: Material(
            child: BotLevelDropdown(
                level: BotLevel.medium, onChanged: (level) => chosen = level, textStyle: const TextStyle()))));
    await tester.tap(find.text('Medium'));
    await tester.pumpAndSettle();
    expect(find.text('Hard'), findsWidgets);
    await tester.tap(find.text('Easy').last);
    await tester.pumpAndSettle();
    expect(chosen, BotLevel.easy);
  });
}
