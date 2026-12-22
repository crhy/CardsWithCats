import 'dart:math';
import 'dart:typed_data';

import 'package:cards_with_cats/cards/card.dart';
import 'package:cards_with_cats/scum/scum.dart';

/// What a Ruthless cat may know: its own hand, how many cards everyone holds,
/// and which cards are still out. Every play is public, so the last one is
/// ordinary card counting. *Who* holds them is unknown, except for cards this
/// cat gave away itself in the trade. Plain data, so it can go to an isolate.
class ScumSearchRequest {
  final int player;
  final List<PlayingCard> hand;
  final List<int> handCounts;

  /// Cards held by the other players, all together, in sorted order so that
  /// nothing about who holds what leaks through.
  final List<PlayingCard> outstanding;

  /// Ranks this cat gave to another player and that player still holds.
  final List<List<Rank>> knownRanks;

  /// The play to beat, or null when leading.
  final int? bestPlayer;
  final int bestRank;
  final int bestSize;
  final int passes;

  ScumSearchRequest._({
    required this.player,
    required this.hand,
    required this.handCounts,
    required this.outstanding,
    required this.knownRanks,
    required this.bestPlayer,
    required this.bestRank,
    required this.bestSize,
    required this.passes,
  });

  factory ScumSearchRequest.fromRound(ScumRound round, int player) {
    final others = [
      for (var p = 0; p < round.numberOfPlayers; p++)
        if (p != player) ...round.players[p].hand
    ]..sort((a, b) => a.rank.index * 4 + a.suit.index - b.rank.index * 4 - b.suit.index);
    final given = round.tradeSelections[player].toSet();
    final actions = round.currentTrick.actions;
    final best = round.currentTrick.bestAction;
    return ScumSearchRequest._(
      player: player,
      hand: List.of(round.players[player].hand),
      handCounts: [for (final p in round.players) p.hand.length],
      outstanding: others,
      knownRanks: [
        for (var p = 0; p < round.numberOfPlayers; p++)
          [
            if (p != player)
              for (final c in round.players[p].receivedCards)
                if (given.contains(c) && round.players[p].hand.contains(c)) c.rank
          ]
      ],
      bestPlayer: best?.player,
      bestRank: best == null ? -1 : best.cards[0].rank.index,
      bestSize: best == null ? 0 : best.cards.length,
      passes: actions.reversed.takeWhile((a) => a.isPass).length,
    );
  }
}

/// Chooses a play by dealing the outstanding cards at random again and again
/// and playing the rest of the round out after each legal option. Stops after
/// [maxDeals] deals or [maxMillis], whichever comes first. Empty means pass.
List<PlayingCard> chooseRuthlessScumPlay(ScumSearchRequest req, Random rng,
    {int maxDeals = 4000, int maxMillis = 350}) {
  final leading = req.bestPlayer == null;
  final options = <List<PlayingCard>>[
    for (final set in setsInHand(req.hand))
      if (leading || (set.length == req.bestSize && set[0].rank.index > req.bestRank)) set,
    if (!leading) const [],
  ];
  if (options.length == 1) return options.single;
  for (final option in options) {
    if (option.length == req.hand.length) return option;
  }

  final sim = _Simulator(req, rng);
  final totals = List.filled(options.length, 0.0);
  final clock = Stopwatch()..start();
  // Every option is tried on the same deals, so luck of the deal cancels out.
  for (var deal = 1; deal <= maxDeals; deal++) {
    sim.deal();
    for (var i = 0; i < options.length; i++) {
      totals[i] += sim.playOut(options[i]);
    }
    if (deal % 16 == 0 && clock.elapsedMilliseconds >= maxMillis) break;
  }
  var best = 0;
  for (var i = 1; i < options.length; i++) {
    if (totals[i] > totals[best]) best = i;
  }
  return options[best];
}

/// [chooseRuthlessScumPlay] with its own randomness, to run in an isolate.
List<PlayingCard> computeRuthlessPlay(ScumSearchRequest req) =>
    chooseRuthlessScumPlay(req, Random());

/// Worth of each finish position: the points, plus the head start the top
/// seats carry into the next round's trade.
const _finishValue = [3.6, 2.2, 1.0, 0.0];

/// Plays rounds out on rank counts only; suits never matter in Scum.
class _Simulator {
  static const _ranks = 13;
  static const _ace = _ranks - 1;

  final ScumSearchRequest req;
  final Random rng;
  final int players;
  final List<int> _pool;
  final List<Uint8List> _dealt;
  final List<Uint8List> _held;
  final Int32List _left;

