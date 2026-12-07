import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:cards_with_cats/hearts/hearts.dart';
import 'package:cards_with_cats/hearts/hearts_stats.dart';

// Hand-built stats with a distinct non-zero value per field, used to prove
// toJson/fromJson fidelity and that the update paths only touch the fields they
// should. Order matches the 12 HeartsStats fields.
HeartsStats fullBase() => HeartsStats(
      numMatches: 7,
      matchesWon: 5,
      matchesTied: 3,
      totalMatchPointsTaken: 11,
      numRounds: 13,
      numRoundsWithJdRule: 17,
      totalRoundPointsTakenWithoutJdRule: 19,
      totalRoundPointsTakenWithJdRule: 23,
      numQsTaken: 29,
      numJdTaken: 31,
      numMoonShoots: 37,
      numOpponentMoonShoots: 41,
    );

Map<String, dynamic> finishedRoundJson() => {
      "rules": {
        "numPlayers": 4, "numPassedCards": 3, "removedCards": "", "pointLimit": 100,
        "pointsOnFirstTrick": false, "queenBreaksHearts": false, "jdMinus10": true, "moonShooting": "disabled",
      },
      "status": "playing",
      "players": [
        {"hand": "", "passedCards": "", "receivedCards": ""},
        {"hand": "", "passedCards": "", "receivedCards": ""},
        {"hand": "", "passedCards": "", "receivedCards": ""},
        {"hand": "", "passedCards": "", "receivedCards": ""},
      ],
      "initialScores": [0, 0, 0, 0],
      "passDirection": 0,
      "currentTrick": {"leader": 0, "cards": ""},
      "previousTricks": [
        {"leader": 0, "cards": "2C 5C 8C QS", "winner": 0},
        {"leader": 0, "cards": "JD 3D 7D 9D", "winner": 0},
        {"leader": 0, "cards": "2H 3H 4H 5H", "winner": 0},
        {"leader": 0, "cards": "6H 7H 8H 9H", "winner": 1},
        {"leader": 0, "cards": "TH JH QH KH", "winner": 1},
        {"leader": 0, "cards": "AH 2S 3S 4S", "winner": 0},
        {"leader": 0, "cards": "6S 7S 8S 9S", "winner": 1},
        {"leader": 0, "cards": "TS JS KS AS", "winner": 2},
        {"leader": 0, "cards": "2D 4D 6D 8D", "winner": 2},
        {"leader": 0, "cards": "TD QD KD AD", "winner": 3},
        {"leader": 0, "cards": "AC 3C 5C 7C", "winner": 3},
        {"leader": 0, "cards": "9C TC JC KC", "winner": 2},
        {"leader": 0, "cards": "6C 8C 9D QC", "winner": 1},
      ],
    };

Map<String, dynamic> matchJson(List<int> currentInitialScores) => {
      "rules": {
        "numPlayers": 4, "numPassedCards": 3, "removedCards": "", "pointLimit": 100,
        "pointsOnFirstTrick": false, "queenBreaksHearts": false, "jdMinus10": false, "moonShooting": "disabled",
      },
      "passDirection": 1,
      "previousRounds": [],
      "currentRound": {
        "rules": {
          "numPlayers": 4, "numPassedCards": 3, "removedCards": "", "pointLimit": 100,
          "pointsOnFirstTrick": false, "queenBreaksHearts": false, "jdMinus10": false, "moonShooting": "disabled",
        },
        "status": "playing",
        "players": [
          {"hand": "2C", "passedCards": "", "receivedCards": ""},
          {"hand": "3C", "passedCards": "", "receivedCards": ""},
          {"hand": "4C", "passedCards": "", "receivedCards": ""},
          {"hand": "5C", "passedCards": "", "receivedCards": ""},
        ],
        "initialScores": currentInitialScores,
        "passDirection": 1,
        "currentTrick": {"leader": 0, "cards": ""},
        "previousTricks": [],
      },
    };

const fieldKeys = [
  "numMatches", "matchesWon", "matchesTied", "totalMatchPointsTaken", "numRounds",
  "numRoundsWithJdRule", "totalRoundPointsTakenWithoutJdRule", "totalRoundPointsTakenWithJdRule",
  "numQsTaken", "numJdTaken", "numMoonShoots", "numOpponentMoonShoots",
];

