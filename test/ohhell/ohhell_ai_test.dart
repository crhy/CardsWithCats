import 'dart:math';

import "package:flutter_test/flutter_test.dart";
import 'package:cards_with_cats/cards/card.dart';
import 'package:cards_with_cats/cards/trick.dart';
import 'package:cards_with_cats/ohhell/ohhell.dart';
import 'package:cards_with_cats/ohhell/ohhell_ai.dart';

const c = PlayingCard.cardsFromString;

// A fixed mid-round state: four players, one trick already taken and one card
// on the table. The dealer (3) led the first trick, so dealerIndex() is 3, and
// player 1 is the next to act.
OhHellRound fixedRound(OhHellRuleSet rules) => OhHellRound()
  ..rules = rules
  ..status = OhHellRoundStatus.playing
  ..players = [
    OhHellPlayer(c("AS KS QS"), bid: 2),
    OhHellPlayer(c("9S 8S 7S"), bid: 1),
    OhHellPlayer(c("6H 5H 4H"), bid: 0),
    OhHellPlayer(c("3H 2H AC"), bid: 1),
  ]
  ..numCardsPerPlayer = 3
  ..initialScores = [10, 20, 30, 40]
  ..dealer = 3
  ..trumpCard = c("7C")[0]
  ..currentTrick = TrickInProgress(0, c("6C"))
  ..previousTricks = [Trick(0, c("2C 3C 4C 5C"), 2)];

BidRequest bidRequest(OhHellRuleSet rules, List<PlayingCard> hand, {List<int> otherBids = const [1]}) =>
    BidRequest(
      rules: rules,
      scoresBeforeRound: [0, 0, 0, 0],
      otherBids: otherBids,
      trumpCard: c("7C")[0],
      dealerHasTrumpCard: false,
      hand: hand,
    );

