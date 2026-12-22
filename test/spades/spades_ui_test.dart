// Guards the Spades game screen (lib/spades_ui.dart), which shipped untested:
// the human bid stepper, the post-bid confirm button and the end-of-round
// score table / win-loss wording could silently change.
//
// Pins, against real Spades engine classes with fixed seeds:
//   * SpadesMatchDisplay pumping in a MaterialApp (all hooks wired): the round
//     renders and saveMatchFn fires when the end-of-round dialog's Continue
//     button advances the match (mirrors f334's HeartsMatchDisplay test).
//   * BidDialog: header "Choose your bid"; bidAmount starts at 1; the +/-
//     stepper clamps at maxBid and 0 and disables the +/- buttons via
//     onPressed: null at the bounds (canIncrementBid is `bidAmount < maxBid`,
//     canDecrementBid is `bidAmount > 0`); the +/- digits use adjustBidTextStyle
//     (fontSize 18); the confirm button reads "Bid N" / "Bid Nil".
//   * PostBidDialog: the "Start round" button, whose onPressed fires onConfirm.
//   * EndOfRoundDialog: matchOverMessage() has exactly two branches
//     ("You win!" when winningTeam()==0, "You lose :(" otherwise - no tie
//     branch, unlike Hearts); the Previous score / Points from tricks /
//     Total score Table rows render pointsTaken() against the engine; the
//     "You" / "/" header cells; and the Rematch + Main Menu (match over) vs
//     Continue (match not over) button sets.
//
// Ends with tamper self-tests under build/spades-ui/ proving the guards are
// not vacuous: scratch copies of the lib with the canIncrementBid `<` dropped
// to `<=`, the winningTeam branch flipped, a tie branch added to
// matchOverMessage, and "Rematch" swapped for "Continue" - each must make the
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
import 'package:cards_with_cats/soundeffects.dart';
import 'package:cards_with_cats/spades/spades.dart';
import 'package:cards_with_cats/spades_ui.dart';
import 'package:cards_with_cats/stats/stats_store.dart';

const c = PlayingCard.cardsFromString;

Layout makeLayout() => Layout()
  ..displaySize = const Size(800, 600)
  ..playerHeight = 80
  ..padding = EdgeInsets.zero;

// Builds a match whose current round is over (hands cleared, status playing),
// with the given team initialScores, per-player bids and previousTricks.
// pointsTaken() is derived from the tricks/bids; match.scores is the
// endingMatchPoints per team.
SpadesMatch roundOver({
  required SpadesRuleSet rules,
  required List<int> initialScores,
  required List<int> bids,
  required List<Trick> tricks,
  int seed = 7,
}) {
  final match = SpadesMatch(rules, Random(seed));
  final round = match.currentRound;
  round.status = SpadesRoundStatus.playing;
  round.initialScores = List.from(initialScores);
  for (int i = 0; i < bids.length; i++) {
    round.players[i].bid = bids[i];
  }
  round.previousTricks = tricks;
  for (final p in round.players) p.hand.clear();
  return match;
}