void main() {
  test("HeartsStats.empty has all 12 fields zero", () {
    final e = HeartsStats.empty();
    for (final k in fieldKeys) {
      expect(e.toJson()[k], 0, reason: k);
    }
    expect(e.numMatches, 0);
    expect(e.matchesWon, 0);
    expect(e.matchesTied, 0);
    expect(e.totalMatchPointsTaken, 0);
    expect(e.numRounds, 0);
    expect(e.numRoundsWithJdRule, 0);
    expect(e.totalRoundPointsTakenWithoutJdRule, 0);
    expect(e.totalRoundPointsTakenWithJdRule, 0);
    expect(e.numQsTaken, 0);
    expect(e.numJdTaken, 0);
    expect(e.numMoonShoots, 0);
    expect(e.numOpponentMoonShoots, 0);
  });

  test("HeartsStats toJson carries the version marker and every field", () {
    final json = fullBase().toJson();
    expect(json["__version__"], 1);
    for (final k in fieldKeys) {
      expect(json.containsKey(k), isTrue, reason: k);
    }
  });

  test("HeartsStats toJson/fromJson round-trips every field", () {
    final s = fullBase();
    final rt = HeartsStats.fromJson(s.toJson());
    expect(rt.numMatches, s.numMatches);
    expect(rt.matchesWon, s.matchesWon);
    expect(rt.matchesTied, s.matchesTied);
    expect(rt.totalMatchPointsTaken, s.totalMatchPointsTaken);
    expect(rt.numRounds, s.numRounds);
    expect(rt.numRoundsWithJdRule, s.numRoundsWithJdRule);
    expect(rt.totalRoundPointsTakenWithoutJdRule, s.totalRoundPointsTakenWithoutJdRule);
    expect(rt.totalRoundPointsTakenWithJdRule, s.totalRoundPointsTakenWithJdRule);
    expect(rt.numQsTaken, s.numQsTaken);
    expect(rt.numJdTaken, s.numJdTaken);
    expect(rt.numMoonShoots, s.numMoonShoots);
    expect(rt.numOpponentMoonShoots, s.numOpponentMoonShoots);
  });

  test("updateFromRound bumps round counters, leaves match fields unchanged", () {
    final round = HeartsRound.fromJson(finishedRoundJson());
    expect(round.isOver(), isTrue);
    expect(round.pointsTaken()[0], 8); // measured: QS(+13) JD(-10, jdMinus10) + 5 hearts
    final b = fullBase();
    final r = b.updateFromRound(round);
    // Round-level fields increment by the measured deltas.
    expect(r.numRounds, b.numRounds + 1);
    expect(r.numRoundsWithJdRule, b.numRoundsWithJdRule + 1); // jdMinus10 true
    expect(r.totalRoundPointsTakenWithJdRule, b.totalRoundPointsTakenWithJdRule + 8);
    expect(r.totalRoundPointsTakenWithoutJdRule, b.totalRoundPointsTakenWithoutJdRule + 0);
    expect(r.numQsTaken, b.numQsTaken + 1); // player 0 won the queen-of-spades trick
    expect(r.numJdTaken, b.numJdTaken + 1); // player 0 won the jack-of-diamonds trick
    expect(r.numMoonShoots, b.numMoonShoots + 0); // moonShooter is null
    expect(r.numOpponentMoonShoots, b.numOpponentMoonShoots + 0);
    // Match-level fields are carried through unchanged.
    expect(r.numMatches, b.numMatches);
    expect(r.matchesWon, b.matchesWon);
    expect(r.matchesTied, b.matchesTied);
    expect(r.totalMatchPointsTaken, b.totalMatchPointsTaken);
  });

  test("updateFromMatch win: lone player-0 winner", () {
    final match = HeartsMatch.fromJson(matchJson([10, 100, 100, 100]), Random(0));
    expect(match.isMatchOver(), isTrue);
    expect(match.winningPlayers(), [0]);
    expect(match.scores[0], 10);
    final b = fullBase();
    final r = b.updateFromMatch(match);
    expect(r.numMatches, b.numMatches + 1);
    expect(r.matchesWon, b.matchesWon + 1);
    expect(r.matchesTied, b.matchesTied + 0);
    expect(r.totalMatchPointsTaken, b.totalMatchPointsTaken + 10);
    // Round-level fields carried through unchanged.
    expect(r.numRounds, b.numRounds);
    expect(r.numRoundsWithJdRule, b.numRoundsWithJdRule);
    expect(r.totalRoundPointsTakenWithoutJdRule, b.totalRoundPointsTakenWithoutJdRule);
    expect(r.totalRoundPointsTakenWithJdRule, b.totalRoundPointsTakenWithJdRule);
    expect(r.numQsTaken, b.numQsTaken);
    expect(r.numJdTaken, b.numJdTaken);
    expect(r.numMoonShoots, b.numMoonShoots);
    expect(r.numOpponentMoonShoots, b.numOpponentMoonShoots);
  });

  test("updateFromMatch tie: player 0 tied for the low score", () {
    final match = HeartsMatch.fromJson(matchJson([10, 10, 100, 100]), Random(0));
    expect(match.isMatchOver(), isTrue);
    expect(match.winningPlayers(), containsAll([0, 1]));
    final b = fullBase();
    final r = b.updateFromMatch(match);
    expect(r.numMatches, b.numMatches + 1);
    expect(r.matchesWon, b.matchesWon + 0);
    expect(r.matchesTied, b.matchesTied + 1);
    expect(r.totalMatchPointsTaken, b.totalMatchPointsTaken + 10);
  });

  test("updateFromRound throws on a not-over round", () {
    final json = finishedRoundJson();
    (json["players"] as List)[0] = {"hand": "2C", "passedCards": "", "receivedCards": ""};
    final round = HeartsRound.fromJson(json);
    expect(round.isOver(), isFalse);
    expect(() => HeartsStats.empty().updateFromRound(round), throwsException);
  });

  test("updateFromMatch throws on a not-over match", () {
    final match = HeartsMatch.fromJson(matchJson([10, 20, 30, 40]), Random(0));
    expect(match.isMatchOver(), isFalse);
    expect(() => HeartsStats.empty().updateFromMatch(match), throwsException);
  });
}
