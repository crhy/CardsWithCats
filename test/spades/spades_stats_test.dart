import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:cards_with_cats/cards/trick.dart';
import 'package:cards_with_cats/spades/spades.dart';
import 'package:cards_with_cats/spades/spades_stats.dart';

// Hand-built stats with a distinct non-zero value per field, used to prove
// toJson/fromJson fidelity and that the update paths only touch the fields they
// should.
SpadesStats fullBase() => SpadesStats(
      numMatches: 7, matchesWon: 5, matchesTied: 3, totalMatchPoints: 11, numBagPenalties: 13,
      numRounds: 17, numRoundsWithBagsEnabled: 19, totalRoundPoints: 23,
      numBidsAttempted: 29, numBidsMade: 31, totalBids: 37, totalBagsTaken: 41,
      numNilBidsAttempted: 43, numNilBidsMade: 47,
      totalOpponentMatchPoints: 53, totalOpponentRoundPoints: 59,
      numOpponentBidsAttempted: 61, numOpponentBidsMade: 67, totalOpponentBids: 71,
      totalOpponentBagsTaken: 73, numOpponentNilBidsAttempted: 79, numOpponentNilBidsMade: 83,
    );

Map<String, dynamic> rulesJson() => {
      "numPlayers": 4, "numTeams": 2, "removedCards": "", "pointLimit": 500,
      "spadeLeading": "always", "penalizeBags": true,
    };

Map<String, dynamic> finishedRoundJson() => {
      "rules": rulesJson(),
      "status": "playing",
      "players": [
        {"hand": "", "bid": 4},
        {"hand": "", "bid": 3},
        {"hand": "", "bid": 2},
        {"hand": "", "bid": 2},
      ],
      "initialScores": [101, 209],
      "dealer": 2,
      "currentTrick": {"leader": 0, "cards": ""},
      "previousTricks": [
        {"leader": 3, "cards": "4S 9S QS 5S", "winner": 1},
        {"leader": 1, "cards": "2D AD 7D 6D", "winner": 2},
        {"leader": 2, "cards": "AH 9H 3H 7H", "winner": 2},
        {"leader": 2, "cards": "KC 9C 3C AC", "winner": 1},
        {"leader": 1, "cards": "AS TS 8S 6S", "winner": 1},
        {"leader": 1, "cards": "9D JD 4D 3D", "winner": 2},
        {"leader": 2, "cards": "5D TC KD TD", "winner": 0},
        {"leader": 0, "cards": "2C 4C 6C JC", "winner": 3},
        {"leader": 3, "cards": "4H QH TH 8H", "winner": 0},
        {"leader": 0, "cards": "KH 2S 6H 5H", "winner": 1},
        {"leader": 1, "cards": "3S 8D 7S JS", "winner": 0},
        {"leader": 0, "cards": "KS 5C QC 8C", "winner": 0},
        {"leader": 0, "cards": "7C QD JH 2H", "winner": 0},
      ],
    };

Map<String, dynamic> matchJson(List<int> currentInitialScores) => {
      "rules": rulesJson(),
      "dealer": 2,
      "previousRounds": [],
      "currentRound": {
        "rules": rulesJson(),
        "status": "playing",
        "players": [
          {"hand": "2S", "bid": 1},
          {"hand": "3S", "bid": 1},
          {"hand": "4S", "bid": 1},
          {"hand": "5S", "bid": 1},
        ],
        "initialScores": currentInitialScores,
        "dealer": 2,
        "currentTrick": {"leader": 0, "cards": ""},
        "previousTricks": [],
      },
    };

const fieldKeys = [
  "numMatches", "matchesWon", "matchesTied", "totalMatchPoints", "numBagPenalties",
  "numRounds", "numRoundsWithBagsEnabled", "totalRoundPoints", "numBidsAttempted",
  "numBidsMade", "totalBids", "totalBagsTaken", "numNilBidsAttempted", "numNilBidsMade",
  "totalOpponentRoundPoints", "totalOpponentMatchPoints", "numOpponentBidsAttempted",
  "numOpponentBidsMade", "totalOpponentBids", "totalOpponentBagsTaken",
  "numOpponentNilBidsAttempted", "numOpponentNilBidsMade",
];

