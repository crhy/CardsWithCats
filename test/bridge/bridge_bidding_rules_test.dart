import "package:cards_with_cats/bridge/bridge.dart";
import "package:cards_with_cats/bridge/bridge_bidding.dart";
import "package:cards_with_cats/bridge/bridge_bidding_rules.dart";
import "package:flutter_test/flutter_test.dart";
import "package:cards_with_cats/cards/card.dart";

const c = PlayingCard.cardsFromString;
const cb = ContractBid.fromString;

// The bidding-system table the bridge AI consults
// (lib/bridge/bridge_bidding_rules.dart) has no live-engine fixture: a matcher
// edit silently changes what the AI will and will not bid. This guard pins the
// shipped roster, the exported pure predicates and the two representative
// matchers, so those edits break a test instead of the table.

BiddingRule rule(String description) =>
    allBiddingRules().firstWhere((r) => r.description == description);

List<PlayerBid> bidsFrom(List<BidAction> actions) => List.generate(
      actions.length,
      (i) => PlayerBid(i % 4, actions[i]),
    );

BidRequest requestWith(List<BidAction> history) => BidRequest(
      playerIndex: 0,
      hand: const [],
      bidHistory: bidsFrom(history),
    );

void main() {
  group("allBiddingRules roster", () {
    test("Returns the exact ordered roster of conventions", () {
      expect(
        allBiddingRules().map((r) => r.description).toList(),
        equals(const [
          "Opening bid",
          "Response to opponent's opening 1-bid",
          "Response to partner's opening major 1-bid, opponent passed",
          "Response to partner's opening minor 1-bid, opponent passed",
          "Response to partner's minor opening and opponent overcall",
          "Response to partner's major opening and opponent overcall",
          "Response to partner's opening 1NT",
          "Response to Stayman after opening 1NT",
          "Response to Jacoby transfer after opening 1NT",
        ]),
      );
    });

    test("Every rule has a description, a matcher and an actions table", () {
      for (final r in allBiddingRules()) {
        expect(r.description, isNotEmpty);
        expect(r.matcher, isNotNull);
        expect(r.actions, isNotNull);
      }
    });
  });

  group("suitCountCanOpenNoTrump", () {
    test("Rejects a void or singleton in any listed suit", () {
      expect(
        suitCountCanOpenNoTrump(
            const {Suit.spades: 1, Suit.hearts: 3, Suit.diamonds: 4, Suit.clubs: 5}),
        isFalse,
      );
      expect(
        suitCountCanOpenNoTrump(
            const {Suit.spades: 0, Suit.hearts: 3, Suit.diamonds: 4, Suit.clubs: 6}),
        isFalse,
      );
    });

    test("Allows at most one doubleton", () {
      expect(
        suitCountCanOpenNoTrump(
            const {Suit.spades: 3, Suit.hearts: 3, Suit.diamonds: 3, Suit.clubs: 4}),
        isTrue,
      );
      expect(
        suitCountCanOpenNoTrump(
            const {Suit.spades: 2, Suit.hearts: 3, Suit.diamonds: 3, Suit.clubs: 5}),
        isTrue,
      );
      expect(
        suitCountCanOpenNoTrump(
            const {Suit.spades: 2, Suit.hearts: 2, Suit.diamonds: 4, Suit.clubs: 5}),
        isFalse,
      );
    });

    test("Tolerates 5-card majors and 3-card minors", () {
      expect(
        suitCountCanOpenNoTrump(
            const {Suit.spades: 5, Suit.hearts: 5, Suit.diamonds: 3, Suit.clubs: 3}),
        isTrue,
      );
    });

    test("Walks exactly the entries present, so a lone doubleton passes", () {
      expect(suitCountCanOpenNoTrump(const {}), isTrue);
      expect(suitCountCanOpenNoTrump(const {Suit.spades: 2}), isTrue);
      expect(
        suitCountCanOpenNoTrump(const {Suit.spades: 2, Suit.hearts: 2}),
        isFalse,
      );
    });
  });

  group("hasStopperInSuit", () {
    test("No card in the suit is no stopper", () {
      expect(hasStopperInSuit(c("AS KH QD"), Suit.clubs), isFalse);
      expect(hasStopperInSuit(const [], Suit.hearts), isFalse);
    });

    test("Any ace stops the suit on its own", () {
      expect(hasStopperInSuit(c("AC"), Suit.clubs), isTrue);
      expect(hasStopperInSuit(c("AH KH"), Suit.hearts), isTrue);
    });

    test("King needs a second card, queen a third, jack a fourth", () {
      expect(hasStopperInSuit(c("KH"), Suit.hearts), isFalse);
      expect(hasStopperInSuit(c("KH 2H"), Suit.hearts), isTrue);
      expect(hasStopperInSuit(c("QH 2H"), Suit.hearts), isFalse);
      expect(hasStopperInSuit(c("QH 2H 3H"), Suit.hearts), isTrue);
      expect(hasStopperInSuit(c("JH 2H 3H"), Suit.hearts), isFalse);
      expect(hasStopperInSuit(c("JH 2H 3H 4H"), Suit.hearts), isTrue);
    });

    test("Only the named suit is examined", () {
      expect(hasStopperInSuit(c("AC"), Suit.hearts), isFalse);
      expect(hasStopperInSuit(c("AS KS QS JS"), Suit.spades), isTrue);
    });
  });

  group("hasShortageInSuit", () {
    const counts = {
      Suit.spades: 5,
      Suit.hearts: 4,
      Suit.diamonds: 2,
      Suit.clubs: 2,
    };

    test("Shortage is two or fewer cards in the suit", () {
      expect(hasShortageInSuit(counts, Suit.clubs), isTrue);
      expect(hasShortageInSuit(counts, Suit.diamonds), isTrue);
      expect(hasShortageInSuit(counts, Suit.hearts), isFalse);
      expect(hasShortageInSuit(counts, Suit.spades), isFalse);
    });

    test("Void and singleton are shortages, three cards are not", () {
      expect(hasShortageInSuit(const {Suit.spades: 0}, Suit.spades), isTrue);
      expect(hasShortageInSuit(const {Suit.spades: 1}, Suit.spades), isTrue);
      expect(hasShortageInSuit(const {Suit.spades: 3}, Suit.spades), isFalse);
    });
  });

  group("hasSupportForUnbidSuits", () {
    test("Needs 4+ cards in every unbid major and 3+ in every unbid minor", () {
      expect(
        hasSupportForUnbidSuits(
            const {Suit.spades: 4, Suit.hearts: 4, Suit.diamonds: 3, Suit.clubs: 3},
            Suit.clubs),
        isTrue,
      );
      expect(
        hasSupportForUnbidSuits(
            const {Suit.spades: 3, Suit.hearts: 4, Suit.diamonds: 3, Suit.clubs: 5},
            Suit.clubs),
        isFalse,
      );
      expect(
        hasSupportForUnbidSuits(
            const {Suit.spades: 4, Suit.hearts: 4, Suit.diamonds: 2, Suit.clubs: 5},
            Suit.clubs),
        isFalse,
      );
    });

    test("The bid suit itself is exempt from the requirement", () {
      expect(
        hasSupportForUnbidSuits(
            const {Suit.spades: 4, Suit.hearts: 4, Suit.diamonds: 3, Suit.clubs: 0},
            Suit.clubs),
        isTrue,
      );
      expect(
        hasSupportForUnbidSuits(
            const {Suit.spades: 0, Suit.hearts: 4, Suit.diamonds: 3, Suit.clubs: 3},
            Suit.spades),
        isTrue,
      );
      expect(
        hasSupportForUnbidSuits(
            const {Suit.spades: 4, Suit.hearts: 0, Suit.diamonds: 3, Suit.clubs: 3},
            Suit.hearts),
        isTrue,
      );
    });

    test("All-short hands support nothing", () {
      expect(
        hasSupportForUnbidSuits(
            const {Suit.spades: 0, Suit.hearts: 0, Suit.diamonds: 0, Suit.clubs: 0},
            Suit.spades),
        isFalse,
      );
    });
  });

  group("Opening bid matcher", () {
    final matches = rule("Opening bid").matcher;

    test("Matches while every action played is a pass", () {
      expect(matches(requestWith([])), isTrue);
      expect(matches(requestWith([BidAction.pass()])), isTrue);
      expect(
        matches(requestWith([
          BidAction.pass(),
          BidAction.pass(),
          BidAction.pass(),
          BidAction.pass(),
        ])),
        isTrue,
      );
    });

    test("Stops matching after any real bid, including a double", () {
      expect(
        matches(requestWith([BidAction.pass(), BidAction.withBid(cb("1H"))])),
        isFalse,
      );
      expect(
        matches(requestWith([BidAction.withBid(cb("1NT"))])),
        isFalse,
      );
      expect(
        matches(requestWith([BidAction.pass(), BidAction.double()])),
        isFalse,
      );
    });
  });

  group("Response to opponent's opening 1-bid matcher", () {
    final matches = rule("Response to opponent's opening 1-bid").matcher;

    test("Matches a single level-1 suit opener, passes before it allowed", () {
      expect(
        matches(requestWith([BidAction.withBid(cb("1H"))])),
        isTrue,
      );
      expect(
        matches(requestWith(
          [BidAction.withBid(cb("1C"))],
        )),
        isTrue,
      );
      expect(
        matches(requestWith([
          BidAction.pass(),
          BidAction.pass(),
          BidAction.pass(),
          BidAction.withBid(cb("1S")),
        ])),
        isTrue,
      );
    });

    test("Does not match a level-1 notrump opening (no trump)", () {
      expect(matches(requestWith([BidAction.noTrump(1)])), isFalse);
    });

    test("Does not match a level-2 opening", () {
      expect(
        matches(requestWith([BidAction.withBid(cb("2H"))])),
        isFalse,
      );
    });

    test("Does not match once more than one bid has been made", () {
      expect(
        matches(requestWith(
            [BidAction.withBid(cb("1H")), BidAction.pass()])),
        isFalse,
      );
      expect(
        matches(requestWith([
          BidAction.withBid(cb("1H")),
          BidAction.withBid(cb("1S")),
        ])),
        isFalse,
      );
    });

    test("Does not match while nobody has opened", () {
      expect(matches(requestWith([])), isFalse);
      expect(
        matches(requestWith([BidAction.pass(), BidAction.pass()])),
        isFalse,
      );
    });
  });
}
