// Ruthless against Hard settings for the trick-taking games: seats alternate,
// and the result is points per round for the Ruthless seats minus the others.
//
//   dart run tool/ruthless_bench.dart hearts|spades|ohhell [rounds] [random|smart|gang]
import 'dart:math';

import 'package:cards_with_cats/cards/rollout.dart';
import 'package:cards_with_cats/hearts/hearts.dart';
import 'package:cards_with_cats/hearts/hearts_ai.dart' as hearts;
import 'package:cards_with_cats/ohhell/ohhell.dart';
import 'package:cards_with_cats/ohhell/ohhell_ai.dart' as ohhell;
import 'package:cards_with_cats/spades/spades.dart';
import 'package:cards_with_cats/spades/spades_ai.dart' as spades;

/// In 'gang' mode the three strong seats all go after the fourth.
int? target(String policy, List<bool> strong, int player) =>
    policy == 'gang' && strong[player] ? strong.indexOf(false) : null;

MonteCarloParams deals(int n, int perDeal) =>
    MonteCarloParams(maxRounds: n, rolloutsPerRound: perDeal);

/// Points per seat for one round; [strong] marks the Ruthless seats.
List<num> heartsRound(List<bool> strong, Random rng, String policy) {
  final match = HeartsMatch(HeartsRuleSet(), rng);
  final round = match.currentRound;
  final dir = match.passDirection;
  if (dir != 0) {
    for (var i = 0; i < 4; i++) {
      round.setPassedCardsForPlayer(
          i,
          hearts.chooseCardsToPass(hearts.CardsToPassRequest(
              rules: match.rules,
              scoresBeforeRound: List.of(round.initialScores),
              hand: round.players[i].hand,
              direction: dir,
              numCards: match.rules.numPassedCards)));
    }
    round.passCards();
  }
  while (!round.isOver()) {
    final req = hearts.CardToPlayRequest.fromRound(round);
    round.playCard(hearts
        .chooseCardMonteCarlo(
            req,
            strong[round.currentPlayerIndex()] ? deals(100, 8) : deals(20, 50),
            hearts.chooseCardAvoidingPoints,
            rng,
            targetPlayer: target(policy, strong, round.currentPlayerIndex()))
        .bestCard);
  }
  return [for (final p in round.pointsTaken()) -p];
}

List<num> spadesRound(List<bool> strong, Random rng, String policy) {
  final match = SpadesMatch(SpadesRuleSet(), rng);
  final round = match.currentRound;
  for (var n = 1; n <= 4; n++) {
    final p = (round.dealer + n) % 4;
    round.setBidForPlayer(
        bid: spades.chooseBid(spades.BidRequest(
            rules: round.rules,
            scoresBeforeRound: round.initialScores,
            otherBids: round.bidsInOrderMade(),
            hand: round.players[p].hand)),
        playerIndex: p);
  }
  while (!round.isOver()) {
    final req = spades.CardToPlayRequest.fromRound(round);
    final s = strong[round.currentPlayerIndex()];
    final fn = s && policy == 'smart' ? spades.chooseCardToMakeBids : spades.chooseCardRandom;
    round.playCard(
        spades.chooseCardMonteCarlo(req, s ? deals(150, 6) : deals(30, 30), fn, rng).bestCard);
  }
  final points = round.pointsTaken();
  return [for (var i = 0; i < 4; i++) points[i % 2].totalRoundPoints];
}

List<num> ohHellRound(List<bool> strong, Random rng, String policy) {
  final match = OhHellMatch(OhHellRuleSet(), rng);
  final round = match.currentRound;
  for (var n = 1; n <= 4; n++) {
    final p = (round.dealer + n) % 4;
    round.setBidForPlayer(
        bid: ohhell.chooseBid(
            ohhell.BidRequest(
                rules: round.rules,
                scoresBeforeRound: round.initialScores,
                trumpCard: round.trumpCard,
                dealerHasTrumpCard: round.dealerHasTrumpCard(),
                otherBids: round.bidsInOrderMade(),
                hand: round.players[p].hand),
            rng),
        playerIndex: p);
  }
  while (!round.isOver()) {
    final req = ohhell.CardToPlayRequest.fromRound(round);
    round.playCard(ohhell
        .chooseCardMonteCarlo(
            req,
            strong[round.currentPlayerIndex()] ? deals(150, 6) : deals(30, 30),
            ohhell.chooseCardRandom,
            rng,
            targetPlayer: target(policy, strong, round.currentPlayerIndex()))
        .bestCard);
  }
  return [for (final p in round.pointsTaken()) p.totalRoundPoints];
}

void main(List<String> args) {
  final game = args[0];
  final rounds = args.length > 1 ? int.parse(args[1]) : 100;
  final policy = args.length > 2 ? args[2] : 'random';
  final play = {'hearts': heartsRound, 'spades': spadesRound, 'ohhell': ohHellRound}[game]!;
  final diffs = <double>[];
  for (var g = 0; g < rounds; g++) {
    if (policy == 'gang') {
      // One Hard player in a rotating seat: points against three gang cats, minus an all-Hard table.
      final alone = g % 4;
      final gang = play([for (var i = 0; i < 4; i++) i != alone], Random(g * 7919 + 13), policy);
      final fair = play(List.filled(4, false), Random(g * 7919 + 13), 'random');
      diffs.add((gang[alone] - fair[alone]).toDouble());
      continue;
    }
    final strong = [for (var i = 0; i < 4; i++) (i + g).isEven];
    final points = play(strong, Random(g * 7919 + 13), policy);
    var diff = 0.0;
    for (var i = 0; i < 4; i++) {
      diff += (strong[i] ? points[i] : -points[i]) / 2;
    }
    diffs.add(diff);
  }
  final mean = diffs.reduce((a, b) => a + b) / rounds;
  final sd = sqrt(diffs.map((d) => pow(d - mean, 2)).reduce((a, b) => a + b) / (rounds - 1));
  print('$game/$policy: ${mean.toStringAsFixed(2)} points per round '
      '(+/- ${(1.96 * sd / sqrt(rounds)).toStringAsFixed(2)}) over $rounds rounds');
}
