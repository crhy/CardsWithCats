// Guards the OhHell game screen (lib/ohhell_ui.dart), which shipped untested:
// the bid stepper bounds, the three trumpCardMessage branches, the
// disallowed-bid warning, the post-bid wording, the score overlay, and the
// end-of-round result/score rows could silently change.
//
// Pins, against real OhHell engine classes (lib/ohhell/ohhell.dart) with fixed
// seeds, mirroring the Hearts/Spades/Bridge UI guards:
//   * OhHellMatchDisplay pumping in a MaterialApp (all hooks wired): a round-over
//     match renders and the end-of-round "Continue" button fires saveMatchFn; a
//     bidding round pops the BidDialog (_shouldShowHumanBidDialog).
//   * BidDialog: bidAmount starts at 1; the -/+ stepper clamps at
//     numCardsPerPlayer and 0 and disables via onPressed: null at those bounds
//     (canIncrementBid is `bidAmount < numCardsPerPlayer`, canDecrementBid is
//     `bidAmount > 0`); the -/+ digits use adjustBidTextStyle (fontSize 18); the
//     header "Trump is <symbolChar>"; the THREE trumpCardMessage branches
//     ("You have the trump card <str>" dealer 0, "<cat> has the trump card <str>"
//     dealer != 0, "After dealing, the trump card is <str>" no dealer trump); the
//     disallowed-bid warning "You may not bid <n>" and the disabled "Bid <n>"
//     button when bidAmount == disallowedBid.
//   * PostBidDialog.bidMessage(): "You bid <p0 bid>. The total of all bids is
//     <sum of bidsInOrderMade()>, for <numCardsPerPlayer> tricks." plus the
//     "Start round" button firing onConfirm.
//   * Score overlay: the toggle flips Icons.search -> Icons.search_off and shows
//     PlayerMessagesOverlay with _currentRoundScoreMessages().
//   * EndOfRoundDialog: matchOverMessage() THREE branches ("You win!" sole,
//     "You tied for the win!" tie, "You lose :(" otherwise); the round-progress
//     row renders ONLY when rules.numRoundsInMatch != null && !isMatchOver(); the
//     Previous / Round score / Total score Table rows against initialScores /
//     pointsTaken() / scores; the cat header from catImageIndices[1..3]; and the
//     Rematch + Main Menu (match over) vs Continue (match not over) button sets.
//
// Ends with tamper self-tests under build/ohhell-ui/ proving the guards are not
// vacuous: scratch copies of the lib with the canIncrementBid numCardsPerPlayer
// bound dropped, the matchOverMessage tie branch flipped, the round-progress row
// condition dropped and "Rematch" swapped for "Continue" - each must make the
// matching expect fail.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cards_with_cats/cards/card.dart';
import 'package:cards_with_cats/cards/trick.dart';
import 'package:cards_with_cats/common_ui.dart';
import 'package:cards_with_cats/ohhell/ohhell.dart';
import 'package:cards_with_cats/ohhell_ui.dart';
import 'package:cards_with_cats/soundeffects.dart';
import 'package:cards_with_cats/stats/stats_store.dart';

const c = PlayingCard.cardsFromString;

Layout makeLayout() => Layout()
  ..displaySize = const Size(800, 600)
  ..playerHeight = 80
  ..padding = EdgeInsets.zero;

// A fresh bidding OhHellRound dealt with a fixed seed.
OhHellRound dealRound({
  OhHellRuleSet? rules,
  int dealer = 3,
  int numCards = 3,
  int seed = 7,
}) =>
    OhHellRound.deal(
      rules: rules ?? OhHellRuleSet(),
      scores: [0, 0, 0, 0],
      dealer: dealer,
      numCardsPerPlayer: numCards,
      rng: Random(seed),
    );

// Flat scoring so the current round's points are all 0 and match.scores equals
// initialScores; alwaysThirteen (pointLimit 100) makes isMatchOver fire once any
// seat reaches 100.
OhHellRuleSet flatRules() => OhHellRuleSet(
      roundSequenceVariation: OhHellRoundSequenceVariation.alwaysThirteen,
      trickScoring: TrickScoring.noPointsPerTrick,
      pointsForSuccessfulBid: 0,
    );