  _Simulator(this.req, this.rng)
      : players = req.handCounts.length,
        _pool = [for (final c in req.outstanding) c.rank.index],
        _dealt = List.generate(req.handCounts.length, (_) => Uint8List(_ranks)),
        _held = List.generate(req.handCounts.length, (_) => Uint8List(_ranks)),
        _left = Int32List(req.handCounts.length) {
    for (final c in req.hand) {
      _dealt[req.player][c.rank.index]++;
    }
    for (final ranks in req.knownRanks) {
      for (final rank in ranks) {
        _pool.remove(rank.index);
      }
    }
  }

  /// Deals the outstanding cards to the other players at random.
  void deal() {
    _pool.shuffle(rng);
    var next = 0;
    for (var p = 0; p < players; p++) {
      if (p == req.player) continue;
      final hand = _dealt[p]..fillRange(0, _ranks, 0);
      for (final rank in req.knownRanks[p]) {
        hand[rank.index]++;
      }
      for (var n = req.knownRanks[p].length; n < req.handCounts[p]; n++) {
        hand[_pool[next++]]++;
      }
    }
  }

  /// Value of the finish position this cat reaches after opening with [first].
  double playOut(List<PlayingCard> first) {
    var active = 0;
    for (var p = 0; p < players; p++) {
      _held[p].setAll(0, _dealt[p]);
      _left[p] = req.handCounts[p];
      if (_left[p] > 0) active++;
    }
    var position = players - active;
    var bestPlayer = req.bestPlayer ?? -1;
    var bestRank = req.bestRank;
    var bestSize = req.bestSize;
    var passes = req.passes;
    var p = req.player;
    var forced = true;

    while (true) {
      var rank = -1;
      var size = bestSize;
      if (forced) {
        forced = false;
        if (first.isNotEmpty) {
          rank = first[0].rank.index;
          size = first.length;
        }
      } else if (bestPlayer < 0) {
        rank = _lead(_held[p], _left[p]);
        size = _held[p][rank];
      } else {
        rank = _follow(_held[p], _left[p], bestRank, bestSize, _left[bestPlayer]);
      }

      if (rank < 0) {
        passes++;
      } else {
        _held[p][rank] -= size;
        _left[p] -= size;
        bestPlayer = p;
        bestRank = rank;
        bestSize = size;
        passes = 0;
        if (_left[p] == 0) {
          if (p == req.player) return _finishValue[position];
          position++;
          if (--active == 1) return _finishValue[position];
        }
      }

      // An ace, or a pass from everyone else still in, ends the trick.
      final others = _left[bestPlayer] > 0 ? active - 1 : active;
      if (bestRank == _ace || passes >= others) {
        p = bestPlayer;
        while (_left[p] == 0) {
          p = (p + 1) % players;
        }
        bestPlayer = -1;
        passes = 0;
      } else {
        do {
          p = (p + 1) % players;
        } while (_left[p] == 0);
      }
    }
  }

  /// Leads low sets first, but opens with the stronger of two last groups.
  int _lead(Uint8List hand, int left) {
    var groups = 0, top = 0, best = 0;
    var bestScore = double.infinity;
    for (var r = 0; r < _ranks; r++) {
      final n = hand[r];
      if (n == 0) continue;
      groups++;
      top = r;
      final score = r - 1.2 * n + 2 * rng.nextDouble();
      if (score < bestScore) {
        bestScore = score;
        best = r;
      }
    }
    return groups == 2 && top >= _ace - 1 ? top : best;
  }

  /// Rank to beat the current play with, or -1 to pass.
  int _follow(Uint8List hand, int left, int bestRank, int size, int leaderLeft) {
    var whole = -1, split = -1;
    for (var r = bestRank + 1; r < _ranks; r++) {
      if (hand[r] == size) {
        whole = r;
        break;
      }
      if (hand[r] > size && split < 0) split = r;
    }
    if (whole < 0 && split < 0) return -1;
    if (left == size && whole >= 0) return whole;
    final urgent = leaderLeft <= 2 || left <= 4;
    if (whole >= 0) {
      final keep = urgent ? 0.05 : const {_ace: 0.45, _ace - 1: 0.35, _ace - 2: 0.2}[whole] ?? 0.05;
      return rng.nextDouble() < keep ? -1 : whole;
    }
    return rng.nextDouble() < (urgent ? 0.6 : 0.3) ? split : -1;
  }
}
