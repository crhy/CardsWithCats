// Guards the Bridge game screen (lib/bridge_ui.dart), which shipped untested:
// the bid stepper bounds, the contract-suit picker, the post-bid contract
// wording and the end-of-round result/score rows could silently change.
//
// Pins, against real Bridge engine classes (lib/bridge/bridge.dart) with fixed
// seeds, mirroring f334's Hearts and f342's Spades UI guards:
//   * BridgeMatchDisplay pumping in a MaterialApp (all hooks wired): a round-over
//     match renders and shows the end-of-round dialog; its "Rematch" button
//     re-deals via createMatchFn and fires saveMatchFn, its "Main Menu" button
//     fires saveMatchFn(null) + mainMenuFn, and a bidding round shows the
//     BidDialog (the _shouldShowBidDialog hook).
//   * BidDialog: contractBid starts ContractBid(1, Suit.clubs) ("Bid 1♣"), the
//     -/+ stepper clamps at 1 and 7 and disables via onPressed: null at those
//     bounds (canDecrementBid is `count > 1`, canIncrementBid is `count < 7`),
//     the digits use adjustBidTextStyle (fontSize 18); the SegmentedButton<Suit?>
//     covers ♣ ♦ ♥ ♠ and NT; the "Bid <symbolString()>" / "Pass" / "Double" /
//     "Redouble" / "Reset" button set (Double disabled and Redouble absent for
//     an empty history, Redouble offered - Double gone - after a contract and
//     a double) and that Bid/Pass fire onBid and Reset fires onResetBids.
//   * PostBidDialog.contractMessage(): "The hand is passed out." when
//     round.contract == null, else "The contract is <bid><''| doubled|
//     redoubled> by <South|West|North|East>"; plus the "Start round" /
//     "Reset bidding" buttons firing onConfirm / onResetBids.
//   * EndOfRoundDialog: roundResultDescription() = "Passed out" when
//     round.isPassedOut(), else "<bid> by <'SWNE'[declarer]>, made
//     <tricksOver + bid.count>" or "down <-tricksOver>"; the
//     "Score: <contractScoreForPlayer(0)>" row; and the Rematch + Main Menu
//     button set when match.isMatchOver(). The "Continue" branch is NOT
//     reachable here: BridgeMatch.isMatchOver() is exactly currentRound.isOver()
//     and contractScoreForPlayer() throws for a not-over round, so that pin is
//     the isMatchOver/isOver tie itself (pinned below), not a rendered
//     "Continue" button.
//
// Ends with tamper self-tests under build/bridge-ui/ proving the guards are not
// vacuous: scratch copies of the lib with the canIncrementBid `<` dropped to
// `<=`, canDecrementBid `>` raised to `>=`, the isPassedOut branch of
// roundResultDescription flipped, the PostBidDialog South/North declarer names
// swapped, "Rematch" swapped for "Continue" and the "NT" segment label renamed
// - each must make the matching expect fail.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cards_with_cats/bridge/bridge.dart';
import 'package:cards_with_cats/bridge_ui.dart';
import 'package:cards_with_cats/cards/card.dart';
import 'package:cards_with_cats/common_ui.dart';
import 'package:cards_with_cats/soundeffects.dart';
import 'package:cards_with_cats/stats/stats_store.dart';

import 'dart:math';

Layout makeLayout() => Layout()
  ..displaySize = const Size(800, 600)
  ..playerHeight = 80
  ..padding = EdgeInsets.zero;

// A BridgeRound built straight from JSON, so hands / bids / tricks / contract
// are all fixed while the real engine classes do the scoring.
BridgeRound roundFrom({
  String status = "playing",
  int dealer = 0,
  List<Map<String, dynamic>> bids = const [],
  List<Map<String, dynamic>> tricks = const [],
  Map<String, dynamic>? contract,
  List<String> hands = const ["", "", "", ""],
}) {
  return BridgeRound.fromJson({
    "status": status,
    "players": [for (final h in hands) {"hand": h}],
    "dealer": dealer,
    "bidHistory": bids,
    "currentTrick": {"leader": dealer, "cards": ""},
    "previousTricks": tricks,
    "contract": contract,
  });
}

