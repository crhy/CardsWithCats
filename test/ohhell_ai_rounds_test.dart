import 'dart:math';

import "package:flutter_test/flutter_test.dart";
import 'package:cards_with_cats/cards/card.dart';
import 'package:cards_with_cats/cards/rollout.dart';
import 'package:cards_with_cats/cards/trick.dart';
import 'package:cards_with_cats/ohhell/ohhell.dart';
import 'package:cards_with_cats/ohhell_ai_rounds.dart';

const c = PlayingCard.cardsFromString;

// The benchmark driver's fixed starting deal: four players, three cards each,
// dealer 0 so player 1 leads, trump 7C (not in any hand).
OhHellRound benchmarkRound() => OhHellRound()
  ..rules = OhHellRuleSet()
  ..status = OhHellRoundStatus.playing
  ..players = [
    OhHellPlayer(c("AS KS QS"), bid: 2),
    OhHellPlayer(c("9S 8S 7H"), bid: 1),
    OhHellPlayer(c("6H 5H 4H"), bid: 0),
    OhHellPlayer(c("3H 2H AC"), bid: 1),
  ]
  ..numCardsPerPlayer = 3
  ..initialScores = [0, 0, 0, 0]
  ..dealer = 0
  ..trumpCard = c("7C")[0]
  ..currentTrick = TrickInProgress(1)
  ..previousTricks = [];

// One recorded matchup: the driver plays out a single round, seat by seat, and
// nothing in computeCardToPlay depends on the wall clock (maxTimeMillis is
// null), so a fixed seed replays the same game.
String seededMatchup(int seed) {
  final rng = Random(seed);
  final round = benchmarkRound();
  final log = <String>[];
  while (!round.isOver()) {
    final seat = round.currentPlayerIndex();
    final result = computeCardToPlay(round, rng);
    round.playCard(result.bestCard);
    log.add("P$seat:${result.bestCard}:${result.resultType.name}");
    if (round.currentTrick.cards.isEmpty) {
      log.add("won:${round.previousTricks.last.winner}");
    }
  }
  log.add("pts:${round.pointsTaken().map((p) => p.totalRoundPoints).toList()}");
  return log.join(" | ");
}

OhHellMatch finishedMatch(List<int> initialScores) {
  final match = OhHellMatch(
      OhHellRuleSet(roundSequenceVariation: OhHellRoundSequenceVariation.alwaysThirteen),
      Random(42));
  match.currentRound = OhHellRound()
    ..rules = OhHellRuleSet(roundSequenceVariation: OhHellRoundSequenceVariation.alwaysThirteen)
    ..status = OhHellRoundStatus.playing
    ..players = [
      OhHellPlayer([], bid: 0),
      OhHellPlayer([], bid: 0),
      OhHellPlayer([], bid: 0),
      OhHellPlayer([], bid: 0),
    ]
    ..numCardsPerPlayer = 13
    ..initialScores = initialScores
    ..dealer = 0
    ..trumpCard = c("7C")[0]
    ..currentTrick = TrickInProgress(1)
    ..previousTricks = [];
  return match;
}

void main() {
  group("Benchmark parameter sets", () {
    test("20/30/50 rounds and rollouts, no time cap", () {
      expect(mcParams20.maxRounds, 20);
      expect(mcParams20.rolloutsPerRound, 20);
      expect(mcParams20.maxTimeMillis, isNull);
      expect(mcParams30.maxRounds, 30);
      expect(mcParams30.rolloutsPerRound, 30);
      expect(mcParams50.maxRounds, 50);
      expect(mcParams50.rolloutsPerRound, 50);
    });
  });

  group("computeCardToPlay driver contract", () {
    test("plays a legal card for every seat, recorded over a fixed seed", () {
      expect(seededMatchup(42), "P1:8S:rollout_success | "
          "P2:5H:rollout_not_needed | "
          "P3:AC:rollout_success | "
          "P0:AS:rollout_not_needed | won:3 | "
          "P3:3H:rollout_not_needed | P0:KS:rollout_not_needed | "
          "P1:7H:rollout_not_needed | P2:6H:rollout_not_needed | won:1 | "
          "P1:9S:rollout_not_needed | P2:4H:rollout_not_needed | "
          "P3:2H:rollout_not_needed | P0:QS:rollout_not_needed | won:0 | "
          "pts:[1, 11, 10, 11]");
    });

    test("the same seed replays the same game", () {
      final first = seededMatchup(42);
      final second = seededMatchup(42);
      expect(second, first);
      // Seats 1 and 3 roll out, seats 0 and 2 take the random shortcut.
      final seats = first.split(" | ").where((s) => s.startsWith("P")).toList();
      expect(seats.map((s) => s.split(":").first).toList(),
          ["P1", "P2", "P3", "P0", "P3", "P0", "P1", "P2", "P1", "P2", "P3", "P0"]);
      expect(seats.map((s) => s.split(":").last).toSet(),
          {MonteCarloResultType.rollout_success.name,
           MonteCarloResultType.rollout_not_needed.name});
    });

    test("bestCard is always one of the current player's legal plays", () {
      final rng = Random(7);
      final round = benchmarkRound();
      while (!round.isOver()) {
        final legal = round.legalPlaysForCurrentPlayer();
        final result = computeCardToPlay(round, rng);
        expect(legal, contains(result.bestCard));
        round.playCard(result.bestCard);
      }
      expect(round.previousTricks.length, 3);
      expect(round.pointsTaken().map((p) => p.totalRoundPoints).toList(),
          [1, 11, 10, 11]);
    });
  });

  group("getVictoryPoints", () {
    test("a single winner takes all twelve", () {
      final match = finishedMatch([100, 0, 0, 0]);
      expect(match.isMatchOver(), true);
      expect(match.winningPlayers(), [0]);
      expect(getVictoryPoints(match), [12, 0, 0, 0]);
    });

    test("winners split twelve evenly, losers get nothing", () {
      final match = finishedMatch([100, 100, 0, 0]);
      expect(match.winningPlayers(), [0, 1]);
      expect(getVictoryPoints(match), [6, 6, 0, 0]);
      expect(getVictoryPoints(match).length, match.rules.numPlayers);
      expect(getVictoryPoints(match).reduce((a, b) => a + b), 12);
    });
  });
}
