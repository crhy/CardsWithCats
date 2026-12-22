// Win rates of one Hard player against three cats at each level.
//
//   dart run tool/scum_level_bench.dart [rounds]
//
// The Hard bot stands in for a careful human; 25% would be an even table.
import 'dart:math';

import 'package:cards_with_cats/bot_level.dart';
import 'package:cards_with_cats/scum/scum.dart';
import 'package:cards_with_cats/scum/scum_ai.dart';
import 'package:cards_with_cats/scum/scum_ruthless.dart';

void main(List<String> args) {
  final rounds = args.isNotEmpty ? int.parse(args[0]) : 4000;
  for (final level in BotLevel.values) {
    var firsts = 0, lasts = 0;
    for (var g = 0; g < rounds; g++) {
      final rng = Random(g * 7919 + 13);
      final rules = ScumRuleSet();
      final human = g % rules.numPlayers;
      final round =
          ScumRound.deal(rules, List.filled(rules.numPlayers, 0), null, rng);
      while (!round.isOver()) {
        if (round.status == ScumRoundStatus.trading) {
          for (var i = 0; i < rules.numPlayers; i++) {
            final needed = round.numCardsToSelectForTrade(i);
            if (needed > 0) {
              round.setTradeSelection(
                  i,
                  chooseCardsToGive(ScumTradeRequest(
                      hand: round.players[i].hand,
                      count: needed,
                      myRole: round.roleForPlayer(i))));
            }
          }
          round.exchangeCards();
          continue;
        }
        final p = round.currentPlayerIndex();
        final cards = p != human && level == BotLevel.ruthless
            ? chooseRuthlessScumPlay(ScumSearchRequest.fromRound(round, p), rng,
                maxDeals: 200, maxMillis: 1000)
            : chooseScumPlayAtLevel(ScumPlayRequest.fromRound(round, p), rng,
                p == human ? BotLevel.hard : level);
        cards.isEmpty ? round.pass() : round.playCards(cards);
      }
      final position = round.finishOrder().indexOf(human);
      if (position == 0) firsts++;
      if (position == rules.numPlayers - 1) lasts++;
    }
    print('${level.label.padRight(7)} president ${(100 * firsts / rounds).toStringAsFixed(1)}%'
        '  scum ${(100 * lasts / rounds).toStringAsFixed(1)}%');
  }
}