void main() {
  group("SpadesMatchDisplay pumping", () {
    Widget makeDisplay(SpadesMatch match, void Function(SpadesMatch?) saveFn) {
      return MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              SpadesMatchDisplay(
                initialMatchFn: () => match,
                createMatchFn: () => SpadesMatch(SpadesRuleSet(), Random(2)),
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

    testWidgets("round renders and saveMatchFn fires on the dialog's Continue",
        (tester) async {
      // Not over (pointLimit huge): the dialog shows Continue, whose
      // onPressed calls _startRound, which calls saveMatchFn.
      final match = roundOver(
        rules: SpadesRuleSet(pointLimit: 10000),
        initialScores: [11, 33],
        bids: [1, 1, 1, 1],
        tricks: [
          Trick(0, c("2S 3S 4S 5S"), 0),
          Trick(0, c("6S 7S 8S 9S"), 0),
        ],
      );
      expect(match.currentRound.isOver(), isTrue);
      expect(match.isMatchOver(), isFalse);
      // Continue -> _startRound re-deals a fresh round; forcing dealer == 2
      // makes the new round's firstBidder 0 so it waits for the human bid
      // instead of scheduling an AI-bid timer (which would outlive the test).
      match.dealer = 2;

      SpadesMatch? saved;
      int saveCalls = 0;
      await tester.pumpWidget(makeDisplay(match, (m) {
        saved = m;
        saveCalls++;
      }));
      await tester.pump();
      // The end-of-round dialog fades in over 1000 ms; settle so the button
      // is hittable.
      await tester.pump(const Duration(milliseconds: 1100));

      expect(tester.takeException(), isNull);
      expect(find.text("Continue"), findsOneWidget);

      await tester.tap(find.text("Continue"));
      await tester.pump();

      expect(saveCalls, greaterThan(0));
      expect(saved, isNotNull);
    });
  });

  group("BidDialog stepper / bounds", () {
    Widget bidDialog(int maxBid) => MaterialApp(
          home: Scaffold(
              body: BidDialog(layout: makeLayout(), maxBid: maxBid, onBid: (_) {})),
        );

    ElevatedButton stepperButton(WidgetTester tester, String symbol) => tester
        .widget<ElevatedButton>(find
            .ancestor(
                of: find.text(symbol), matching: find.byType(ElevatedButton))
            .first);

    testWidgets("header 'Choose your bid'; bidAmount starts at 1", (tester) async {
      await tester.pumpWidget(bidDialog(3));
      await tester.pump();
      expect(find.text("Choose your bid"), findsOneWidget);
      expect(find.text("Bid 1"), findsOneWidget);
      // The -/+ stepper digits use adjustBidTextStyle (fontSize 18).
      expect(tester.widget<Text>(find.text("\u2013")).style?.fontSize, 18);
      expect(tester.widget<Text>(find.text("+")).style?.fontSize, 18);
    });

    testWidgets("+ clamps at maxBid and disables the + button at the bound",
        (tester) async {
      await tester.pumpWidget(bidDialog(3));
      await tester.pump();
      // Below the bound the + button is live.
      expect(stepperButton(tester, "+").onPressed, isNotNull);
      // maxBid 3: tap + twice -> 1 -> 2 -> 3.
      await tester.tap(find.text("+"));
      await tester.pump();
      await tester.tap(find.text("+"));
      await tester.pump();
      // At the bound the displayed bid is clamped to maxBid...
      expect(find.text("Bid 3"), findsOneWidget);
      // ...and canIncrementBid (bidAmount < maxBid) disables the + button.
      expect(stepperButton(tester, "+").onPressed, isNull);
    });

    testWidgets("- clamps at 0 ('Bid Nil') and disables the - button there",
        (tester) async {
      await tester.pumpWidget(bidDialog(3));
      await tester.pump();
      // bidAmount 1 -> 0 via the - button.
      await tester.tap(find.text("\u2013"));
      await tester.pump();
      expect(find.text("Bid Nil"), findsOneWidget);
      // canDecrementBid (bidAmount > 0) disables the - button at 0.
      expect(stepperButton(tester, "\u2013").onPressed, isNull);
      expect(find.text("Bid -1"), findsNothing);
    });
  });

  group("PostBidDialog 'Start round'", () {
    // A round with all bids made; the dialog reads player/partner and
    // opponent bids from it.
    SpadesRound biddingRound(
        {required int p0, required int p1, required int p2, required int p3}) {
      return SpadesRound.fromJson({
        "rules": {
          "numPlayers": 4,
          "numTeams": 2,
          "removedCards": "",
          "pointLimit": 500,
          "spadeLeading": "always",
          "penalizeBags": true,
        },
        "status": "playing",
        "players": [
          {"hand": "", "bid": p0},
          {"hand": "", "bid": p1},
          {"hand": "", "bid": p2},
          {"hand": "", "bid": p3},
        ],
        "initialScores": [0, 0],
        "dealer": 0,
        "currentTrick": {"leader": 0, "cards": ""},
        "previousTricks": [],
      });
    }

    test("playerBidMessage / opponentBidMessage team wording", () {
      // Player bids 4, partner (p2) bids nil -> partner-nil wording;
      // opponents (p1,p3) both bid 3 -> plain wording.
      final round = biddingRound(p0: 4, p1: 3, p2: 0, p3: 3);
      final dialog =
          PostBidDialog(layout: makeLayout(), round: round, onConfirm: () {});
      expect(dialog.playerBidMessage(),
          "Your team has bid 4.\nYour partner bid nil.");
      expect(dialog.opponentBidMessage(), "Your opponents have bid 6.");
    });

    testWidgets("carries the 'Start round' button, onPressed fires onConfirm",
        (tester) async {
      bool confirmed = false;
      final round = biddingRound(p0: 4, p1: 3, p2: 2, p3: 3);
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

  group("EndOfRoundDialog", () {
    Widget endDialog(SpadesMatch match,
        {List<int> catImageIndices = const [0, 1, 2, 3]}) {
      return MaterialApp(
        home: Scaffold(
          body: EndOfRoundDialog(
            layout: makeLayout(),
            match: match,
            onContinue: () {},
            onMainMenu: () {},
            catImageIndices: catImageIndices,
          ),
        ),
      );
    }

    Future<void> pumpDialog(WidgetTester tester, SpadesMatch match,
        {List<int> catImageIndices = const [0, 1, 2, 3]}) async {
      await tester.pumpWidget(endDialog(match, catImageIndices: catImageIndices));
      await tester.pump();
      // Settle the 1000 ms fade so the dialog is fully visible.
      await tester.pump(const Duration(milliseconds: 1100));
    }

    // team0 made (won 2 of bid-2), team1 failed:
    //   Previous [11,33]; Points from tricks [20,-20]; Total [31,13].
    SpadesMatch overTeam0Win() => roundOver(
          rules: SpadesRuleSet(pointLimit: 20, penalizeBags: false),
          initialScores: [11, 33],
          bids: [1, 1, 1, 1],
          tricks: [
            Trick(0, c("2S 3S 4S 5S"), 0),
            Trick(0, c("6S 7S 8S 9S"), 0),
          ],
        );

    // Mirror: team1 wins (tricks to p1), so matchOverMessage is the loss branch.
    SpadesMatch overTeam1Win() => roundOver(
          rules: SpadesRuleSet(pointLimit: 20, penalizeBags: false),
          initialScores: [11, 33],
          bids: [1, 1, 1, 1],
          tricks: [
            Trick(0, c("2S 3S 4S 5S"), 1),
            Trick(0, c("6S 7S 8S 9S"), 1),
          ],
        );

    testWidgets("matchOverMessage: 'You win!' when winningTeam() == 0", (tester) async {
      final match = overTeam0Win();
      expect(match.isMatchOver(), isTrue);
      expect(match.winningTeam(), 0);
      await pumpDialog(tester, match);
      expect(find.text("You win!"), findsOneWidget);
      expect(find.text("You lose :("), findsNothing);
    });

    testWidgets("matchOverMessage: 'You lose :(' when winningTeam() != 0",
        (tester) async {
      final match = overTeam1Win();
      expect(match.isMatchOver(), isTrue);
      expect(match.winningTeam(), 1);
      await pumpDialog(tester, match);
      expect(find.text("You lose :("), findsOneWidget);
      expect(find.text("You win!"), findsNothing);
    });

    testWidgets(
        "Previous / Points from tricks / Total score rows match the engine",
        (tester) async {
      // Not over (pointLimit huge) so no win/lose text, just the table.
      final match = roundOver(
        rules: SpadesRuleSet(pointLimit: 10000, penalizeBags: false),
        initialScores: [11, 33],
        bids: [1, 1, 1, 1],
        tricks: [
          Trick(0, c("2S 3S 4S 5S"), 0),
          Trick(0, c("6S 7S 8S 9S"), 0),
        ],
      );
      final taken = match.currentRound.pointsTaken();
      expect(match.scores, [31, 13]);
      await pumpDialog(tester, match);

      // Row labels.
      expect(find.text("Previous score"), findsOneWidget);
      expect(find.text("Points from tricks"), findsOneWidget);
      expect(find.text("Total score"), findsOneWidget);
      // Header cells ("You" / "/").
      expect(find.text("You"), findsOneWidget);
      expect(find.text("/"), findsOneWidget);

      // Previous score row = initialScores.
      for (final v in ["11", "33"]) {
        expect(find.text(v), findsOneWidget, reason: "Previous row missing $v");
      }
      // Points from tricks row = successfulBidPoints + failedBidPoints.
      for (final v in ["20", "-20"]) {
        expect(find.text(v), findsOneWidget, reason: "Points row missing $v");
      }
      // Total score row = endingMatchPoints.
      for (final v in ["31", "13"]) {
        expect(find.text(v), findsOneWidget, reason: "Total row missing $v");
      }
      // Sanity: the engine values we rendered.
      expect(taken[0].successfulBidPoints + taken[0].failedBidPoints, 20);
      expect(taken[1].successfulBidPoints + taken[1].failedBidPoints, -20);
    });

    testWidgets("not-over shows Continue only; over shows Rematch + Main Menu",
        (tester) async {
      // Not over: pointLimit huge.
      final notOver = roundOver(
        rules: SpadesRuleSet(pointLimit: 10000, penalizeBags: false),
        initialScores: [11, 33],
        bids: [1, 1, 1, 1],
        tricks: [Trick(0, c("2S 3S 4S 5S"), 0)],
      );
      expect(notOver.isMatchOver(), isFalse);
      await pumpDialog(tester, notOver);
      expect(find.text("Continue"), findsOneWidget);
      expect(find.text("Rematch"), findsNothing);
      expect(find.text("Main Menu"), findsNothing);

      // Over: pointLimit tiny.
      final over = overTeam0Win();
      expect(over.isMatchOver(), isTrue);
      await pumpDialog(tester, over);
      expect(find.text("Rematch"), findsOneWidget);
      expect(find.text("Main Menu"), findsOneWidget);
      expect(find.text("Continue"), findsNothing);
    });
  });

  group("tamper self-tests (scratch copies under build/spades-ui)", () {
    final tamperDir = Directory("build/spades-ui");

    // spades_ui.dart uses relative imports; rewrite them to package: so the
    // scratch copies compile from build/spades-ui/.
    String packageImports(String src) => src
        .replaceAll("import 'common_ui.dart';",
            "import 'package:cards_with_cats/common_ui.dart';")
        .replaceAll("import 'cards/card.dart';",
            "import 'package:cards_with_cats/cards/card.dart';")
        .replaceAll("import 'cards/rollout.dart';",
            "import 'package:cards_with_cats/cards/rollout.dart';")
        .replaceAll("import 'spades/spades.dart';",
            "import 'package:cards_with_cats/spades/spades.dart';")
        .replaceAll("import 'spades/spades_ai.dart';",
            "import 'package:cards_with_cats/spades/spades_ai.dart';");

    setUpAll(() {
      if (tamperDir.existsSync()) tamperDir.deleteSync(recursive: true);
      tamperDir.createSync(recursive: true);
      final cleanSrc =
          packageImports(File("lib/spades_ui.dart").readAsStringSync());

      void write(String name, String content) =>
          File("${tamperDir.path}/$name").writeAsStringSync(content);

      write("spades_ui_clean.dart", cleanSrc);

      // Tamper 1: drop the `<` in canIncrementBid (allow an over-max bid: the
      // + button stays live at maxBid).
      final inc = cleanSrc
          .replaceAll("bool canIncrementBid() => (bidAmount < widget.maxBid);",
              "bool canIncrementBid() => (bidAmount <= widget.maxBid);");
      expect(inc, isNot(cleanSrc),
          reason: "canIncrementBid tamper did not actually modify the source");
      write("spades_ui_inc.dart", inc);

      // Tamper 2: flip the winningTeam branch of matchOverMessage.
      final winflip = cleanSrc.replaceAll(
          'String matchOverMessage() => match.winningTeam() == 0 ? "You win!" : "You lose :(";',
          'String matchOverMessage() => match.winningTeam() == 0 ? "You lose :(" : "You win!";');
      expect(winflip, isNot(cleanSrc),
          reason: "winningTeam flip tamper did not actually modify the source");
      write("spades_ui_winflip.dart", winflip);

      // Tamper 3: add a tie branch to matchOverMessage (Spades has none).
      final tie = cleanSrc.replaceAll(
          'String matchOverMessage() => match.winningTeam() == 0 ? "You win!" : "You lose :(";',
          'String matchOverMessage() => match.winningTeam() == 0 '
              '? "You win!" '
              ': ((match.scores.length == 2 && match.scores[1] > match.scores[0]) ? "You tied" : "You lose :(");');
      expect(tie, isNot(cleanSrc),
          reason: "tie-branch tamper did not actually modify the source");
      write("spades_ui_tie.dart", tie);

      // Tamper 4: swap the over-match "Rematch" button for "Continue".
      final btn = cleanSrc.replaceAll(
          'child: const Text("Rematch"),', 'child: const Text("Continue"),');
      expect(btn, isNot(cleanSrc),
          reason: "Rematch->Continue tamper did not actually modify the source");
      write("spades_ui_btn.dart", btn);

      // A single verify_test.dart that imports every tampered copy and runs the
      // original test's pinned expects against each. Every expect below is what
      // the clean test asserts; running it against a tampered copy must make at
      // least one expect fail.
      write("verify_test.dart", r'''
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cards_with_cats/cards/card.dart';
import 'package:cards_with_cats/cards/trick.dart';
import 'package:cards_with_cats/common_ui.dart';
import 'package:cards_with_cats/spades/spades.dart';

import 'spades_ui_inc.dart' as inc;
import 'spades_ui_winflip.dart' as winflip;
import 'spades_ui_tie.dart' as tie;
import 'spades_ui_btn.dart' as btn;

const c = PlayingCard.cardsFromString;

Layout makeLayout() => Layout()
  ..displaySize = const Size(800, 600)
  ..playerHeight = 80
  ..padding = EdgeInsets.zero;

SpadesMatch roundOver({
  required SpadesRuleSet rules,
  required List<int> initialScores,
  required List<int> bids,
  required List<Trick> tricks,
  int seed = 7,
}) {
  final match = SpadesMatch(rules, Random(seed));
  final round = match.currentRound;
  round.status = SpadesRoundStatus.playing;
  round.initialScores = List.from(initialScores);
  for (int i = 0; i < bids.length; i++) {
    round.players[i].bid = bids[i];
  }
  round.previousTricks = tricks;
  for (final p in round.players) p.hand.clear();
  return match;
}

SpadesMatch overTeam0Win() => roundOver(
      rules: SpadesRuleSet(pointLimit: 20, penalizeBags: false),
      initialScores: [11, 33],
      bids: [1, 1, 1, 1],
      tricks: [
        Trick(0, c("2S 3S 4S 5S"), 0),
        Trick(0, c("6S 7S 8S 9S"), 0),
      ],
    );

SpadesMatch overTeam1Win() => roundOver(
      rules: SpadesRuleSet(pointLimit: 20, penalizeBags: false),
      initialScores: [11, 33],
      bids: [1, 1, 1, 1],
      tricks: [
        Trick(0, c("2S 3S 4S 5S"), 1),
        Trick(0, c("6S 7S 8S 9S"), 1),
      ],
    );

void main() {
  testWidgets(
      "canIncrementBid `<` -> `<=` breaks the + disabled-at-max pin",
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: inc.BidDialog(layout: makeLayout(), maxBid: 3, onBid: (_) {}),
      ),
    ));
    await tester.pump();
    await tester.tap(find.text("+"));
    await tester.pump();
    await tester.tap(find.text("+"));
    await tester.pump();
    // Original pin: at maxBid the + button is disabled (onPressed null).
    final plus = tester.widget<ElevatedButton>(
        find.ancestor(of: find.text("+"), matching: find.byType(ElevatedButton))
            .first);
    expect(plus.onPressed, isNull);
  });

  testWidgets("flipped winningTeam branch breaks the 'You win!' pin",
      (tester) async {
    final m = overTeam0Win();
    expect(m.winningTeam(), 0);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: winflip.EndOfRoundDialog(
          layout: makeLayout(),
          match: m,
          onContinue: () {},
          onMainMenu: () {},
          catImageIndices: const [0, 1, 2, 3],
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));
    // Original pin:
    expect(find.text("You win!"), findsOneWidget);
  });

  testWidgets("added tie branch breaks the 'You lose :(' pin", (tester) async {
    final m = overTeam1Win();
    expect(m.winningTeam(), 1);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: tie.EndOfRoundDialog(
          layout: makeLayout(),
          match: m,
          onContinue: () {},
          onMainMenu: () {},
          catImageIndices: const [0, 1, 2, 3],
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));
    // Original pin: a team-1 win shows the loss message, not a tie.
    expect(find.text("You lose :("), findsOneWidget);
  });

  testWidgets("Rematch -> Continue breaks the Rematch-pin", (tester) async {
    final m = overTeam0Win();
    expect(m.isMatchOver(), isTrue);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: btn.EndOfRoundDialog(
          layout: makeLayout(),
          match: m,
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
        ["test", "--reporter=expanded", "build/spades-ui/verify_test.dart"],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      final out = (result.stdout as String) + (result.stderr as String);
      expect(result.exitCode, isNot(0),
          reason: "tampered copies must break the original pins; output:\n$out");
      // Each of the four tampered pins must fail (flutter test prints "<name> [E]").
      for (final label in [
        "canIncrementBid `<` -> `<=` breaks the + disabled-at-max pin",
        "flipped winningTeam branch breaks the 'You win!' pin",
        "added tie branch breaks the 'You lose :(' pin",
        "Rematch -> Continue breaks the Rematch-pin",
      ]) {
        expect(out, contains("$label [E]"),
            reason: "verify test did not fail '$label'; output:\n$out");
      }
    });
  });
}
