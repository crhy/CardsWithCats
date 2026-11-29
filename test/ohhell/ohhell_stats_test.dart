import "package:flutter_test/flutter_test.dart";
import "package:cards_with_cats/ohhell/ohhell_stats.dart";

void main() {
  test("Stats empty", () {
    final e = OhHellStats.empty();
    expect(e.numMatches, 0);
    expect(e.matchesWon, 0);
    expect(e.matchesTied, 0);
    expect(e.numRounds, 0);
    expect(e.numBidsMade, 0);
  });

  test("Stats toJson/fromJson round-trip", () {
    final s = OhHellStats(
      numMatches: 3,
      matchesWon: 1,
      matchesTied: 2,
      numRounds: 4,
      numBidsMade: 5,
    );
    final rt = OhHellStats.fromJson(s.toJson());
    expect(rt.numMatches, 3);
    expect(rt.matchesWon, 1);
    expect(rt.matchesTied, 2);
    expect(rt.numRounds, 4);
    expect(rt.numBidsMade, 5);
  });

  test("Stats toJson carries the version marker", () {
    final s = OhHellStats(
      numMatches: 2,
      matchesWon: 1,
      matchesTied: 1,
      numRounds: 7,
      numBidsMade: 9,
    );
    expect(s.toJson()["__version__"], 1);
  });
}
