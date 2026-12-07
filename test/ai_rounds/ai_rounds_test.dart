// Guards the two top-level *_ai_rounds.dart Monte-Carlo harnesses that the
// console CLIs (hearts/spades AI match demos) run per round. Before this file
// neither lib/hearts_ai_rounds.dart nor lib/spades_ai_rounds.dart had any test
// here: a one-line edit to a seat's strategy silently changed how every
// simulated match played. (The Oh Hell harness, lib/ohhell_ai_rounds.dart, is
// already guarded by test/ohhell_ai_rounds_test.dart and is not re-guarded.)
// This test pins, against real engine classes with fixed seeds:
//   * each file's MonteCarloParams constants (exact maxRounds/rolloutsPerRound),
//   * hearts' mixedStrategy20PercentRandom being built from makeMixedRandomOrAvoidPoints(0.2),
//   * getVictoryPoints' "12 victory points split by integer division among winners"
//     formula on finished matches driven through winningPlayers(),
//   * each seat's strategy in computeCardToPlay (compare against the policy
//     functions from the same package run through the same seeded rng),
//   * the default branch throwing "Bad player index" for an unhandled seat
//     (a 5-player round makes currentPlayerIndex() return an unhandled 4),
//   * makeMixedRandomMakeBidsFn's randomProb boundaries,
// and ends with tamper self-tests proving the assertions are not vacuous.

import "dart:io";
import "dart:math";

import "package:flutter_test/flutter_test.dart";
import "package:cards_with_cats/cards/card.dart";
import "package:cards_with_cats/cards/rollout.dart";
import "package:cards_with_cats/cards/trick.dart";
import "package:cards_with_cats/hearts/hearts.dart";
import "package:cards_with_cats/hearts/hearts_ai.dart" as hearts_ai;
import "package:cards_with_cats/spades/spades.dart";
import "package:cards_with_cats/spades/spades_ai.dart" as spades_ai;

import "package:cards_with_cats/hearts_ai_rounds.dart" as hearts_rounds;
import "package:cards_with_cats/spades_ai_rounds.dart" as spades_rounds;

/// Two MonteCarloResults match when every pinned field matches: the strategy
/// and parameters behind a rollout show up in bestCard plus the equity of each
/// candidate, which are bit-for-bit identical given the same seeded rng.
bool mcResultsMatch(MonteCarloResult a, MonteCarloResult b) {
  if (a.resultType != b.resultType) return false;
  if (a.bestCard != b.bestCard) return false;
  if (a.numRounds != b.numRounds) return false;
  if (a.numRollouts != b.numRollouts) return false;
  if (a.cardEquities.length != b.cardEquities.length) return false;
  for (final e in a.cardEquities.entries) {
    if (b.cardEquities[e.key] != e.value) return false;
  }
  return true;
}

/// A real dealt hearts round (fixed seed), played out to 3 cards per player,
/// with the current trick re-led by `leader` so `leader` is to play.
HeartsRound heartsMidRound(int leader) {
  final round = HeartsRound.deal(HeartsRuleSet(), [0, 0, 0, 0], 0, Random(1));
  while (round.previousTricks.length < 10) {
    round.playCard(round.legalPlaysForCurrentPlayer()[0]);
  }
  round.currentTrick = TrickInProgress(leader);
  return round;
}

/// A real dealt spades round (fixed seed), played out to 3 cards per player,
/// everyone bid 1, re-led by `leader`.
SpadesRound spadesMidRound(int leader) {
  final round = SpadesRound.deal(SpadesRuleSet(), [0, 0, 0, 0], 0, Random(13));
  for (int i = 0; i < 4; i++) {
    round.setBidForPlayer(bid: 1, playerIndex: i);
  }
  while (round.previousTricks.length < 10) {
    round.playCard(round.legalPlaysForCurrentPlayer()[0]);
  }
  round.currentTrick = TrickInProgress(leader);
  return round;
}

/// A HeartsMatch whose isMatchOver()/winningPlayers()() engine state says the
/// players holding the lowest scores (the hearts winners) are the first `k`
/// seats, tied at 100, everyone else higher.
HeartsMatch heartsFinishedMatch(int numPlayers, int numWinners) {
  final rules = HeartsRuleSet();
  rules.numPlayers = numPlayers;
  final match = HeartsMatch(rules, Random(2));
  match.currentRound.initialScores = [
    for (int i = 0; i < numPlayers; i++) i < numWinners ? 100 : 101 + i
  ];
  return match;
}

