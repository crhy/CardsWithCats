import "package:flutter_test/flutter_test.dart";
import "package:cards_with_cats/cards/card.dart";
import "package:cards_with_cats/cards/trick.dart";
import "package:cards_with_cats/ohhell/ohhell.dart";

const c = PlayingCard.cardsFromString;

// A fixed deal for pointsForTricks: four players, five tricks.
// winnerCounts become [2, 2, 1, 0]; with bids [2, 0, 1, 1] that means
// player 0 and player 2 make their bid, player 1 and player 3 miss.
final List<int> bids = [2, 0, 1, 1];
final List<Trick> tricks = [
  Trick(0, c("2C 3C 4C 5C"), 0),
  Trick(0, c("6C 7C 8C 9C"), 0),
  Trick(0, c("2S 3S 4S 5S"), 1),
  Trick(0, c("6S 7S 8S 9S"), 1),
  Trick(0, c("2H 3H 4H 5H"), 2),
];

void main() {
  test("RuleSet defaults", () {
    final rules = OhHellRuleSet();
    expect(rules.numPlayers, 4);
    expect(rules.roundSequenceVariation, OhHellRoundSequenceVariation.tenToOneToTen);
    expect(rules.bidTotalCantEqualTricks, false);
    expect(rules.trickScoring, TrickScoring.onePointPerTrickAlways);
    expect(rules.pointsForSuccessfulBid, 10);
    expect(rules.trumpMethod, TrumpMethod.firstCardAfterDeal);
  });

  test("Sequence variations", () {
    final ten = OhHellRuleSet(
        roundSequenceVariation: OhHellRoundSequenceVariation.tenToOneToTen);
    expect(ten.tricksPerRoundSequenceStart, 10);
    expect(ten.tricksPerRoundSequenceEnd, 1);
    expect(ten.numRoundsInMatch, 19);
    expect(ten.pointLimit, isNull);

    final one = OhHellRuleSet(
        roundSequenceVariation: OhHellRoundSequenceVariation.oneToThirteen);
    expect(one.tricksPerRoundSequenceStart, 1);
    expect(one.tricksPerRoundSequenceEnd, 13);
    expect(one.numRoundsInMatch, 13);
    expect(one.pointLimit, isNull);

    final always = OhHellRuleSet(
        roundSequenceVariation: OhHellRoundSequenceVariation.alwaysThirteen);
    expect(always.tricksPerRoundSequenceStart, 13);
    expect(always.tricksPerRoundSequenceEnd, 13);
    expect(always.numRoundsInMatch, isNull);
    expect(always.pointLimit, 100);
  });

  test("Points: onePointPerTrickAlways", () {
    final rules = OhHellRuleSet(trickScoring: TrickScoring.onePointPerTrickAlways);
    final r = pointsForTricks(tricks, bids, [0, 0, 0, 0], rules);
    // player 0: made bid, 2 tricks
    expect(r[0].trickPoints, 2);
    expect(r[0].madeBidPoints, 10);
    expect(r[0].totalRoundPoints, 12);
    // player 1: missed bid, 2 tricks (still scored)
    expect(r[1].trickPoints, 2);
    expect(r[1].madeBidPoints, 0);
    expect(r[1].totalRoundPoints, 2);
    // player 2: made bid, 1 trick
    expect(r[2].trickPoints, 1);
    expect(r[2].madeBidPoints, 10);
    expect(r[2].totalRoundPoints, 11);
    // player 3: missed bid, 0 tricks
    expect(r[3].trickPoints, 0);
    expect(r[3].madeBidPoints, 0);
    expect(r[3].totalRoundPoints, 0);
  });

  test("Points: onePointPerTrickSuccessfulBidOnly", () {
    final rules = OhHellRuleSet(
        trickScoring: TrickScoring.onePointPerTrickSuccessfulBidOnly);
    final r = pointsForTricks(tricks, bids, [0, 0, 0, 0], rules);
    // player 0: made bid -> trick points count
    expect(r[0].trickPoints, 2);
    expect(r[0].madeBidPoints, 10);
    expect(r[0].totalRoundPoints, 12);
    // player 1: missed bid -> no trick points
    expect(r[1].trickPoints, 0);
    expect(r[1].madeBidPoints, 0);
    expect(r[1].totalRoundPoints, 0);
    // player 2: made bid -> trick points count
    expect(r[2].trickPoints, 1);
    expect(r[2].madeBidPoints, 10);
    expect(r[2].totalRoundPoints, 11);
    // player 3: missed bid -> nothing
    expect(r[3].trickPoints, 0);
    expect(r[3].madeBidPoints, 0);
    expect(r[3].totalRoundPoints, 0);
  });

  test("Points: noPointsPerTrick", () {
    final rules = OhHellRuleSet(trickScoring: TrickScoring.noPointsPerTrick);
    final r = pointsForTricks(tricks, bids, [0, 0, 0, 0], rules);
    // player 0: made bid -> only the bid bonus
    expect(r[0].trickPoints, 0);
    expect(r[0].madeBidPoints, 10);
    expect(r[0].totalRoundPoints, 10);
    // player 1: missed bid -> nothing
    expect(r[1].trickPoints, 0);
    expect(r[1].madeBidPoints, 0);
    expect(r[1].totalRoundPoints, 0);
    // player 2: made bid -> only the bid bonus
    expect(r[2].trickPoints, 0);
    expect(r[2].madeBidPoints, 10);
    expect(r[2].totalRoundPoints, 10);
    // player 3: missed bid -> nothing
    expect(r[3].trickPoints, 0);
    expect(r[3].madeBidPoints, 0);
    expect(r[3].totalRoundPoints, 0);
  });

  test("Points: successful-bid constant is read, not hardcoded", () {
    // Custom pointsForSuccessfulBid (25) must flow through the made-bid bonus.
    final rules = OhHellRuleSet(
      trickScoring: TrickScoring.onePointPerTrickAlways,
      pointsForSuccessfulBid: 25,
    );
    final r = pointsForTricks(tricks, bids, [0, 0, 0, 0], rules);
    // player 0: made bid -> bonus uses the custom value
    expect(r[0].trickPoints, 2);
    expect(r[0].madeBidPoints, 25);
    expect(r[0].totalRoundPoints, 27);
    // player 1: missed bid -> no bonus
    expect(r[1].trickPoints, 2);
    expect(r[1].madeBidPoints, 0);
    expect(r[1].totalRoundPoints, 2);
  });

  test("Legal plays: empty lead, follow suit, free", () {
    final rules = OhHellRuleSet();
    final hand = c("AS KH 2C 4C");
    // Empty lead -> whole hand.
    expect(legalPlays(hand, TrickInProgress(0), [], rules), c("AS KH 2C 4C"));
    // Follow suit when possible.
    final heartLead = TrickInProgress(0, c("QH"));
    expect(legalPlays(hand, heartLead, [], rules), c("KH"));
    // No card of the led suit -> whole hand (free).
    final diamondLead = TrickInProgress(0, c("QD"));
    expect(legalPlays(hand, diamondLead, [], rules), c("AS KH 2C 4C"));
  });

  test("RuleSet toJson/fromJson round-trip", () {
    final rules = OhHellRuleSet(
      numPlayers: 5,
      roundSequenceVariation: OhHellRoundSequenceVariation.alwaysThirteen,
      bidTotalCantEqualTricks: true,
      trickScoring: TrickScoring.noPointsPerTrick,
      pointsForSuccessfulBid: 7,
      trumpMethod: TrumpMethod.dealerLastCard,
    );
    final rt = OhHellRuleSet.fromJson(rules.toJson());
    expect(rt.numPlayers, 5);
    expect(rt.roundSequenceVariation, OhHellRoundSequenceVariation.alwaysThirteen);
    expect(rt.bidTotalCantEqualTricks, true);
    expect(rt.trickScoring, TrickScoring.noPointsPerTrick);
    expect(rt.pointsForSuccessfulBid, 7);
    expect(rt.trumpMethod, TrumpMethod.dealerLastCard);
  });

  test("RuleSet copy preserves all six fields", () {
    final rules = OhHellRuleSet(
      numPlayers: 6,
      roundSequenceVariation: OhHellRoundSequenceVariation.oneToThirteen,
      bidTotalCantEqualTricks: true,
      trickScoring: TrickScoring.onePointPerTrickSuccessfulBidOnly,
      pointsForSuccessfulBid: 42,
      trumpMethod: TrumpMethod.dealerLastCard,
    );
    final cp = rules.copy();
    expect(cp.numPlayers, 6);
    expect(cp.roundSequenceVariation, OhHellRoundSequenceVariation.oneToThirteen);
    expect(cp.bidTotalCantEqualTricks, true);
    expect(cp.trickScoring, TrickScoring.onePointPerTrickSuccessfulBidOnly);
    expect(cp.pointsForSuccessfulBid, 42);
    expect(cp.trumpMethod, TrumpMethod.dealerLastCard);
  });
}
