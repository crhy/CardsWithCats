import "package:flutter_test/flutter_test.dart";
import "package:cards_with_cats/bridge/hand_estimate.dart";
import "package:cards_with_cats/bridge/utils.dart";
import "package:cards_with_cats/cards/card.dart";

const cardsFrom = PlayingCard.cardsFromString;

void main() {
  group("Range.shortString", () {
    test("Open and bounded ranges print their bounds", () {
      expect(const Range().shortString(), "any");
      expect(const Range(high: 10).shortString(), "<=10");
      expect(const Range(low: 6).shortString(), ">=6");
      expect(const Range(low: 6, high: 10).shortString(), "6-10");
      expect(const Range(low: 0, high: 0).shortString(), "0-0");
    });
  });

  group("Range equality", () {
    test("Ranges compare on (low, high)", () {
      expect(const Range(low: 1, high: 2), const Range(low: 1, high: 2));
      expect(const Range(), const Range());
      expect(const Range(low: 1), const Range(low: 1));
      expect(const Range(low: 1) == const Range(low: 1, high: 2), isFalse);
      expect(const Range(low: 1, high: 2) == const Range(high: 2), isFalse);
      expect(const Range(low: 1, high: 2) == const Range(low: 1), isFalse);
      expect(const Range() == "any", isFalse);
    });

    test("Hash codes match on (low, high)", () {
      expect(const Range(low: 1, high: 2).hashCode, Object.hash(1, 2));
      expect(const Range().hashCode, Object.hash(null, null));
      expect(const Range(low: 6).hashCode, Object.hash(6, null));
      expect(const Range(high: 10).hashCode, Object.hash(null, 10));
      expect(const Range(low: 6, high: 6).hashCode,
          const Range(low: 6, high: 6).hashCode);
    });
  });

  group("Range.contains", () {
    test("Bounded range includes only its bounds", () {
      const r = Range(low: 6, high: 10);
      expect(r.contains(6), isTrue);
      expect(r.contains(10), isTrue);
      expect(r.contains(5), isFalse);
      expect(r.contains(11), isFalse);
    });

    test("Open ranges only bound one side", () {
      expect(const Range(low: 6).contains(5), isFalse);
      expect(const Range(low: 6).contains(1000), isTrue);
      expect(const Range(high: 10).contains(-1), isTrue);
      expect(const Range(high: 10).contains(11), isFalse);
      expect(const Range().contains(0), isTrue);
      expect(const Range().contains(-42), isTrue);
    });
  });

  group("Range.combine", () {
    test("Both bounds clamp to the intersection", () {
      expect(
          const Range(low: 2, high: 8).combine(const Range(low: 5, high: 12)),
          const Range(low: 5, high: 8));
    });

    test("Null bounds fall back to the other range", () {
      expect(const Range(high: 8).combine(const Range(low: 5, high: 12)),
          const Range(low: 5, high: 8));
      expect(const Range(low: 2, high: 8).combine(const Range(high: 12)),
          const Range(low: 2, high: 8));
      expect(const Range(low: 2).combine(const Range(low: 5)),
          const Range(low: 5));
      expect(const Range(low: 2).combine(const Range()), const Range(low: 2));
    });

    test("Combining with null keeps this range", () {
      expect(const Range(low: 2, high: 8).combine(null),
          const Range(low: 2, high: 8));
    });
  });

  group("Range.isDisjointWith", () {
    test("Strictly separated ranges are disjoint", () {
      expect(const Range(low: 1, high: 3).isDisjointWith(const Range(low: 5, high: 7)), isTrue);
      expect(const Range(low: 5, high: 7).isDisjointWith(const Range(low: 1, high: 3)), isTrue);
    });

    test("Overlapping or open ranges are not disjoint", () {
      expect(const Range(low: 1, high: 6).isDisjointWith(const Range(low: 5, high: 7)), isFalse);
      expect(const Range(low: 1, high: 3).isDisjointWith(const Range(low: 3, high: 7)), isFalse);
      expect(const Range(high: 3).isDisjointWith(const Range(high: 7)), isFalse);
      expect(const Range(low: 1).isDisjointWith(const Range(low: 5)), isFalse);
      expect(const Range().isDisjointWith(const Range(low: 1, high: 3)), isFalse);
    });
  });

  group("Range.combineOrReplace", () {
    test("Disjoint inputs replace with the other range", () {
      expect(
          const Range(low: 1, high: 3)
              .combineOrReplace(const Range(low: 5, high: 7)),
          const Range(low: 5, high: 7));
    });

    test("Overlapping inputs combine", () {
      expect(
          const Range(low: 1, high: 6)
              .combineOrReplace(const Range(low: 5, high: 7)),
          const Range(low: 5, high: 6));
    });

    test("Null input keeps this range", () {
      expect(const Range(low: 1, high: 3).combineOrReplace(null),
          const Range(low: 1, high: 3));
    });
  });

  group("Range.plusConstant", () {
    test("Shifts both bounds, null low becomes n", () {
      expect(const Range(low: 2, high: 8).plusConstant(3),
          const Range(low: 5, high: 11));
      expect(const Range(high: 8).plusConstant(3), const Range(low: 3, high: 11));
      expect(const Range(low: 2).plusConstant(3), const Range(low: 5));
      expect(const Range().plusConstant(3), const Range(low: 3));
    });
  });

  group("HandEstimate.create", () {
    test("Fills every omitted suit with the default range", () {
      final est = HandEstimate.create(
        suitLengthRanges: {Suit.spades: const Range(low: 4)},
      );
      expect(est.suitLengthRanges.length, 4);
      expect(est.suitLengthRanges[Suit.spades], const Range(low: 4));
      expect(est.suitLengthRanges[Suit.hearts], const Range());
      expect(est.suitLengthRanges[Suit.diamonds], const Range());
      expect(est.suitLengthRanges[Suit.clubs], const Range());
      expect(est.suitLengthRanges.keys.toSet(), Suit.values.toSet());
    });

    test("Defaults are an open point range and no bonus", () {
      final est = HandEstimate.create();
      expect(est.pointRange, const Range());
      expect(est.pointBonusType, HandPointBonusType.none);
      expect(est.suitLengthRanges.length, 4);
    });
  });

  group("HandEstimate.toString", () {
    test("Prints points then S H D C short strings", () {
      final est = HandEstimate.create(
        pointRange: const Range(low: 12, high: 14),
        suitLengthRanges: {
          Suit.spades: const Range(low: 5),
          Suit.hearts: const Range(high: 2),
          Suit.diamonds: const Range(low: 3, high: 4),
          Suit.clubs: const Range(),
        },
      );
      expect(est.toString(),
          "Points: 12-14 S:>=5 H:<=2 D:3-4 C:any");
    });
  });

  group("HandEstimate.matches", () {
    // AS KH QD JC 7C 3D 5H: 4+3+2+1 = 10 high-card points.
    final hand = cardsFrom("AS KH QD JC 7C 3D 5H");
    const counts = {
      Suit.spades: 1,
      Suit.hearts: 2,
      Suit.diamonds: 2,
      Suit.clubs: 2,
    };

    test("Matching hand fits point range and suit lengths", () {
      final est = HandEstimate.create(
        pointRange: const Range(low: 10, high: 12),
        suitLengthRanges: {Suit.spades: const Range(low: 1, high: 3)},
      );
      expect(est.matches(hand, counts), isTrue);
    });

    test("Points outside the range do not match", () {
      final est = HandEstimate.create(pointRange: const Range(low: 11, high: 12));
      expect(est.matches(hand, counts), isFalse);
    });

    test("Suit length outside its range does not match", () {
      final est = HandEstimate.create(
        pointRange: const Range(low: 10, high: 12),
        suitLengthRanges: {Suit.spades: const Range(low: 2, high: 4)},
      );
      expect(est.matches(hand, counts), isFalse);
    });

    test("suitLength bonus adds length points to the total", () {
      // AS KS QS JS 9S KH QD JC: 4+3+2+1+0+3+2+1 = 16 HCP,
      // plus 1 length point for the fifth spade = 17.
      final hand = cardsFrom("AS KS QS JS 9S KH QD JC");
      const counts = {
        Suit.spades: 5,
        Suit.hearts: 1,
        Suit.diamonds: 1,
        Suit.clubs: 1,
      };
      final est = HandEstimate.create(
        pointRange: const Range(low: 17, high: 17),
        suitLengthRanges: {Suit.spades: const Range(low: 5, high: 5)},
        pointBonusType: HandPointBonusType.suitLength,
      );
      expect(est.matches(hand, counts), isTrue);
      // Without the bonus the same estimate rejects the 16-point hand.
      final noBonus = HandEstimate.create(
        pointRange: const Range(low: 17, high: 17),
        suitLengthRanges: {Suit.spades: const Range(low: 5, high: 5)},
      );
      expect(noBonus.matches(hand, counts), isFalse);
    });
  });

  group("HandEstimate.combineOrReplace", () {
    test("Folds point and suit ranges through Range.combineOrReplace", () {
      final e1 = HandEstimate.create(
        pointRange: const Range(low: 10, high: 14),
        suitLengthRanges: {
          Suit.spades: const Range(low: 2, high: 4),
          Suit.hearts: const Range(low: 3, high: 5),
          Suit.diamonds: const Range(high: 2),
          Suit.clubs: const Range(low: 3),
        },
      );
      final e2 = HandEstimate.create(
        pointRange: const Range(low: 12, high: 16),
        suitLengthRanges: {
          Suit.spades: const Range(low: 3, high: 6),
          Suit.hearts: const Range(low: 7, high: 9),
          Suit.diamonds: const Range(high: 3),
          Suit.clubs: const Range(low: 1, high: 4),
        },
      );
      final combined = e1.combineOrReplace(e2);
      // Points (10-14)x(12-16) overlap -> (12-14); spades (2-4)x(3-6) -> (3-4);
      // hearts (3-5) vs (7-9) disjoint -> other; diamonds open-high min(2,3) -> 2;
      // clubs (3-any)x(1-4) -> (3-4). Rebuilt via create: no point bonus.
      expect(combined.pointRange, const Range(low: 12, high: 14));
      expect(combined.suitLengthRanges[Suit.spades], const Range(low: 3, high: 4));
      expect(combined.suitLengthRanges[Suit.hearts], const Range(low: 7, high: 9));
      expect(combined.suitLengthRanges[Suit.diamonds], const Range(high: 2));
      expect(combined.suitLengthRanges[Suit.clubs], const Range(low: 3, high: 4));
      expect(combined.pointBonusType, HandPointBonusType.none);
    });
  });

  group("bridge utils helpers", () {
    test("highCardPoints counts aces through jacks", () {
      expect(highCardPoints(cardsFrom("AS KH QD JC 2D 3C")), 10);
      expect(highCardPoints(cardsFrom("AS KH QD JC 2H 3H 4H")), 10);
      expect(highCardPoints(cardsFrom("2C 3C 4C 5C")), 0);
    });

    test("lengthPointsForSuitCounts scores suits beyond four", () {
      expect(
          lengthPointsForSuitCounts({
            Suit.spades: 5,
            Suit.hearts: 4,
            Suit.diamonds: 2,
            Suit.clubs: 7,
          }),
          4);
      expect(
          lengthPointsForSuitCounts({
            Suit.spades: 1,
            Suit.hearts: 1,
            Suit.diamonds: 1,
            Suit.clubs: 1,
          }),
          0);
    });
  });
}