void main() {
  group("MonteCarloParams constants", () {
    test("hearts' oddly-named mcParams_20_50 is 20 rounds of 50 rollouts", () {
      expect(hearts_rounds.mcParams_20_50.maxRounds, 20);
      expect(hearts_rounds.mcParams_20_50.rolloutsPerRound, 50);
      expect(hearts_rounds.mcParams_20_50.maxTimeMillis, isNull);
    });

    test("spades' mcParams20/30/50 are 20/20, 30/30, 50/50", () {
      expect(spades_rounds.mcParams20.maxRounds, 20);
      expect(spades_rounds.mcParams20.rolloutsPerRound, 20);
      expect(spades_rounds.mcParams30.maxRounds, 30);
      expect(spades_rounds.mcParams30.rolloutsPerRound, 30);
      expect(spades_rounds.mcParams50.maxRounds, 50);
      expect(spades_rounds.mcParams50.rolloutsPerRound, 50);
    });
  });

  group("hearts mixedStrategy20PercentRandom", () {
    // Seat 1's measured hand at this seed: the mixed strategy's random branch
    // is observable (its pick differs from always-avoid on some seeds).
    final req = hearts_ai.CardToPlayRequest.fromRound(heartsMidRound(1));

    test("is makeMixedRandomOrAvoidPoints(0.2) pick for pick", () {
      for (int seed = 1; seed <= 12; seed++) {
        expect(hearts_rounds.mixedStrategy20PercentRandom(req, Random(seed)),
            hearts_ai.makeMixedRandomOrAvoidPoints(0.2)(req, Random(seed)),
            reason: "seed $seed");
      }
    });

    test("mixes in random picks instead of always avoiding points", () {
      var differ = 0;
      for (int seed = 1; seed <= 12; seed++) {
        if (hearts_rounds.mixedStrategy20PercentRandom(req, Random(seed)) !=
            hearts_ai.makeMixedRandomOrAvoidPoints(0.0)(req, Random(seed))) {
          differ++;
        }
      }
      expect(differ, greaterThan(0));
    });
  });

  group("hearts getVictoryPoints", () {
    test("one winner takes 12, losers 0", () {
      expect(hearts_rounds.getVictoryPoints(heartsFinishedMatch(4, 1)), [12, 0, 0, 0]);
    });

    test("k-way ties split 12 by integer division (and 5-way truncates)", () {
      expect(hearts_rounds.getVictoryPoints(heartsFinishedMatch(4, 2)), [6, 6, 0, 0]);
      expect(hearts_rounds.getVictoryPoints(heartsFinishedMatch(4, 3)), [4, 4, 4, 0]);
      expect(hearts_rounds.getVictoryPoints(heartsFinishedMatch(4, 4)), [3, 3, 3, 3]);
      expect(
          hearts_rounds.getVictoryPoints(heartsFinishedMatch(5, 5)), [2, 2, 2, 2, 2]);
      expect(hearts_rounds.getVictoryPoints(heartsFinishedMatch(12, 12)),
          List.filled(12, 1));
    });

    test("driven through the engine's winningPlayers on a finished match", () {
      final match = heartsFinishedMatch(4, 2);
      expect(match.isMatchOver(), isTrue);
      expect(match.winningPlayers(), [0, 1]);
      expect(hearts_rounds.getVictoryPoints(match), [6, 6, 0, 0]);
    });
  });

  group("hearts computeCardToPlay seats", () {
    test("all four seats run mcParams_20_50 with chooseCardAvoidingPoints", () {
      var equityDiffersFromRandomRollout = 0;
      for (int seat = 0; seat < 4; seat++) {
        final got = hearts_rounds.computeCardToPlay(heartsMidRound(seat), Random(1));
        final ref = hearts_ai.chooseCardMonteCarlo(
          hearts_ai.CardToPlayRequest.fromRound(heartsMidRound(seat)),
          MonteCarloParams(maxRounds: 20, rolloutsPerRound: 50),
          hearts_ai.chooseCardAvoidingPoints,
          Random(1),
        );
        expect(got.resultType, MonteCarloResultType.rollout_success, reason: "seat $seat");
        expect(got.numRounds, 20, reason: "seat $seat");
        expect(mcResultsMatch(got, ref), isTrue, reason: "seat $seat");
        final randomRolloutRef = hearts_ai.chooseCardMonteCarlo(
          hearts_ai.CardToPlayRequest.fromRound(heartsMidRound(seat)),
          MonteCarloParams(maxRounds: 20, rolloutsPerRound: 50),
          hearts_ai.chooseCardRandom,
          Random(1),
        );
        if (!mcResultsMatch(ref, randomRolloutRef)) equityDiffersFromRandomRollout++;
      }
      // The avoid-points rollout strategy is observable: at least one seat's
      // candidate equities differ from what a random rollout would produce.
      expect(equityDiffersFromRandomRollout, greaterThan(0));
    });
  });

  group("spades computeCardToPlay seats", () {
    test("all four seats run mcParams30 with chooseCardRandom rollouts", () {
      var equityDiffersFromMakeBidsRollout = 0;
      for (int seat = 0; seat < 4; seat++) {
        final got = spades_rounds.computeCardToPlay(spadesMidRound(seat), Random(1));
        final ref = spades_ai.chooseCardMonteCarlo(
          spades_ai.CardToPlayRequest.fromRound(spadesMidRound(seat)),
          MonteCarloParams(maxRounds: 30, rolloutsPerRound: 30),
          spades_ai.chooseCardRandom,
          Random(1),
        );
        expect(got.resultType, MonteCarloResultType.rollout_success, reason: "seat $seat");
        expect(got.numRounds, 30, reason: "seat $seat");
        expect(mcResultsMatch(got, ref), isTrue, reason: "seat $seat");
        final makeBidsRolloutRef = spades_ai.chooseCardMonteCarlo(
          spades_ai.CardToPlayRequest.fromRound(spadesMidRound(seat)),
          MonteCarloParams(maxRounds: 30, rolloutsPerRound: 30),
          spades_ai.chooseCardToMakeBids,
          Random(1),
        );
        if (!mcResultsMatch(ref, makeBidsRolloutRef)) equityDiffersFromMakeBidsRollout++;
      }
      // The random-rollout strategy is observable: at least one seat's
      // candidate equities differ from what a make-bids rollout would produce.
      expect(equityDiffersFromMakeBidsRollout, greaterThan(0));
    });
  });

  group("computeCardToPlay default branch", () {
    final badPlayerIndex = predicate((Object? e) =>
        e is Exception && e.toString().contains("Bad player index: 4"));

    test("hearts throws for an unhandled seat (5-player round)", () {
      final rules = HeartsRuleSet();
      rules.numPlayers = 5;
      final round = HeartsRound.deal(rules, [0, 0, 0, 0, 0], 0, Random(9));
      round.currentTrick = TrickInProgress(4);
      expect(round.currentPlayerIndex(), 4);
      expect(() => hearts_rounds.computeCardToPlay(round, Random(1)),
          throwsA(badPlayerIndex));
    });

    test("spades throws for an unhandled seat (5-player round)", () {
      final rules = SpadesRuleSet(numPlayers: 5);
      final round = SpadesRound.deal(rules, [0, 0, 0, 0, 0], 0, Random(13));
      for (int i = 0; i < 5; i++) {
        round.setBidForPlayer(bid: 1, playerIndex: i);
      }
      round.currentTrick = TrickInProgress(4);
      expect(round.currentPlayerIndex(), 4);
      expect(() => spades_rounds.computeCardToPlay(round, Random(1)),
          throwsA(badPlayerIndex));
    });
  });

  group("spades makeMixedRandomMakeBidsFn", () {
    // A real dealt spades round (fixed seed), bids made, first trick under way
    // (seat 1 led), seat 2 to play with a full hand so both branches have work.
    final round = SpadesRound.deal(SpadesRuleSet(), [0, 0, 0, 0], 0, Random(13));
    for (int i = 0; i < 4; i++) {
      round.setBidForPlayer(bid: 1, playerIndex: i);
    }
    round.playCard(round.legalPlaysForCurrentPlayer()[0]);
    final req = spades_ai.CardToPlayRequest.fromRound(round);

    PlayingCard randomPick(int seed) {
      final rng = Random(seed);
      rng.nextDouble(); // the mix roll the harness performs first
      return spades_ai.chooseCardRandom(req, rng);
    }

    PlayingCard makeBidsPick(int seed) {
      final rng = Random(seed);
      rng.nextDouble(); // the mix roll the harness performs first
      return spades_ai.chooseCardToMakeBids(req, rng);
    }

    test("randomProb 0.0 always takes the chooseCardRandom branch", () {
      expect(req.legalPlays().length, greaterThan(1));
      final fn = spades_rounds.makeMixedRandomMakeBidsFn(0.0);
      for (int seed = 1; seed <= 6; seed++) {
        expect(fn(req, Random(seed)), randomPick(seed), reason: "seed $seed");
      }
    });

    test("randomProb 1.0 always takes the chooseCardToMakeBids branch", () {
      final fn = spades_rounds.makeMixedRandomMakeBidsFn(1.0);
      for (int seed = 1; seed <= 6; seed++) {
        expect(fn(req, Random(seed)), makeBidsPick(seed), reason: "seed $seed");
      }
    });

    test("the two boundaries can pick different cards (pin is not vacuous)", () {
      final zero = spades_rounds.makeMixedRandomMakeBidsFn(0.0);
      final one = spades_rounds.makeMixedRandomMakeBidsFn(1.0);
      final differ = [1, 2, 3, 4, 5, 6]
          .where((s) => zero(req, Random(s)) != one(req, Random(s)))
          .length;
      expect(differ, greaterThan(0));
    });
  });

  group("tamper self-tests (scratch copies under build/ai-rounds-tamper)", () {
    final tamperDir = Directory("build/ai-rounds-tamper");

    String rewriteImports(String src) => src.replaceFirst(
        "import 'cards/card.dart';",
        "import 'package:cards_with_cats/cards/card.dart';");

    setUpAll(() {
      if (tamperDir.existsSync()) tamperDir.deleteSync(recursive: true);
      tamperDir.createSync(recursive: true);

      final heartsSrc = File("lib/hearts_ai_rounds.dart").readAsStringSync();
      final spadesSrc = File("lib/spades_ai_rounds.dart").readAsStringSync();

      void write(String name, String content) =>
          File("${tamperDir.path}/$name").writeAsStringSync(content);

      write("hearts_clean.dart", rewriteImports(heartsSrc));
      write("spades_clean.dart", rewriteImports(spadesSrc));

      // Tamper 1: hearts' mcParams_20_50 rollouts 50 -> 100.
      final heartsRolloutTamper = rewriteImports(heartsSrc).replaceFirst(
        "MonteCarloParams(maxRounds: 20, rolloutsPerRound: 50)",
        "MonteCarloParams(maxRounds: 20, rolloutsPerRound: 100)",
      );
      expect(heartsRolloutTamper, isNot(rewriteImports(heartsSrc)));
      write("hearts_rollout_tampered.dart", heartsRolloutTamper);

      // Tamper 2: hearts' getVictoryPoints denominator winners.length + 1.
      final heartsVpTamper = rewriteImports(heartsSrc).replaceFirst(
        "winners.contains(i) ? 12 ~/ winners.length : 0",
        "winners.contains(i) ? 12 ~/ (winners.length + 1) : 0",
      );
      expect(heartsVpTamper, isNot(rewriteImports(heartsSrc)));
      write("hearts_vp_tampered.dart", heartsVpTamper);

      // Tamper 3: spades' mcParams30 redefined as mcParams50's (50, 50).
      final spadesParamsTamper = rewriteImports(spadesSrc).replaceFirst(
        "final mcParams30 = MonteCarloParams(maxRounds: 30, rolloutsPerRound: 30);",
        "final mcParams30 = MonteCarloParams(maxRounds: 50, rolloutsPerRound: 50);",
      );
      expect(spadesParamsTamper, isNot(rewriteImports(spadesSrc)));
      write("spades_params_tampered.dart", spadesParamsTamper);

      File("${tamperDir.path}/verify.dart").writeAsStringSync(r'''
import 'dart:math';

import 'package:cards_with_cats/cards/card.dart';
import 'package:cards_with_cats/cards/rollout.dart';
import 'package:cards_with_cats/cards/trick.dart';
import 'package:cards_with_cats/hearts/hearts.dart';
import 'package:cards_with_cats/spades/spades.dart';

import 'hearts_clean.dart' as hc;
import 'hearts_rollout_tampered.dart' as ht;
import 'hearts_vp_tampered.dart' as hv;
import 'spades_clean.dart' as sc;
import 'spades_params_tampered.dart' as sp;

HeartsRound heartsRound(int leader) {
  final r = HeartsRound.deal(HeartsRuleSet(), [0, 0, 0, 0], 0, Random(1));
  while (r.previousTricks.length < 10) r.playCard(r.legalPlaysForCurrentPlayer()[0]);
  r.currentTrick = TrickInProgress(leader);
  return r;
}

SpadesRound spadesRound(int leader) {
  final round = SpadesRound.deal(SpadesRuleSet(), [0, 0, 0, 0], 0, Random(13));
  for (int i = 0; i < 4; i++) round.setBidForPlayer(bid: 1, playerIndex: i);
  while (round.previousTricks.length < 10) round.playCard(round.legalPlaysForCurrentPlayer()[0]);
  round.currentTrick = TrickInProgress(leader);
  return round;
}

HeartsMatch heartsMatch() {
  final m = HeartsMatch(HeartsRuleSet(), Random(2));
  m.currentRound.initialScores = [100, 101, 102, 103];
  return m;
}

bool mcMatch(MonteCarloResult a, MonteCarloResult b) {
  if (a.resultType != b.resultType) return false;
  if (a.bestCard != b.bestCard) return false;
  if (a.numRounds != b.numRounds) return false;
  if (a.numRollouts != b.numRollouts) return false;
  if (a.cardEquities.length != b.cardEquities.length) return false;
  for (final e in a.cardEquities.entries) {
    if (b.cardEquities[e.key] != e.value) return false;
  }
  return true;
}

void main() {
  final hClean = hc.computeCardToPlay(heartsRound(1), Random(1));
  final hTampered = ht.computeCardToPlay(heartsRound(1), Random(1));
  print("H_PARAMS clean=${hClean.numRounds == 20 && hClean.numRollouts > 0 && hc.mcParams_20_50.rolloutsPerRound == 50} "
      "tampered=${mcMatch(hTampered, hClean)}");

  print("H_VP clean=${hc.getVictoryPoints(heartsMatch())} tampered=${hv.getVictoryPoints(heartsMatch())}");

  final sClean = sc.computeCardToPlay(spadesRound(0), Random(1));
  final sTampered = sp.computeCardToPlay(spadesRound(0), Random(1));
  print("S_PARAMS clean=${sClean.numRounds == 30 && sc.mcParams30.rolloutsPerRound == 30} tampered=${sTampered.numRounds == 30}");
}
''');
    });

    tearDownAll(() {
      if (tamperDir.existsSync()) tamperDir.deleteSync(recursive: true);
    });

    // flutter test runs inside the flutter_tester engine binary, so
    // Platform.executable cannot run a script: use the SDK dart from FLUTTER_ROOT.
    String dartBinary() {
      final root = Platform.environment["FLUTTER_ROOT"];
      if (root != null) {
        final candidate = File("$root/bin/dart");
        if (candidate.existsSync()) return candidate.path;
      }
      final executable = Platform.executable;
      if (executable.endsWith("/dart") || executable.endsWith("dart")) {
        return executable;
      }
      return "dart";
    }

    test("clean copies pass; every tamper breaks its guard assertion", () {
      final result = Process.runSync(
          dartBinary(), ["run", "${tamperDir.path}/verify.dart"]);
      final out = result.stdout as String;
      expect(result.exitCode, 0, reason: "stderr: ${result.stderr}");
      expect(out, contains("H_PARAMS clean=true tampered=false"),
          reason: out);
      expect(out, contains("H_VP clean=[12, 0, 0, 0] tampered=[6, 0, 0, 0]"),
          reason: out);
      expect(out, contains("S_PARAMS clean=true tampered=false"), reason: out);
    });
  });
}