BridgeMatch matchWith(BridgeRound round) {
  final match = BridgeMatch(Random(3));
  match.currentRound = round;
  return match;
}

// 4 bids (one contract + three passes): bidding is over, not passed out.
List<Map<String, dynamic>> contractThenPasses(String bid) => [
      {"player": 0, "bidType": "contract", "contractBid": bid},
      {"player": 1, "bidType": "pass", "contractBid": null},
      {"player": 2, "bidType": "pass", "contractBid": null},
      {"player": 3, "bidType": "pass", "contractBid": null},
    ];

List<Map<String, dynamic>> passedOutBids() => [
      for (int p = 0; p < 4; p++)
        {"player": p, "bidType": "pass", "contractBid": null},
    ];

// Tricks won by the given player indices (winner is an absolute player index).
List<Map<String, dynamic>> wonBy(List<int> winners) => [
      for (var i = 0; i < winners.length; i++)
        {"leader": i % 4, "cards": "2S 3S 4S 5S", "winner": winners[i]},
    ];

// 2S by declarer 0, 10 tricks taken by declarer/dummy: made 2 over ->
// tricksTakenByDeclarerOverContract() == 2, score 2*30 + 2*30 + 50 = 170.
BridgeRound madeRound() => roundFrom(
      bids: contractThenPasses("2S"),
      tricks: wonBy([0, 2, 0, 2, 0, 2, 0, 2, 0, 2]),
      contract: {
        "bid": "2S",
        "doubled": "none",
        "declarer": 0,
        "isVulnerable": false,
      },
    );

// 1S by declarer 0, only 6 tricks: down 1 -> -50 for the declarer side.
BridgeRound downOneRound() => roundFrom(
      bids: contractThenPasses("1S"),
      tricks: wonBy([0, 2, 0, 2, 0, 2]),
      contract: {
        "bid": "1S",
        "doubled": "none",
        "declarer": 0,
        "isVulnerable": false,
      },
    );

BridgeRound passedOutRound() => roundFrom(bids: passedOutBids());

