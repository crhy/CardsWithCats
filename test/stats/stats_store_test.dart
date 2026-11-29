import "package:flutter_test/flutter_test.dart";
import "package:cards_with_cats/hearts/hearts_stats.dart";
import "package:cards_with_cats/ohhell/ohhell_stats.dart";
import "package:cards_with_cats/spades/spades_stats.dart";
import "package:cards_with_cats/stats/stats_store.dart";

// Distinctive populated fixtures (not the empty defaults) so a wrong store's
// value can never accidentally match an empty one.
HeartsStats populatedHearts() => HeartsStats(
      numMatches: 7,
      matchesWon: 2,
      matchesTied: 1,
      totalMatchPointsTaken: 96,
      numRounds: 12,
      numRoundsWithJdRule: 4,
      totalRoundPointsTakenWithoutJdRule: 26,
      totalRoundPointsTakenWithJdRule: 12,
      numQsTaken: 3,
      numJdTaken: 1,
      numMoonShoots: 2,
      numOpponentMoonShoots: 5,
    );

SpadesStats populatedSpades() => SpadesStats(
      numMatches: 11,
      matchesWon: 4,
      matchesTied: 1,
      totalMatchPoints: 1200,
      numBagPenalties: 2,
      numRounds: 30,
      numRoundsWithBagsEnabled: 20,
      totalRoundPoints: 900,
      numBidsAttempted: 28,
      numBidsMade: 19,
      totalBids: 88,
      totalBagsTaken: 14,
      numNilBidsAttempted: 3,
      numNilBidsMade: 1,
      totalOpponentMatchPoints: 1100,
      totalOpponentRoundPoints: 850,
      numOpponentBidsAttempted: 27,
      numOpponentBidsMade: 16,
      totalOpponentBids: 80,
      totalOpponentBagsTaken: 12,
      numOpponentNilBidsAttempted: 2,
      numOpponentNilBidsMade: 1,
    );

OhHellStats populatedOhHell() => OhHellStats(
      numMatches: 5,
      matchesWon: 2,
      matchesTied: 1,
      numRounds: 18,
      numBidsMade: 11,
    );

void main() {
  // The six-member contract is pinned through the abstract StatsStore type, so
  // InMemoryStatsStore must implement all six async members (read/write x3).
  test("InMemoryStatsStore honours the six-member StatsStore contract", () async {
    final StatsStore store = InMemoryStatsStore();
    expect(await store.readHeartsStats(), isNotNull);
    expect(await store.readSpadesStats(), isNotNull);
    expect(await store.readOhHellStats(), isNotNull);
    await store.writeHeartsStats(populatedHearts());
    await store.writeSpadesStats(populatedSpades());
    await store.writeOhHellStats(populatedOhHell());
    expect(await store.readHeartsStats(), isNotNull);
    expect(await store.readSpadesStats(), isNotNull);
    expect(await store.readOhHellStats(), isNotNull);
  });

  test("before any write each read* returns the matching EMPTY object, not null", () async {
    final store = InMemoryStatsStore();
    final h = await store.readHeartsStats();
    final s = await store.readSpadesStats();
    final o = await store.readOhHellStats();

    expect(h, isNotNull);
    expect(h!.numMatches, 0);
    expect(h.matchesWon, 0);
    expect(h.matchesTied, 0);
    expect(h.numMoonShoots, 0);

    expect(s, isNotNull);
    expect(s!.numMatches, 0);
    expect(s.matchesWon, 0);
    expect(s.totalBagsTaken, 0);

    expect(o, isNotNull);
    expect(o!.numMatches, 0);
    expect(o.numRounds, 0);
    expect(o.numBidsMade, 0);
  });

  test("write then read returns the written value", () async {
    final store = InMemoryStatsStore();

    await store.writeHeartsStats(populatedHearts());
    final h = await store.readHeartsStats();
    expect(h!.toJson(), populatedHearts().toJson());

    await store.writeSpadesStats(populatedSpades());
    final s = await store.readSpadesStats();
    expect(s!.toJson(), populatedSpades().toJson());

    await store.writeOhHellStats(populatedOhHell());
    final o = await store.readOhHellStats();
    expect(o!.toJson(), populatedOhHell().toJson());
  });

  test("the three stores do not cross-talk", () async {
    final store = InMemoryStatsStore();

    // Writing hearts leaves spades and Oh Hell at their empty defaults.
    await store.writeHeartsStats(populatedHearts());
    expect((await store.readSpadesStats())!.numMatches, 0);
    expect((await store.readOhHellStats())!.numMatches, 0);

    // Writing spades leaves hearts and Oh Hell untouched.
    await store.writeSpadesStats(populatedSpades());
    expect((await store.readHeartsStats())!.numMatches, 7);
    expect((await store.readOhHellStats())!.numMatches, 0);

    // Writing Oh Hell leaves hearts and spades untouched.
    await store.writeOhHellStats(populatedOhHell());
    expect((await store.readHeartsStats())!.numMatches, 7);
    expect((await store.readSpadesStats())!.numMatches, 11);
    expect((await store.readOhHellStats())!.numMatches, 5);
  });
}