void main() {
  final rules = OhHellRuleSet();

  group("BidRequest contract", () {
    test("fields are the inputs the bid functions read", () {
      final req = bidRequest(rules, c("AS KS QS"));
      expect(identical(req.rules, rules), true);
      expect(req.scoresBeforeRound, [0, 0, 0, 0]);
      expect(req.otherBids, [1]);
      expect(req.trumpCard, c("7C")[0]);
      expect(req.dealerHasTrumpCard, false);
      expect(req.hand, c("AS KS QS"));
      // The bid functions index these directly, so their lengths matter.
      expect(req.rules.numPlayers, 4);
      expect(req.hand.length, 3);
      expect(req.otherBids.length, 1);
    });

    test("dealerHasTrumpCard is carried, not computed", () {
      final withTrump = bidRequest(rules, c("AS KS QS"), otherBids: [1, 2, 0]);
      expect(withTrump.dealerHasTrumpCard, false);
      final req = BidRequest(
        rules: rules,
        scoresBeforeRound: [10, 20, 30, 40],
        otherBids: [1, 2, 0],
        trumpCard: c("7C")[0],
        dealerHasTrumpCard: true,
        hand: c("AS KS QS"),
      );
      expect(req.dealerHasTrumpCard, true);
      expect(req.otherBids.length, 3);
    });
  });

  group("CardToPlayRequest contract", () {
    test("fromRound copies the round into the request", () {
      final req = CardToPlayRequest.fromRound(fixedRound(rules));
      expect(req.currentPlayerIndex(), 1);
      expect(req.dealerIndex(), 3);
      // One trick played plus the three cards still in the acting player's hand.
      expect(req.numInitialCards(), 4);
      expect(req.numInitialCards(), req.previousTricks.length + req.hand.length);
      expect(req.hand, c("9S 8S 7S"));
      expect(req.previousTricks.length, 1);
      expect(req.currentTrick.cards, c("6C"));
      expect(req.bids, [2, 1, 0, 1]);
      expect(req.scoresBeforeRound, [10, 20, 30, 40]);
      expect(req.trumpCard, c("7C")[0]);
      expect(req.dealerHasTrumpCard, false);
      // Oh Hell follows suit only; player 1 is out of clubs, so all are legal.
      expect(req.legalPlays(), c("9S 8S 7S"));
    });

    test("fromRound deep-copies, fromRoundWithSharedReferences aliases", () {
      final roundCopy = fixedRound(rules);
      final copied = CardToPlayRequest.fromRound(roundCopy);
      expect(identical(copied.rules, roundCopy.rules), false);
      expect(copied.rules.numPlayers, roundCopy.rules.numPlayers);
      copied.hand.removeAt(0);
      expect(roundCopy.players[1].hand, c("9S 8S 7S"));

      final roundShared = fixedRound(rules);
      final shared = CardToPlayRequest.fromRoundWithSharedReferences(roundShared);
      expect(identical(shared.rules, roundShared.rules), true);
      expect(identical(shared.scoresBeforeRound, roundShared.initialScores), true);
      expect(shared.currentPlayerIndex(), 1);
      expect(shared.dealerIndex(), 3);
      expect(shared.numInitialCards(), 4);
      shared.hand.removeAt(0);
      // The request holds the round's own list, so the round moved with it.
      expect(roundShared.players[1].hand, c("8S 7S"));
    });

    test("hasCardBeenPlayed sees the table and the taken tricks", () {
      final req = CardToPlayRequest.fromRound(fixedRound(rules));
      expect(req.hasCardBeenPlayed(c("6C")[0]), true); // on the table now
      expect(req.hasCardBeenPlayed(c("2C")[0]), true); // in the taken trick
      expect(req.hasCardBeenPlayed(c("5C")[0]), true);
      expect(req.hasCardBeenPlayed(c("AS")[0]), false); // never played
      expect(req.hasCardBeenPlayed(c("9S")[0]), false); // still in the hand
    });

    test("isCardKnown covers hand, tricks and the exposed trump card", () {
      final req = CardToPlayRequest.fromRound(fixedRound(rules));
      expect(req.isCardKnown(c("9S")[0]), true); // own hand
      expect(req.isCardKnown(c("2C")[0]), true); // already played
      expect(req.isCardKnown(c("7C")[0]), true); // the trump card is visible
      expect(req.isCardKnown(c("AS")[0]), false); // unseen and unplayed
      expect(req.isCardKnown(c("KD")[0]), false);
    });
  });

  group("Bidding", () {
    test("chooseBidFixed is deterministic for identical inputs", () {
      final req = bidRequest(rules, c("AS KS QS JS 9S 8S 7S 6S 5S"));
      expect(chooseBidFixed(req), 2);
      expect(chooseBidFixed(req), chooseBidFixed(req));
      // Measured: hand size divided by four, rounded half up.
      expect(chooseBidFixed(bidRequest(rules, c("AS KS QS"))), 1);
      expect(chooseBidFixed(bidRequest(rules, c("AS KS QS JS 9S 8S 7S 6S 5S 5H 5D 5C"))), 3);
      expect(
          chooseBidFixed(bidRequest(
              rules, c("AS KS QS JS 9S 8S 7S 6S 5S 5H 5D 5C 4C"))),
          3);
    });

    test("chooseBid is reproducible for the same seed", () {
      final req = bidRequest(rules, c("AS KS QS"));
      final bid42a = chooseBid(req, Random(42));
      final bid42b = chooseBid(req, Random(42));
      expect(bid42a, bid42b);
      // Measured pin of the seeded rollout path (20 deals x 20 rollouts).
      expect(bid42a, 1);
      expect(bid42a, inInclusiveRange(0, req.hand.length));
      // A different seed changes the estimate, so the guard is not vacuous.
      expect(chooseBid(req, Random(43)), 0);
    });
  });

  group("Match equity", () {
    test("equity is the share of the total score", () {
      expect(matchEquityForScores([10, 20, 30, 40], 0, rules), 0.1);
      expect(matchEquityForScores([10, 20, 30, 40], 2, rules), 0.3);
      expect(matchEquityForScores([10, 20, 30, 40], 3, rules), 0.4);
      // Sum of the four players' equities is exactly one.
      final sum = [0, 1, 2, 3]
          .map((p) => matchEquityForScores([10, 20, 30, 40], p, rules))
          .reduce((a, b) => a + b);
      expect(sum, closeTo(1.0, 1e-12));
    });

    test("measured: a constant offset shifts equity toward 1/numPlayers", () {
      // The shipped equity is scores[p] / sum(scores), so adding a constant to
      // every score is NOT identity: measured 0.10 -> 0.125 for the below-average
      // player 0 and 0.30 -> 0.2916.. for the above-average player 2.
      expect(matchEquityForScores([15, 25, 35, 45], 0, rules), 0.125);
      expect(matchEquityForScores([15, 25, 35, 45], 2, rules), closeTo(7.0 / 24.0, 1e-12));
      expect(matchEquityForScores([15, 25, 35, 45], 0, rules),
          greaterThan(matchEquityForScores([10, 20, 30, 40], 0, rules)));
      expect(matchEquityForScores([15, 25, 35, 45], 2, rules),
          lessThan(matchEquityForScores([10, 20, 30, 40], 2, rules)));
    });

    test("rules are ignored by the shipped equity, scores all zero divides to NaN", () {
      final otherRules = OhHellRuleSet(numPlayers: 4, pointsForSuccessfulBid: 99);
      expect(matchEquityForScores([10, 20, 30, 40], 1, otherRules),
          matchEquityForScores([10, 20, 30, 40], 1, rules));
      expect(matchEquityForScores([0, 0, 0, 0], 0, rules).isNaN, true);
    });
  });
}