void main() {
  group("BridgeMatchDisplay pumping", () {
    Widget makeDisplay(BridgeMatch match, void Function(BridgeMatch?) saveFn,
        {void Function()? mainMenuFn}) {
      return MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              BridgeMatchDisplay(
                initialMatchFn: () => match,
                createMatchFn: () => BridgeMatch(Random(2)),
                saveMatchFn: saveFn,
                mainMenuFn: mainMenuFn ?? (() {}),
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

    Future<void> pumpDisplay(WidgetTester tester, Widget display) async {
      await tester.pumpWidget(display);
      await tester.pump();
      // The end-of-round dialog fades in over 1000 ms; settle so its buttons
      // are hittable.
      await tester.pump(const Duration(milliseconds: 1100));
    }

    testWidgets(
        "round over renders; 'Rematch' re-deals (createMatchFn) and fires saveMatchFn",
        (tester) async {
      final match = matchWith(madeRound());
      expect(match.currentRound.isOver(), isTrue);
      expect(match.isMatchOver(), isTrue);

      BridgeMatch? saved;
      int saveCalls = 0;
      await pumpDisplay(tester, makeDisplay(match, (m) {
        saved = m;
        saveCalls++;
      }));

      // The human's hand, the tricks and the end-of-round dialog are on
      // screen: the display did not crash.
      expect(tester.takeException(), isNull);
      expect(find.text("2♠ by S, made 4"), findsOneWidget);
      expect(find.text("Score: 170"), findsOneWidget);
      expect(find.text("Rematch"), findsOneWidget);
      expect(find.text("Main Menu"), findsOneWidget);
      final dealtSaveCalls = saveCalls;

      // Rematch -> onContinue -> _startRound: the match is over, so
      // createMatchFn deals a fresh round and saveMatchFn fires with it.
      await tester.tap(find.text("Rematch"));
      await tester.pump();

      expect(saveCalls, greaterThan(dealtSaveCalls));
      expect(saved, isNotNull);
      expect(saved!.currentRound.players.map((p) => p.hand.length),
          everyElement(13));
      expect(saved!.currentRound.status, BridgeRoundStatus.bidding);
    });

    testWidgets("'Main Menu' fires saveMatchFn(null) and mainMenuFn",
        (tester) async {
      final match = matchWith(madeRound());
      int menuCalls = 0;
      Object? saved = const Object();
      await pumpDisplay(tester, makeDisplay(match, (m) => saved = m,
          mainMenuFn: () => menuCalls++));

      await tester.tap(find.text("Main Menu"));
      await tester.pump();

      expect(menuCalls, 1);
      expect(saved, isNull);
    });

    testWidgets("bidding round shows the BidDialog (_shouldShowBidDialog)",
        (tester) async {
      final round = roundFrom(
        status: "bidding",
        hands: const ["2S 3S 4S 5S", "6S 7S 8S 9S", "2H 3H 4H 5H", "6H 7H 8H 9H"],
      );
      final match = matchWith(round);
      expect(match.isMatchOver(), isFalse);

      await tester.pumpWidget(makeDisplay(match, (_) {}));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text("Bid 1♣"), findsOneWidget);
      expect(find.text("Reset"), findsOneWidget);
      expect(find.text("Start round"), findsNothing);
    });
  });

  group("BidDialog stepper bounds / suit picker / buttons", () {
    final recordedBids = <PlayerBid>[];
    BridgeRound biddingRound({
      List<Map<String, dynamic>> bids = const [],
      int dealer = 0,
    }) =>
        roundFrom(status: "bidding", dealer: dealer, bids: bids);

    Widget bidDialog(BridgeRound round) => MaterialApp(
          home: Scaffold(
            body: BidDialog(
              layout: makeLayout(),
              round: round,
              onBid: recordedBids.add,
              onResetBids: () {},
              catImageIndices: const [0, 1, 2, 3],
            ),
          ),
        );

    ElevatedButton stepperButton(WidgetTester tester, String symbol) => tester
        .widget<ElevatedButton>(find
            .ancestor(
                of: find.text(symbol), matching: find.byType(ElevatedButton))
            .first);

    testWidgets("initial contract is 1♣; the +/- digits use adjustBidTextStyle",
        (tester) async {
      await tester.pumpWidget(bidDialog(biddingRound()));
      await tester.pump();
      expect(find.text("1"), findsOneWidget);
      expect(find.text("Bid 1♣"), findsOneWidget);
      expect(tester.widget<Text>(find.text("\u2013")).style?.fontSize, 18);
      expect(tester.widget<Text>(find.text("+")).style?.fontSize, 18);
    });

    testWidgets("+ clamps at 7 ('Bid 7♣') and disables the + button there",
        (tester) async {
      await tester.pumpWidget(bidDialog(biddingRound()));
      await tester.pump();
      // Below the bound the + button is live.
      expect(stepperButton(tester, "+").onPressed, isNotNull);
      for (var i = 0; i < 6; i++) {
        await tester.tap(find.text("+"));
        await tester.pump();
      }
      // At the bound the count is clamped to 7...
      expect(find.text("7"), findsOneWidget);
      expect(find.text("Bid 7♣"), findsOneWidget);
      // ...and canIncrementBid (contractBid.count < 7) disables the + button.
      expect(stepperButton(tester, "+").onPressed, isNull);
      // No bid above 7 is reachable.
      expect(find.text("8"), findsNothing);
    });

    testWidgets("- clamps at 1 and disables the - button there", (tester) async {
      await tester.pumpWidget(bidDialog(biddingRound()));
      await tester.pump();
      // canDecrementBid (contractBid.count > 1) disables the - button at 1,
      // and decrementBid early-returns there anyway.
      expect(stepperButton(tester, "\u2013").onPressed, isNull);
      await tester.tap(find.text("\u2013"));
      await tester.pump();
      expect(find.text("1"), findsOneWidget);
      expect(find.text("0"), findsNothing);
      expect(find.text("Bid 0♣"), findsNothing);
    });

    testWidgets("SegmentedButton suits are ♣ ♦ ♥ ♠ NT, starting on ♣",
        (tester) async {
      await tester.pumpWidget(bidDialog(biddingRound()));
      await tester.pump();
      for (final label in ["♣", "♦", "♥", "♠", "NT"]) {
        expect(find.text(label), findsOneWidget,
            reason: "missing suit segment $label");
      }
      final button =
          tester.widget<SegmentedButton<Suit?>>(find.byType(SegmentedButton<Suit?>));
      expect(button.segments.map((s) => s.value),
          [Suit.clubs, Suit.diamonds, Suit.hearts, Suit.spades, null]);
      expect(button.selected, {Suit.clubs});
    });

    testWidgets("picking NT re-labels the contract button 'Bid 1NT'",
        (tester) async {
      await tester.pumpWidget(bidDialog(biddingRound()));
      await tester.pump();
      await tester.tap(find.text("NT"));
      await tester.pump();
      expect(find.text("Bid 1NT"), findsOneWidget);
      expect(find.text("Bid 1♣"), findsNothing);
    });

    testWidgets("empty history: Bid/Pass/Reset fire, Double disabled, no Redouble",
        (tester) async {
      recordedBids.clear();
      await tester.pumpWidget(bidDialog(biddingRound()));
      await tester.pump();
      expect(find.text("Pass"), findsOneWidget);
      expect(find.text("Reset"), findsOneWidget);
      // canCurrentBidderDouble([]) is false, so Double is shown but disabled...
      expect(find.text("Double"), findsOneWidget);
      expect(tester
          .widget<ElevatedButton>(find.ancestor(
              of: find.text("Double"), matching: find.byType(ElevatedButton)))
          .onPressed, isNull);
      // ...and canCurrentBidderRedouble([]) is false, so Redouble is absent.
      expect(find.text("Redouble"), findsNothing);

      await tester.tap(find.text("Pass"));
      await tester.pump();
      await tester.tap(find.text("Bid 1♣"));
      await tester.pump();
      expect(recordedBids.map((b) => b.action.bidType),
          [BidType.pass, BidType.contract]);
      expect(recordedBids[1].action.contractBid, ContractBid(1, Suit.clubs));
    });

    testWidgets("after pass-pass-1♠-X: Redouble offered, Double gone, Bid disabled",
        (tester) async {
      recordedBids.clear();
      // Players 1-3 have passed / bid 1♠ / doubled; the human (player 0) is
      // the current bidder and may redouble.
      final round = biddingRound(bids: [
        {"player": 0, "bidType": "pass", "contractBid": null},
        {"player": 1, "bidType": "pass", "contractBid": null},
        {"player": 2, "bidType": "contract", "contractBid": "1S"},
        {"player": 3, "bidType": "double", "contractBid": null},
      ]);
      expect(round.currentBidder(), 0);
      await tester.pumpWidget(bidDialog(round));
      await tester.pump();

      // The bidding history table shows the played-out bids.
      expect(find.text("1♠"), findsOneWidget);
      expect(find.text("X"), findsOneWidget);
      expect(find.text("?"), findsOneWidget);
      expect(find.text("-"), findsNWidgets(2));

      expect(find.text("Redouble"), findsOneWidget);
      expect(tester
          .widget<ElevatedButton>(find.ancestor(
              of: find.text("Redouble"), matching: find.byType(ElevatedButton)))
          .onPressed, isNotNull);
      // The Double button is replaced by Redouble (if (!canRedouble())).
      expect(find.text("Double"), findsNothing);
      // 1♣ is not higher than the live 1♠, so Bid is shown but disabled;
      // it IS the human's turn, so Pass is live.
      expect(find.text("Bid 1♣"), findsOneWidget);
      expect(tester
          .widget<ElevatedButton>(find.ancestor(
              of: find.text("Bid 1♣"), matching: find.byType(ElevatedButton)))
          .onPressed, isNull);
      expect(tester
          .widget<ElevatedButton>(find.ancestor(
              of: find.text("Pass"), matching: find.byType(ElevatedButton)))
          .onPressed, isNotNull);
      expect(recordedBids, isEmpty);
    });

    testWidgets("an opponent's 1♠ (not the human's turn): Bid/Pass disabled",
        (tester) async {
      recordedBids.clear();
      final round = biddingRound(bids: [
        {"player": 0, "bidType": "contract", "contractBid": "1S"},
        {"player": 1, "bidType": "double", "contractBid": null},
      ]);
      expect(round.currentBidder(), 2);
      await tester.pumpWidget(bidDialog(round));
      await tester.pump();
      // canDouble / canRedouble both require the human to be on turn, so
      // neither button is live for player 2 here.
      expect(find.text("Bid 1♣"), findsOneWidget);
      expect(tester
          .widget<ElevatedButton>(find.ancestor(
              of: find.text("Bid 1♣"), matching: find.byType(ElevatedButton)))
          .onPressed, isNull);
      expect(tester
          .widget<ElevatedButton>(find.ancestor(
              of: find.text("Pass"), matching: find.byType(ElevatedButton)))
          .onPressed, isNull);
      expect(find.text("Redouble"), findsNothing);
      expect(recordedBids, isEmpty);
    });
  });

  group("PostBidDialog contractMessage / buttons", () {
    PostBidDialog postDialog(Map<String, dynamic>? contract) => PostBidDialog(
          layout: makeLayout(),
          round: roundFrom(contract: contract),
          onConfirm: () {},
          onResetBids: () {},
        );

    Map<String, dynamic> contractOf(
            {String bid = "4H",
            String doubled = "none",
            required int declarer,
            bool isVulnerable = true}) =>
        {
          "bid": bid,
          "doubled": doubled,
          "declarer": declarer,
          "isVulnerable": isVulnerable,
        };

    test("null contract reads 'The hand is passed out.'", () {
      expect(postDialog(null).contractMessage(), "The hand is passed out.");
      expect(postDialog(contractOf(declarer: 0)).contractMessage(),
          isNot("The hand is passed out."));
    });

    test("declarer 0..3 maps to South/West/North/East", () {
      const names = ["South", "West", "North", "East"];
      for (int d = 0; d < 4; d++) {
        expect(postDialog(contractOf(declarer: d)).contractMessage(),
            "The contract is 4♥ by ${names[d]}");
      }
    });

    test("doubled none/doubled/redoubled wording", () {
      expect(postDialog(contractOf(bid: "3NT", declarer: 0)).contractMessage(),
          "The contract is 3NT by South");
      expect(
          postDialog(contractOf(
                  bid: "3NT", doubled: "doubled", declarer: 1))
              .contractMessage(),
          "The contract is 3NT doubled by West");
      expect(
          postDialog(contractOf(
                  bid: "3NT", doubled: "redoubled", declarer: 3))
              .contractMessage(),
          "The contract is 3NT redoubled by East");
    });

    testWidgets("'Start round' fires onConfirm, 'Reset bidding' fires onResetBids",
        (tester) async {
      bool confirmed = false;
      bool reset = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PostBidDialog(
            layout: makeLayout(),
            round: roundFrom(contract: contractOf(declarer: 0)),
            onConfirm: () => confirmed = true,
            onResetBids: () => reset = true,
          ),
        ),
      ));
      await tester.pump();
      expect(find.text("Start round"), findsOneWidget);
      expect(find.text("Reset bidding"), findsOneWidget);
      await tester.tap(find.text("Start round"));
      await tester.pump();
      expect(confirmed, isTrue);
      await tester.tap(find.text("Reset bidding"));
      await tester.pump();
      expect(reset, isTrue);
    });
  });

  group("EndOfRoundDialog result / score rows / button sets", () {
    Future<void> pumpDialog(WidgetTester tester, BridgeMatch match) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: EndOfRoundDialog(
            layout: makeLayout(),
            match: match,
            onContinue: () {},
            onMainMenu: () {},
          ),
        ),
      ));
      await tester.pump();
      // Settle the 1000 ms fade so the dialog is fully visible.
      await tester.pump(const Duration(milliseconds: 1100));
    }

    testWidgets("made: '<bid> by <SWNE>, made <over + count>' + score row",
        (tester) async {
      final round = madeRound();
      expect(round.isPassedOut(), isFalse);
      expect(round.tricksTakenByDeclarerOverContract(), 2);
      expect(round.contractScoreForPlayer(0), 170);
      await pumpDialog(tester, matchWith(round));
      expect(find.text("2♠ by S, made 4"), findsOneWidget);
      expect(find.text("Score: 170"), findsOneWidget);
      expect(find.text("Passed out"), findsNothing);
    });

    testWidgets("down: 'down <-tricksOver>' + declarer-side score sign",
        (tester) async {
      final round = downOneRound();
      expect(round.tricksTakenByDeclarerOverContract(), -1);
      // Declarer is player 0, so player 0 gets the declarer-side score.
      expect(round.contractScoreForPlayer(0), -50);
      await pumpDialog(tester, matchWith(round));
      expect(find.text("1♠ by S, down 1"), findsOneWidget);
      expect(find.text("Score: -50"), findsOneWidget);
    });

    testWidgets("declarer 1 reads 'W' and the defence flips the score sign",
        (tester) async {
      final round = roundFrom(
        bids: contractThenPasses("1H"),
        tricks: wonBy([1, 3, 1, 3, 1, 3]),
        contract: {
          "bid": "1H",
          "doubled": "none",
          "declarer": 1,
          "isVulnerable": false,
        },
      );
      expect(round.contractScoreForPlayer(0), 50);
      await pumpDialog(tester, matchWith(round));
      expect(find.text("1♥ by W, down 1"), findsOneWidget);
      expect(find.text("Score: 50"), findsOneWidget);
    });

    testWidgets("passed out: 'Passed out' and Score: 0", (tester) async {
      final round = passedOutRound();
      expect(round.isPassedOut(), isTrue);
      expect(round.contractScoreForPlayer(0), 0);
      await pumpDialog(tester, matchWith(round));
      expect(find.text("Passed out"), findsOneWidget);
      expect(find.text("Score: 0"), findsOneWidget);
    });

    testWidgets("a round-over match is always over: Rematch + Main Menu",
        (tester) async {
      // BridgeMatch.isMatchOver() is exactly currentRound.isOver(), so every
      // dialog this screen can render is the match-over set. The "Continue"
      // branch would need a not-over round, and EndOfRoundDialog's score row
      // (contractScoreForPlayer) throws for one: pin the tie instead.
      final round = madeRound();
      expect(round.isOver(), isTrue);
      expect(matchWith(round).isMatchOver(), isTrue);
      await pumpDialog(tester, matchWith(round));
      expect(find.text("Rematch"), findsOneWidget);
      expect(find.text("Main Menu"), findsOneWidget);
      expect(find.text("Continue"), findsNothing);
    });
  });

  group("tamper self-tests (scratch copies under build/bridge-ui)", () {
    final tamperDir = Directory("build/bridge-ui");

    // bridge_ui.dart uses relative imports; rewrite them to package: so the
    // scratch copies compile from build/bridge-ui/.
    String packageImports(String src) => src
        .replaceAll("import 'bridge/bridge_bidding.dart';",
            "import 'package:cards_with_cats/bridge/bridge_bidding.dart';")
        .replaceAll("import 'cards/trick.dart';",
            "import 'package:cards_with_cats/cards/trick.dart';")
        .replaceAll("import 'common_ui.dart';",
            "import 'package:cards_with_cats/common_ui.dart';")
        .replaceAll("import 'cards/card.dart';",
            "import 'package:cards_with_cats/cards/card.dart';")
        .replaceAll("import 'cards/rollout.dart';",
            "import 'package:cards_with_cats/cards/rollout.dart';")
        .replaceAll("import 'bridge/bridge.dart';",
            "import 'package:cards_with_cats/bridge/bridge.dart';")
        .replaceAll("import 'bridge/bridge_ai.dart';",
            "import 'package:cards_with_cats/bridge/bridge_ai.dart';");

    setUpAll(() {
      if (tamperDir.existsSync()) tamperDir.deleteSync(recursive: true);
      tamperDir.createSync(recursive: true);
      final cleanSrc =
          packageImports(File("lib/bridge_ui.dart").readAsStringSync());

      void write(String name, String content) =>
          File("${tamperDir.path}/$name").writeAsStringSync(content);

      write("bridge_ui_clean.dart", cleanSrc);

      // Tamper 1: drop the `<` in canIncrementBid (allow an over-7 bid: the +
      // button stays live at 7).
      final inc = cleanSrc.replaceAll(
          "return contractBid.count < 7;", "return contractBid.count <= 7;");
      expect(inc, isNot(cleanSrc),
          reason: "canIncrementBid tamper did not actually modify the source");
      write("bridge_ui_inc.dart", inc);

      // Tamper 2: raise canDecrementBid's `>` to `>=` (the - button stays live
      // at 1).
      final dec = cleanSrc.replaceAll(
          "return contractBid.count > 1;", "return contractBid.count >= 1;");
      expect(dec, isNot(cleanSrc),
          reason: "canDecrementBid tamper did not actually modify the source");
      write("bridge_ui_dec.dart", dec);

      // Tamper 3: flip the isPassedOut branch of roundResultDescription.
      final passout = cleanSrc.replaceAll("if (round.isPassedOut()) {",
          "if (!round.isPassedOut()) {");
      expect(passout, isNot(cleanSrc),
          reason: "isPassedOut flip did not actually modify the source");
      write("bridge_ui_passout.dart", passout);

      // Tamper 4: swap the South/North declarer names in PostBidDialog.
      final name = cleanSrc
          .replaceAll('0 => "South",', '0 => "North",')
          .replaceAll('2 => "North",', '2 => "South",');
      expect(name, isNot(cleanSrc),
          reason: "declarer-name tamper did not actually modify the source");
      write("bridge_ui_name.dart", name);

      // Tamper 5: swap the match-over "Rematch" button for "Continue".
      final btn = cleanSrc.replaceAll(
          'child: const Text("Rematch"),', 'child: const Text("Continue"),');
      expect(btn, isNot(cleanSrc),
          reason: "Rematch->Continue tamper did not actually modify the source");
      write("bridge_ui_btn.dart", btn);

      // Tamper 6: rename the notrump SegmentedButton label.
      final nt = cleanSrc.replaceAll('label: Text("NT"))', 'label: Text("No Trump"))');
      expect(nt, isNot(cleanSrc),
          reason: "NT label tamper did not actually modify the source");
      write("bridge_ui_nt.dart", nt);

      // A single verify_test.dart that imports every tampered copy and runs the
      // original test's pinned expects against each. Every expect below is what
      // the clean test asserts; running it against a tampered copy must make at
      // least one expect fail.
      write("verify_test.dart", r'''
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cards_with_cats/bridge/bridge.dart';
import 'package:cards_with_cats/cards/card.dart';
import 'package:cards_with_cats/common_ui.dart';

import 'bridge_ui_inc.dart' as inc;
import 'bridge_ui_dec.dart' as dec;
import 'bridge_ui_passout.dart' as passout;
import 'bridge_ui_name.dart' as name;
import 'bridge_ui_btn.dart' as btn;
import 'bridge_ui_nt.dart' as nt;

Layout makeLayout() => Layout()
  ..displaySize = const Size(800, 600)
  ..playerHeight = 80
  ..padding = EdgeInsets.zero;

BridgeRound roundFrom({
  String status = "playing",
  int dealer = 0,
  List<Map<String, dynamic>> bids = const [],
  List<Map<String, dynamic>> tricks = const [],
  Map<String, dynamic>? contract,
  List<String> hands = const ["", "", "", ""],
}) {
  return BridgeRound.fromJson({
    "status": status,
    "players": [for (final h in hands) {"hand": h}],
    "dealer": dealer,
    "bidHistory": bids,
    "currentTrick": {"leader": dealer, "cards": ""},
    "previousTricks": tricks,
    "contract": contract,
  });
}

List<Map<String, dynamic>> wonBy(List<int> winners) => [
      for (var i = 0; i < winners.length; i++)
        {"leader": i % 4, "cards": "2S 3S 4S 5S", "winner": winners[i]},
    ];

BridgeMatch matchWith(BridgeRound round) {
  final match = BridgeMatch(Random(3));
  match.currentRound = round;
  return match;
}

BridgeRound madeRound() => roundFrom(
      bids: [
        {"player": 0, "bidType": "contract", "contractBid": "2S"},
        {"player": 1, "bidType": "pass", "contractBid": null},
        {"player": 2, "bidType": "pass", "contractBid": null},
        {"player": 3, "bidType": "pass", "contractBid": null},
      ],
      tricks: wonBy([0, 2, 0, 2, 0, 2, 0, 2, 0, 2]),
      contract: {"bid": "2S", "doubled": "none", "declarer": 0, "isVulnerable": false},
    );

BridgeRound passedOutRound() => roundFrom(bids: [
      for (int p = 0; p < 4; p++) {"player": p, "bidType": "pass", "contractBid": null},
    ]);

void main() {
  testWidgets(
      "canIncrementBid `<` -> `<=` breaks the + disabled-at-7 pin",
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: inc.BidDialog(
          layout: makeLayout(),
          round: roundFrom(status: "bidding"),
          onBid: (_) {},
          onResetBids: () {},
          catImageIndices: const [0, 1, 2, 3],
        ),
      ),
    ));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.text("+"));
      await tester.pump();
    }
    // Original pin: at count 7 the + button is disabled (onPressed null).
    final plus = tester.widget<ElevatedButton>(
        find.ancestor(of: find.text("+"), matching: find.byType(ElevatedButton))
            .first);
    expect(plus.onPressed, isNull);
  });

  testWidgets(
      "canDecrementBid `>` -> `>=` breaks the - disabled-at-1 pin", (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: dec.BidDialog(
          layout: makeLayout(),
          round: roundFrom(status: "bidding"),
          onBid: (_) {},
          onResetBids: () {},
          catImageIndices: const [0, 1, 2, 3],
        ),
      ),
    ));
    await tester.pump();
    // Original pin: at count 1 the - button is disabled (onPressed null).
    final minus = tester.widget<ElevatedButton>(
        find
            .ancestor(of: find.text("\u2013"), matching: find.byType(ElevatedButton))
            .first);
    expect(minus.onPressed, isNull);
  });

  testWidgets("flipped isPassedOut branch breaks the 'Passed out' pin",
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: passout.EndOfRoundDialog(
          layout: makeLayout(),
          match: matchWith(passedOutRound()),
          onContinue: () {},
          onMainMenu: () {},
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));
    // Original pin: a passed-out round reads "Passed out".
    expect(find.text("Passed out"), findsOneWidget);
  });

  test("South/North declarer swap breaks the PostBidDialog declarer pin", () {
    final d = name.PostBidDialog(
      layout: makeLayout(),
      round: roundFrom(contract: {
        "bid": "4H",
        "doubled": "none",
        "declarer": 0,
        "isVulnerable": true,
      }),
      onConfirm: () {},
      onResetBids: () {},
    );
    // Original pin: declarer 0 is South.
    expect(d.contractMessage(), "The contract is 4♥ by South");
  });

  testWidgets("Rematch -> Continue breaks the Rematch pin", (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: btn.EndOfRoundDialog(
          layout: makeLayout(),
          match: matchWith(madeRound()),
          onContinue: () {},
          onMainMenu: () {},
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));
    // Original pin: an over match shows Rematch.
    expect(find.text("Rematch"), findsOneWidget);
  });

  testWidgets("renamed NT segment label breaks the 'NT' pin", (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: nt.BidDialog(
          layout: makeLayout(),
          round: roundFrom(status: "bidding"),
          onBid: (_) {},
          onResetBids: () {},
          catImageIndices: const [0, 1, 2, 3],
        ),
      ),
    ));
    await tester.pump();
    // Original pin: the notrump segment is labelled "NT".
    expect(find.text("NT"), findsOneWidget);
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
        ["test", "--reporter=expanded", "build/bridge-ui/verify_test.dart"],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      final out = (result.stdout as String) + (result.stderr as String);
      expect(result.exitCode, isNot(0),
          reason: "tampered copies must break the original pins; output:\n$out");
      // Each of the six tampered pins must fail (flutter test prints "<name> [E]").
      for (final label in [
        "canIncrementBid `<` -> `<=` breaks the + disabled-at-7 pin",
        "canDecrementBid `>` -> `>=` breaks the - disabled-at-1 pin",
        "flipped isPassedOut branch breaks the 'Passed out' pin",
        "South/North declarer swap breaks the PostBidDialog declarer pin",
        "Rematch -> Continue breaks the Rematch pin",
        "renamed NT segment label breaks the 'NT' pin",
      ]) {
        expect(out, contains("$label [E]"),
            reason: "verify test did not fail '$label'; output:\n$out");
      }
    });
  });
}