// A match whose current round is over (hands cleared, status playing), with the
// given initialScores and per-player bids.
OhHellMatch overMatch({
  OhHellRuleSet? rules,
  required List<int> initialScores,
  required List<int> bids,
  List<Trick>? tricks,
  int seed = 7,
}) {
  final match = OhHellMatch(rules ?? flatRules(), Random(seed));
  final round = match.currentRound;
  round.status = OhHellRoundStatus.playing;
  round.initialScores = List.from(initialScores);
  for (int i = 0; i < bids.length; i++) {
    round.players[i].bid = bids[i];
  }
  round.previousTricks = tricks ?? const [];
  for (final p in round.players) p.hand.clear();
  return match;
}

// Tricks won by the given absolute player indices (one fixed lead card each).
List<Trick> wonBy(List<int> winners) => [
      for (final w in winners) Trick(0, c("2C 3C 4C 5C"), w),
    ];

void main() {
  group("OhHellMatchDisplay pumping", () {
    Widget makeDisplay(OhHellMatch match, void Function(OhHellMatch?) saveFn) {
      return MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              OhHellMatchDisplay(
                initialMatchFn: () => match,
                createMatchFn: () => OhHellMatch(OhHellRuleSet(), Random(2)),
                saveMatchFn: saveFn,
                mainMenuFn: () {},
                dialogVisible: false,
                catImageIndices: const [0, 1, 2, 3],
                tintTrumpCards: false,
                matchUpdateStream: const Stream.empty(),
                soundPlayer: SoundEffectPlayer(),
                statsStore: InMemoryStatsStore(),
              ),
            ],
          ),
        ),
      );
    }

    testWidgets("round over renders; Continue fires saveMatchFn", (tester) async {
      // Not over (19-round sequence, one round done): the dialog shows Continue,
      // whose onContinue pumps _startRound -> saveMatchFn.
      final match = overMatch(
        rules: OhHellRuleSet(), // tenToOneToTen, numRoundsInMatch 19
        initialScores: [1, 2, 3, 4],
        bids: [0, 0, 0, 0],
      );
      expect(match.currentRound.isOver(), isTrue);
      expect(match.isMatchOver(), isFalse);
      // Force the re-dealt round's dealer to 3 (firstBidder 0) so the new round
      // waits for the human bid instead of scheduling an AI-bid timer, which
      // would outlive this test.
      match.currentRound.dealer = 2;

      OhHellMatch? saved;
      int saveCalls = 0;
      await tester.pumpWidget(makeDisplay(match, (m) {
        saved = m;
        saveCalls++;
      }));
      await tester.pump();
      // The end-of-round dialog fades in over 1000 ms; settle so the button is
      // hittable.
      await tester.pump(const Duration(milliseconds: 1100));

      expect(tester.takeException(), isNull);
      expect(find.text("Continue"), findsOneWidget);

      await tester.tap(find.text("Continue"));
      await tester.pump();

      expect(saveCalls, greaterThan(0));
      expect(saved, isNotNull);
    });

    testWidgets("bidding round shows the BidDialog (_shouldShowHumanBidDialog)",
        (tester) async {
      final match = OhHellMatch(OhHellRuleSet(), Random(5));
      match.currentRound.dealer = 3; // firstBidder -> currentBidder 0
      expect(match.currentRound.status, OhHellRoundStatus.bidding);
      expect(match.currentRound.currentBidder(), 0);

      await tester.pumpWidget(makeDisplay(match, (_) {}));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text("Choose your bid"), findsOneWidget);
      expect(find.text("Bid 1"), findsOneWidget);
    });
  });

  group("BidDialog stepper bounds / trumpCardMessage / disallowed bid", () {
    Widget bidDialogWrap(OhHellRound round, {void Function(int)? onBid}) =>
        MaterialApp(
          home: Scaffold(
            body: BidDialog(
              layout: makeLayout(),
              round: round,
              onBid: onBid ?? (_) {},
              catImageIndices: const [0, 1, 2, 3],
            ),
          ),
        );

    ElevatedButton stepperButton(WidgetTester tester, String symbol) => tester
        .widget<ElevatedButton>(find
            .ancestor(
                of: find.text(symbol), matching: find.byType(ElevatedButton))
            .first);

    ElevatedButton bidButton(WidgetTester tester) => tester.widget<ElevatedButton>(
        find
            .ancestor(of: find.text("Bid 1"), matching: find.byType(ElevatedButton))
            .first);

    testWidgets("bidAmount starts at 1; -/+ digits use adjustBidTextStyle (18)",
        (tester) async {
      await tester.pumpWidget(bidDialogWrap(dealRound()));
      await tester.pump();
      expect(find.text("Choose your bid"), findsOneWidget);
      expect(find.text("1"), findsOneWidget);
      expect(find.text("Bid 1"), findsOneWidget);
      expect(tester.widget<Text>(find.text("–")).style?.fontSize, 18);
      expect(tester.widget<Text>(find.text("+")).style?.fontSize, 18);
    });

    testWidgets("header 'Trump is <symbolChar>'", (tester) async {
      final round = dealRound();
      await tester.pumpWidget(bidDialogWrap(round));
      await tester.pump();
      expect(find.text("Trump is ${round.trumpSuit.symbolChar}"), findsOneWidget);
    });

    testWidgets("+ clamps at numCardsPerPlayer and disables + there", (tester) async {
      // numCardsPerPlayer 3: 1 -> 2 -> 3, then + disabled.
      await tester.pumpWidget(bidDialogWrap(dealRound(numCards: 3)));
      await tester.pump();
      expect(stepperButton(tester, "+").onPressed, isNotNull);
      await tester.tap(find.text("+"));
      await tester.pump();
      await tester.tap(find.text("+"));
      await tester.pump();
      expect(find.text("3"), findsOneWidget);
      expect(find.text("Bid 3"), findsOneWidget);
      // canIncrementBid (bidAmount < numCardsPerPlayer) disables the + button.
      expect(stepperButton(tester, "+").onPressed, isNull);
      expect(find.text("4"), findsNothing);
    });

    testWidgets("- clamps at 0 and disables - there", (tester) async {
      await tester.pumpWidget(bidDialogWrap(dealRound(numCards: 3)));
      await tester.pump();
      expect(stepperButton(tester, "–").onPressed, isNotNull);
      await tester.tap(find.text("–"));
      await tester.pump();
      // decrementBid clamps max(bidAmount - 1, 0) -> 0; canDecrementBid
      // (bidAmount > 0) disables the - button there.
      expect(find.text("Bid 0"), findsOneWidget);
      expect(stepperButton(tester, "–").onPressed, isNull);
      expect(find.text("Bid -1"), findsNothing);
    });

    testWidgets("trumpCardMessage: 'You have the trump card' (dealer 0)",
        (tester) async {
      final round = dealRound(
        rules: OhHellRuleSet(trumpMethod: TrumpMethod.dealerLastCard),
        dealer: 0,
      );
      expect(round.dealerHasTrumpCard(), isTrue);
      expect(round.dealer, 0);
      await tester.pumpWidget(bidDialogWrap(round));
      await tester.pump();
      expect(
        find.text("You have the trump card ${round.trumpCard.symbolString()}"),
        findsOneWidget,
      );
      expect(find.textContaining(" has the trump card "), findsNothing);
    });

    testWidgets("trumpCardMessage: cat + ' has the trump card' (dealer != 0)",
        (tester) async {
      final round = dealRound(
        rules: OhHellRuleSet(trumpMethod: TrumpMethod.dealerLastCard),
        dealer: 2,
      );
      expect(round.dealerHasTrumpCard(), isTrue);
      expect(round.dealer, 2);
      await tester.pumpWidget(bidDialogWrap(round));
      await tester.pump();
      expect(
        find.text(" has the trump card ${round.trumpCard.symbolString()}"),
        findsOneWidget,
      );
      expect(find.textContaining("You have the trump card"), findsNothing);
      // The dealer's cat image comes from catImageIndices[dealer] = index 2.
      final assetNames = tester
          .widgetList<Image>(find.byType(Image))
          .map((w) => (w.image as AssetImage).assetName)
          .toList();
      expect(assetNames, contains("assets/cats/cat3.png"));
    });

    testWidgets("trumpCardMessage: 'After dealing, the trump card is' (no dealer trump)",
        (tester) async {
      final round = dealRound(
        rules: OhHellRuleSet(trumpMethod: TrumpMethod.firstCardAfterDeal),
        numCards: 3, // 3*4 < 52, so the trump card is not dealt to any hand
      );
      expect(round.dealerHasTrumpCard(), isFalse);
      await tester.pumpWidget(bidDialogWrap(round));
      await tester.pump();
      expect(
        find.text("After dealing, the trump card is ${round.trumpCard.symbolString()}"),
        findsOneWidget,
      );
    });

    testWidgets("no disallowed bid: no warning, 'Bid 1' enabled", (tester) async {
      // bidTotalCantEqualTricks false (default) -> disallowedBid null.
      await tester.pumpWidget(bidDialogWrap(dealRound(numCards: 3)));
      await tester.pump();
      expect(find.textContaining("You may not bid"), findsNothing);
      expect(bidButton(tester).onPressed, isNotNull);
    });

    testWidgets("disallowed bid: 'You may not bid 1' and 'Bid 1' disabled",
        (tester) async {
      // Three seats bid (1,1,0 = 2 of 3); the human (dealer 3 -> bidder 0) is the
      // last unbidding player, so a bid of 1 would make the total equal tricks.
      final round = dealRound(
        rules: OhHellRuleSet(bidTotalCantEqualTricks: true),
        dealer: 3,
        numCards: 3,
      );
      round.setBidForPlayer(bid: 1, playerIndex: 1);
      round.setBidForPlayer(bid: 1, playerIndex: 2);
      round.setBidForPlayer(bid: 0, playerIndex: 3);
      expect(round.disallowedBidForCurrentBidder(), 1);

      await tester.pumpWidget(bidDialogWrap(round));
      await tester.pump();
      expect(find.text("You may not bid 1"), findsOneWidget);
      // bidAmount starts at 1 == disallowedBid -> the "Bid 1" button is disabled.
      expect(find.text("Bid 1"), findsOneWidget);
      expect(bidButton(tester).onPressed, isNull);
    });
  });

  group("PostBidDialog bidMessage / Start round", () {
    OhHellRound biddingDone({
      int dealer = 0,
      int numCards = 3,
      required List<int> bids,
    }) {
      final round = dealRound(dealer: dealer, numCards: numCards);
      for (int i = 0; i < bids.length; i++) round.players[i].bid = bids[i];
      return round;
    }

    test("bidMessage: 'You bid N. The total of all bids is S, for K tricks.'",
        () {
      final round = biddingDone(dealer: 0, numCards: 3, bids: [2, 1, 0, 1]);
      // firstBidder = (dealer+1)%4 = 1 -> bids p1,p2,p3,p0 = 1,0,1,2 = 4.
      final d =
          PostBidDialog(layout: makeLayout(), round: round, onConfirm: () {});
      expect(
        d.bidMessage(),
        "You bid 2. The total of all bids is 4, for 3 tricks.",
      );
    });

    testWidgets("'Start round' fires onConfirm", (tester) async {
      bool confirmed = false;
      final round = biddingDone(dealer: 0, numCards: 3, bids: [2, 1, 0, 1]);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PostBidDialog(
            layout: makeLayout(),
            round: round,
            onConfirm: () => confirmed = true,
          ),
        ),
      ));
      await tester.pump();
      expect(find.text("Start round"), findsOneWidget);
      await tester.tap(find.text("Start round"));
      await tester.pump();
      expect(confirmed, isTrue);
    });
  });

  group("Score overlay toggle / messages", () {
    OhHellMatch playingHumanTurn() {
      final match = OhHellMatch(OhHellRuleSet(), Random(9));
      final round = match.currentRound;
      round.currentTrick = TrickInProgress(0); // human (0) leads
      round.initialScores = [10, 20, 30, 40];
      for (int i = 0; i < 4; i++) round.setBidForPlayer(bid: 0, playerIndex: i); // -> playing
      expect(round.status, OhHellRoundStatus.playing);
      expect(round.currentPlayerIndex(), 0);
      expect(round.isOver(), isFalse);
      return match;
    }

    Widget makeDisplay(OhHellMatch match) => MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                OhHellMatchDisplay(
                  initialMatchFn: () => match,
                  createMatchFn: () => OhHellMatch(OhHellRuleSet(), Random(2)),
                  saveMatchFn: (_) {},
                  mainMenuFn: () {},
                  dialogVisible: false,
                  catImageIndices: const [0, 1, 2, 3],
                  tintTrumpCards: false,
                  matchUpdateStream: const Stream.empty(),
                  soundPlayer: SoundEffectPlayer(),
                  statsStore: InMemoryStatsStore(),
                ),
              ],
            ),
          ),
        );

    testWidgets("toggle flips search -> search_off and shows the messages",
        (tester) async {
      await tester.pumpWidget(makeDisplay(playingHumanTurn()));
      await tester.pump();
      expect(tester.takeException(), isNull);

      // Off: the toggle shows Icons.search and no overlay yet.
      expect(find.byIcon(Icons.search), findsOneWidget);
      expect(find.byIcon(Icons.search_off), findsNothing);
      expect(find.text("Score: 10\nBid 0, Took 0"), findsNothing);

      // Tap the score-overlay toggle.
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pump();

      // On: the toggle now shows Icons.search_off and the per-player messages.
      expect(find.byIcon(Icons.search_off), findsOneWidget);
      expect(find.byIcon(Icons.search), findsNothing);
      expect(find.text("Score: 10\nBid 0, Took 0"), findsOneWidget);
      expect(find.text("Score: 20\nBid 0, Took 0"), findsOneWidget);
      expect(find.text("Score: 30\nBid 0, Took 0"), findsOneWidget);
      expect(find.text("Score: 40\nBid 0, Took 0"), findsOneWidget);
    });
  });

  group("EndOfRoundDialog", () {
    Future<void> pumpDialog(WidgetTester tester, OhHellMatch match,
        {List<int> catImageIndices = const [0, 1, 2, 3]}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: EndOfRoundDialog(
            layout: makeLayout(),
            match: match,
            onContinue: () {},
            onMainMenu: () {},
            catImageIndices: catImageIndices,
          ),
        ),
      ));
      await tester.pump();
      // Settle the 1000 ms fade so the dialog is fully visible.
      await tester.pump(const Duration(milliseconds: 1100));
    }

    testWidgets("matchOverMessage: 'You win!' when player 0 is the sole winner",
        (tester) async {
      final match = overMatch(initialScores: [100, 0, 0, 0], bids: [0, 0, 0, 0]);
      expect(match.isMatchOver(), isTrue);
      expect(match.winningPlayers(), [0]);
      await pumpDialog(tester, match);
      expect(find.text("You win!"), findsOneWidget);
      expect(find.text("You tied for the win!"), findsNothing);
      expect(find.text("You lose :("), findsNothing);
    });

    testWidgets("matchOverMessage: 'You tied for the win!' when player 0 ties",
        (tester) async {
      final match =
          overMatch(initialScores: [100, 100, 0, 0], bids: [0, 0, 0, 0]);
      expect(match.isMatchOver(), isTrue);
      expect(match.winningPlayers(), containsAll([0, 1]));
      await pumpDialog(tester, match);
      expect(find.text("You tied for the win!"), findsOneWidget);
      expect(find.text("You win!"), findsNothing);
      expect(find.text("You lose :("), findsNothing);
    });

    testWidgets(
        "matchOverMessage: 'You lose :(' when player 0 is not the winner",
        (tester) async {
      final match =
          overMatch(initialScores: [0, 100, 0, 0], bids: [0, 0, 0, 0]);
      expect(match.isMatchOver(), isTrue);
      expect(match.winningPlayers().contains(0), isFalse);
      await pumpDialog(tester, match);
      expect(find.text("You lose :("), findsOneWidget);
      expect(find.text("You win!"), findsNothing);
      expect(find.text("You tied for the win!"), findsNothing);
    });

    testWidgets("round-progress row only when numRoundsInMatch != null && !over",
        (tester) async {
      // Not over (19-round sequence, one round done): the row shows.
      final notOver = overMatch(
        rules: OhHellRuleSet(), // tenToOneToTen -> numRoundsInMatch 19
        initialScores: [1, 2, 3, 4],
        bids: [0, 0, 0, 0],
      );
      expect(notOver.rules.numRoundsInMatch, 19);
      expect(notOver.isMatchOver(), isFalse);
      await pumpDialog(tester, notOver);
      expect(find.text("Round 1 of 19"), findsOneWidget);

      // alwaysThirteen -> numRoundsInMatch null: the row never shows.
      final nullRounds = overMatch(
        rules: flatRules(),
        initialScores: [100, 0, 0, 0],
        bids: [0, 0, 0, 0],
      );
      expect(nullRounds.rules.numRoundsInMatch, isNull);
      await pumpDialog(tester, nullRounds);
      expect(find.text("Round 1 of null"), findsNothing);
    });

    testWidgets("Previous / Round score / Total score rows match the engine",
        (tester) async {
      // tenToOneToTen so the match is not over and the table renders without the
      // win/lose header. Distinct values per cell so each is findable once.
      //   initialScores = [11, 22, 33, 44]
      //   pointsTaken   = [ 1,  2,  3,  4]   (tricks won by p0..p3)
      //   match.scores  = [12, 24, 36, 48]
      final match = overMatch(
        rules: OhHellRuleSet(), // onePointPerTrickAlways (default)
        initialScores: [11, 22, 33, 44],
        bids: [0, 0, 0, 0],
        tricks: wonBy([0, 1, 1, 2, 2, 2, 3, 3, 3, 3]),
      );
      expect(
        match.currentRound.pointsTaken().map((r) => r.totalRoundPoints).toList(),
        [1, 2, 3, 4],
      );
      expect(match.scores, [12, 24, 36, 48]);
      await pumpDialog(tester, match);

      // Row labels.
      expect(find.text("Previous"), findsOneWidget);
      expect(find.text("Round score"), findsOneWidget);
      expect(find.text("Total score"), findsOneWidget);
      // Header cells ("You").
      expect(find.text("You"), findsOneWidget);

      // Previous row = initialScores.
      for (final v in ["11", "22", "33", "44"]) {
        expect(find.text(v), findsOneWidget, reason: "Previous row missing $v");
      }
      // Round score row = pointsTaken().
      for (final v in ["1", "2", "3", "4"]) {
        expect(find.text(v), findsOneWidget,
            reason: "Round score row missing $v");
      }
      // Total score row = match.scores.
      for (final v in ["12", "24", "36", "48"]) {
        expect(find.text(v), findsOneWidget, reason: "Total score row missing $v");
      }
    });

    testWidgets("cat header images come from catImageIndices[1..3]",
        (tester) async {
      final match = overMatch(
        rules: OhHellRuleSet(),
        initialScores: [1, 2, 3, 4],
        bids: [0, 0, 0, 0],
      );
      await pumpDialog(tester, match, catImageIndices: const [0, 1, 2, 3]);
      final assetNames = tester
          .widgetList<Image>(find.byType(Image))
          .map((w) => (w.image as AssetImage).assetName)
          .toList();
      // The header uses catImageIndices[1], [2], [3] -> cat2, cat3, cat4.
      expect(
        assetNames.where((n) => n.startsWith("assets/cats/")).toList(),
        containsAll([
          "assets/cats/cat2.png",
          "assets/cats/cat3.png",
          "assets/cats/cat4.png",
        ]),
      );
      // catImageIndices[0] is NOT used by the header.
      expect(assetNames, isNot(contains("assets/cats/cat1.png")));
    });

    testWidgets("not-over shows Continue only; over shows Rematch + Main Menu",
        (tester) async {
      // Not over: 19-round sequence, one round done.
      final notOver = overMatch(
        rules: OhHellRuleSet(),
        initialScores: [1, 2, 3, 4],
        bids: [0, 0, 0, 0],
      );
      expect(notOver.isMatchOver(), isFalse);
      await pumpDialog(tester, notOver);
      expect(find.text("Continue"), findsOneWidget);
      expect(find.text("Rematch"), findsNothing);
      expect(find.text("Main Menu"), findsNothing);

      // Over: alwaysThirteen, one seat at 100.
      final over = overMatch(
        rules: flatRules(),
        initialScores: [100, 0, 0, 0],
        bids: [0, 0, 0, 0],
      );
      expect(over.isMatchOver(), isTrue);
      await pumpDialog(tester, over);
      expect(find.text("Rematch"), findsOneWidget);
      expect(find.text("Main Menu"), findsOneWidget);
      expect(find.text("Continue"), findsNothing);
    });
  });

  group("tamper self-tests (scratch copies under build/ohhell-ui)", () {
    final tamperDir = Directory("build/ohhell-ui");

    // ohhell_ui.dart uses relative imports; rewrite them to package: so the
    // scratch copies compile from build/ohhell-ui/.
    String packageImports(String src) => src
        .replaceAll("import 'common_ui.dart';",
            "import 'package:cards_with_cats/common_ui.dart';")
        .replaceAll("import 'cards/card.dart';",
            "import 'package:cards_with_cats/cards/card.dart';")
        .replaceAll("import 'cards/rollout.dart';",
            "import 'package:cards_with_cats/cards/rollout.dart';")
        .replaceAll("import 'ohhell/ohhell.dart';",
            "import 'package:cards_with_cats/ohhell/ohhell.dart';")
        .replaceAll("import 'ohhell/ohhell_ai.dart';",
            "import 'package:cards_with_cats/ohhell/ohhell_ai.dart';")
        .replaceAll("import 'ohhell/ohhell_stats.dart';",
            "import 'package:cards_with_cats/ohhell/ohhell_stats.dart';");

    setUpAll(() {
      if (tamperDir.existsSync()) tamperDir.deleteSync(recursive: true);
      tamperDir.createSync(recursive: true);
      final cleanSrc =
          packageImports(File("lib/ohhell_ui.dart").readAsStringSync());

      void write(String name, String content) =>
          File("${tamperDir.path}/$name").writeAsStringSync(content);

      write("ohhell_ui_clean.dart", cleanSrc);

      // Tamper 1: drop the numCardsPerPlayer bound in canIncrementBid (the +
      // button stays live above the bound).
      final inc = cleanSrc.replaceAll(
          "bool canIncrementBid() => (bidAmount < widget.round.numCardsPerPlayer);",
          "bool canIncrementBid() => true;");
      expect(inc, isNot(cleanSrc),
          reason: "canIncrementBid tamper did not actually modify the source");
      write("ohhell_ui_inc.dart", inc);

      // Tamper 2: flip the matchOverMessage tie branch.
      final tie = cleanSrc.replaceAll(
          'return (p.length == 1) ? "You win!" : "You tied for the win!";',
          'return (p.length == 1) ? "You tied for the win!" : "You win!";');
      expect(tie, isNot(cleanSrc),
          reason: "tie-branch tamper did not actually modify the source");
      write("ohhell_ui_tie.dart", tie);

      // Tamper 3: drop the round-progress row condition (always render it).
      final progress = cleanSrc.replaceAll(
          "if (match.rules.numRoundsInMatch != null && !match.isMatchOver())",
          "if (true)");
      expect(progress, isNot(cleanSrc),
          reason: "round-progress condition tamper did not modify the source");
      write("ohhell_ui_progress.dart", progress);

      // Tamper 4: swap the match-over "Rematch" button for "Continue".
      final btn = cleanSrc.replaceAll(
          'child: const Text("Rematch"),', 'child: const Text("Continue"),');
      expect(btn, isNot(cleanSrc),
          reason: "Rematch->Continue tamper did not modify the source");
      write("ohhell_ui_btn.dart", btn);

      // A single verify_test.dart that imports every tampered copy and runs the
      // original test's pinned expects against each. Every expect below is what
      // the clean test asserts; running it against a tampered copy must make at
      // least one expect fail.
      write("verify_test.dart", r'''
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cards_with_cats/common_ui.dart';
import 'package:cards_with_cats/ohhell/ohhell.dart';

import 'ohhell_ui_inc.dart' as inc;
import 'ohhell_ui_tie.dart' as tie;
import 'ohhell_ui_progress.dart' as progress;
import 'ohhell_ui_btn.dart' as btn;

Layout makeLayout() => Layout()
  ..displaySize = const Size(800, 600)
  ..playerHeight = 80
  ..padding = EdgeInsets.zero;

OhHellRound dealRound({int numCards = 3, int seed = 7}) =>
    OhHellRound.deal(
      rules: OhHellRuleSet(),
      scores: [0, 0, 0, 0],
      dealer: 3,
      numCardsPerPlayer: numCards,
      rng: Random(seed),
    );

OhHellRuleSet flatRules() => OhHellRuleSet(
      roundSequenceVariation: OhHellRoundSequenceVariation.alwaysThirteen,
      trickScoring: TrickScoring.noPointsPerTrick,
      pointsForSuccessfulBid: 0,
    );

OhHellMatch overMatch({OhHellRuleSet? rules, required List<int> initialScores,
    List<int> bids = const [0, 0, 0, 0], int seed = 7}) {
  final match = OhHellMatch(rules ?? flatRules(), Random(seed));
  final round = match.currentRound;
  round.status = OhHellRoundStatus.playing;
  round.initialScores = List.from(initialScores);
  for (int i = 0; i < bids.length; i++) round.players[i].bid = bids[i];
  for (final p in round.players) p.hand.clear();
  return match;
}

void main() {
  testWidgets(
      "canIncrementBid numCardsPerPlayer bound dropped breaks the + disabled-at-bound pin",
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: inc.BidDialog(
          layout: makeLayout(),
          round: dealRound(numCards: 3),
          onBid: (_) {},
          catImageIndices: const [0, 1, 2, 3],
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.text("+"));
    await tester.pump();
    await tester.tap(find.text("+"));
    await tester.pump();
    // Original pin: at the bound (3) the + button is disabled (onPressed null).
    final plus = tester.widget<ElevatedButton>(
        find.ancestor(of: find.text("+"), matching: find.byType(ElevatedButton))
            .first);
    expect(plus.onPressed, isNull);
  });

  testWidgets("dropped tie branch breaks the 'You win!' pin", (tester) async {
    final match = overMatch(initialScores: [100, 0, 0, 0]);
    expect(match.winningPlayers(), [0]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: tie.EndOfRoundDialog(
          layout: makeLayout(),
          match: match,
          onContinue: () {},
          onMainMenu: () {},
          catImageIndices: const [0, 1, 2, 3],
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));
    // Original pin: a sole winner shows "You win!".
    expect(find.text("You win!"), findsOneWidget);
  });

  testWidgets("dropped round-progress condition breaks the absent-row pin",
      (tester) async {
    final match = overMatch(rules: flatRules(), initialScores: [100, 0, 0, 0]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: progress.EndOfRoundDialog(
          layout: makeLayout(),
          match: match,
          onContinue: () {},
          onMainMenu: () {},
          catImageIndices: const [0, 1, 2, 3],
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));
    // Original pin: alwaysThirteen (numRoundsInMatch null) shows no progress row.
    expect(find.text("Round 1 of null"), findsNothing);
  });

  testWidgets("Rematch -> Continue breaks the Rematch pin", (tester) async {
    final match = overMatch(initialScores: [100, 0, 0, 0]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: btn.EndOfRoundDialog(
          layout: makeLayout(),
          match: match,
          onContinue: () {},
          onMainMenu: () {},
          catImageIndices: const [0, 1, 2, 3],
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));
    // Original pin: an over match shows Rematch.
    expect(find.text("Rematch"), findsOneWidget);
  });
}
''');
    });

    tearDownAll(() {
      if (tamperDir.existsSync()) tamperDir.deleteSync(recursive: true);
    });

    test("every tamper makes the matching original expect fail", () {
      final flutter = File(
          "${Platform.environment['FLUTTER_ROOT'] ?? '/home/rhy/flutter'}/bin/flutter");
      expect(flutter.existsSync(), isTrue, reason: "flutter binary not found");
      final result = Process.runSync(
        flutter.path,
        ["test", "--reporter=expanded", "build/ohhell-ui/verify_test.dart"],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      final out = (result.stdout as String) + (result.stderr as String);
      expect(result.exitCode, isNot(0),
          reason: "tampered copies must break the original pins; output:\n$out");
      // Each of the four tampered pins must fail (flutter test prints "<name> [E]").
      for (final label in [
        "canIncrementBid numCardsPerPlayer bound dropped breaks the + disabled-at-bound pin",
        "dropped tie branch breaks the 'You win!' pin",
        "dropped round-progress condition breaks the absent-row pin",
        "Rematch -> Continue breaks the Rematch pin",
      ]) {
        expect(out, contains("$label [E]"),
            reason: "verify test did not fail '$label'; output:\n$out");
      }
    });
  });
}