void main() {
  test("SpadesStats.empty has all 22 fields zero", () {
    final e = SpadesStats.empty();
    for (final k in fieldKeys) {
      expect(e.toJson()[k], 0, reason: k);
    }
  });

  test("SpadesStats toJson carries the version marker and every field", () {
    final json = fullBase().toJson();
    expect(json["__version__"], 1);
    for (final k in fieldKeys) {
      expect(json.containsKey(k), isTrue, reason: k);
    }
  });

  test("SpadesStats toJson/fromJson round-trips every field", () {
    final s = fullBase();
    final rt = SpadesStats.fromJson(s.toJson());
    for (final k in fieldKeys) {
      expect(rt.toJson()[k], s.toJson()[k], reason: k);
    }
  });

  test("updateFromRound bumps round/bid/bag counters, leaves match fields unchanged", () {
    final round = SpadesRound.fromJson(finishedRoundJson());
    expect(round.isOver(), isTrue);
    final b = fullBase();
    final r = b.updateFromRound(round);
    // Player team (p0+p2): bid 4+2=6, made 60 pts, overtricks 2, total 62.
    expect(r.numRounds, b.numRounds + 1);
    expect(r.numRoundsWithBagsEnabled, b.numRoundsWithBagsEnabled + 1); // penalizeBags true
    expect(r.totalRoundPoints, b.totalRoundPoints + 62);
    expect(r.numBidsAttempted, b.numBidsAttempted + 1);
    expect(r.numBidsMade, b.numBidsMade + 1);
    expect(r.totalBids, b.totalBids + 6);
    expect(r.totalBagsTaken, b.totalBagsTaken + 2);
    expect(r.numNilBidsAttempted, b.numNilBidsAttempted + 0);
    expect(r.numNilBidsMade, b.numNilBidsMade + 0);
    expect(r.numBagPenalties, b.numBagPenalties + 0); // no bag penalty at 101 start
    // Opponent team (p1+p3): bid 3+2=5, made 50 pts, overtricks 0, total 50.
    expect(r.totalOpponentRoundPoints, b.totalOpponentRoundPoints + 50);
    expect(r.numOpponentBidsAttempted, b.numOpponentBidsAttempted + 1);
    expect(r.numOpponentBidsMade, b.numOpponentBidsMade + 1);
    expect(r.totalOpponentBids, b.totalOpponentBids + 5);
    expect(r.totalOpponentBagsTaken, b.totalOpponentBagsTaken + 0);
    expect(r.numOpponentNilBidsAttempted, b.numOpponentNilBidsAttempted + 0);
    expect(r.numOpponentNilBidsMade, b.numOpponentNilBidsMade + 0);
    // Match fields carried through unchanged.
    expect(r.numMatches, b.numMatches);
    expect(r.matchesWon, b.matchesWon);
    expect(r.matchesTied, b.matchesTied);
    expect(r.totalMatchPoints, b.totalMatchPoints);
    expect(r.totalOpponentMatchPoints, b.totalOpponentMatchPoints);
  });

  test("updateFromRound counts a bag penalty when one is taken", () {
    final json = finishedRoundJson();
    json["initialScores"] = [109, 200]; // (109 % 10) + (2 bags) >= 10 -> -110 penalty
    final round = SpadesRound.fromJson(json);
    final b = fullBase();
    final r = b.updateFromRound(round);
    expect(r.numBagPenalties, b.numBagPenalties + 1);
    expect(r.totalRoundPoints, b.totalRoundPoints - 48); // 62 bid - 110 bag penalty
  });

  test("updateFromRound counts an opponent nil made", () {
    final json = finishedRoundJson();
    (json["players"] as List)[1]["bid"] = 4;
    (json["players"] as List)[3]["bid"] = 0;
    json["initialScores"] = [100, 200];
    final round = SpadesRound.fromJson(json);
    // Mirror the green spades_test: move two tricks so player 3 (nil) takes none.
    round.previousTricks[7] = Trick.fromJson({"leader": 0, "cards": "2C JC 4C 6C", "winner": 1});
    round.previousTricks[8] = Trick.fromJson({"leader": 1, "cards": "4H 8H TH QH", "winner": 0});
    final b = fullBase();
    final r = b.updateFromRound(round);
    expect(r.numOpponentNilBidsAttempted, b.numOpponentNilBidsAttempted + 1);
    expect(r.numOpponentNilBidsMade, b.numOpponentNilBidsMade + 1);
    expect(r.totalOpponentRoundPoints, b.totalOpponentRoundPoints + 141);
    expect(r.numNilBidsAttempted, b.numNilBidsAttempted + 0);
    expect(r.numNilBidsMade, b.numNilBidsMade + 0);
  });

  test("updateFromMatch win: team 0 over the point limit", () {
    final match = SpadesMatch.fromJson(matchJson([500, 300]), Random(0));
    expect(match.isMatchOver(), isTrue);
    expect(match.winningTeam(), 0);
    expect(match.scores[0], 500);
    expect(match.scores[1], 300);
    final b = fullBase();
    final r = b.updateFromMatch(match);
    expect(r.numMatches, b.numMatches + 1);
    expect(r.matchesWon, b.matchesWon + 1);
    expect(r.matchesTied, b.matchesTied + 0);
    expect(r.totalMatchPoints, b.totalMatchPoints + 500);
    expect(r.totalOpponentMatchPoints, b.totalOpponentMatchPoints + 300);
    // Round/bid/bag fields carried through unchanged.
    expect(r.numBagPenalties, b.numBagPenalties);
    expect(r.numRounds, b.numRounds);
    expect(r.numRoundsWithBagsEnabled, b.numRoundsWithBagsEnabled);
    expect(r.totalRoundPoints, b.totalRoundPoints);
    expect(r.numBidsAttempted, b.numBidsAttempted);
    expect(r.numBidsMade, b.numBidsMade);
    expect(r.totalBids, b.totalBids);
    expect(r.totalBagsTaken, b.totalBagsTaken);
    expect(r.numNilBidsAttempted, b.numNilBidsAttempted);
    expect(r.numNilBidsMade, b.numNilBidsMade);
    expect(r.totalOpponentRoundPoints, b.totalOpponentRoundPoints);
    expect(r.numOpponentBidsAttempted, b.numOpponentBidsAttempted);
    expect(r.numOpponentBidsMade, b.numOpponentBidsMade);
    expect(r.totalOpponentBids, b.totalOpponentBids);
    expect(r.totalOpponentBagsTaken, b.totalOpponentBagsTaken);
    expect(r.numOpponentNilBidsAttempted, b.numOpponentNilBidsAttempted);
    expect(r.numOpponentNilBidsMade, b.numOpponentNilBidsMade);
  });

  test("updateFromRound throws on a not-over round", () {
    final json = finishedRoundJson();
    (json["players"] as List)[0]["hand"] = "2S";
    final round = SpadesRound.fromJson(json);
    expect(round.isOver(), isFalse);
    expect(() => SpadesStats.empty().updateFromRound(round), throwsException);
  });

  test("updateFromMatch throws on a not-over match", () {
    final match = SpadesMatch.fromJson(matchJson([50, 100]), Random(0));
    expect(match.isMatchOver(), isFalse);
    expect(() => SpadesStats.empty().updateFromMatch(match), throwsException);
  });
}
