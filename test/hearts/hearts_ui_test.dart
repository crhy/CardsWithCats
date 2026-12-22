// Guards the Hearts game screen (lib/hearts_ui.dart), which shipped untested:
// the pass-the-cards rule, the pass-direction wording and the end-of-round
// score table could silently change.
//
// Pins, against real Hearts engine classes with fixed seeds:
//   * HeartsMatchDisplay pumping in a MaterialApp (all ten hooks wired): the
//     round renders and saveMatchFn fires when the end-of-round dialog's
//     Continue button advances the match.
//   * PassCardsDialog.passMessage() for passDirection 0..3 (exact strings),
//     isButtonEnabled() (direction 0 OR exactly N selected; NOT >=), buttonLabel()
//     ("Start round" / "Select k more" / "Pass cards"), the AssertionError on an
//     out-of-range direction, and that a rules copy with numPassedCards changed
//     to 2 follows the new N everywhere (the dialog reads rules, not literal 3).
//   * EndOfRoundDialog's three matchOverMessage branches ("You win!",
//     "You tied for the win!", "You lose :("), the Previous / Round score /
//     Total score Table rows against the engine's initialScores / pointsTaken()
//     / scores, the Continue-only vs Rematch+Main Menu button sets, and that
//     the cat images come from catImageIndices[1..3].
//
// Ends with tamper self-tests under build/hearts-ui/ proving the guards are
// not vacuous: scratch copies of the lib with swap "left"/"right" wording,
// change the enable rule to >=, drop the tie branch of matchOverMessage —
// each must make the matching expect fail.

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cards_with_cats/cards/card.dart';
import 'package:cards_with_cats/cards/trick.dart';
import 'package:cards_with_cats/common_ui.dart';
import 'package:cards_with_cats/hearts/hearts.dart';
import 'package:cards_with_cats/hearts_ui.dart';
import 'package:cards_with_cats/soundeffects.dart';
import 'package:cards_with_cats/stats/stats_store.dart';

const c = PlayingCard.cardsFromString;

Layout makeLayout() => Layout()
  ..displaySize = const Size(800, 600)
  ..playerHeight = 80
  ..padding = EdgeInsets.zero;

HeartsRound roundFor(int direction, {HeartsRuleSet? rules, List<int>? scores}) =>
    HeartsRound.deal(
      rules ?? HeartsRuleSet(),
      scores ?? [0, 0, 0, 0],
      direction,
      Random(1),
    );

void main() {
  group("HeartsMatchDisplay pumping", () {
    Widget makeDisplay(HeartsMatch match, void Function(HeartsMatch?) saveFn) {
      return MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              HeartsMatchDisplay(
                initialMatchFn: () => match,
                createMatchFn: () => HeartsMatch(HeartsRuleSet(), Random(2)),
                saveMatchFn: saveFn,
                mainMenuFn: () {},
                dialogVisible: false,
                catImageIndices: const [0, 1, 2, 3],
                matchUpdateStream: const Stream.empty(),
                soundPlayer: SoundEffectPlayer(),
                tintPointCards: false,
                tintReceivedCards: false,
                statsStore: InMemoryStatsStore(),
              ),
            ],
          ),
        ),
      );
    }

    testWidgets("round renders and saveMatchFn fires on the dialog's Continue",
        (tester) async {
      final match = HeartsMatch(HeartsRuleSet(), Random(11));
      // Force the round over so the end-of-round dialog appears; its Continue
      // button calls _startRound, which calls saveMatchFn.
      match.currentRound.previousTricks = [
        Trick(0, c("2H 3C 4C 5C"), 0),
        Trick(0, c("6H 7C 8C 9C"), 1),
      ];
      for (final p in match.currentRound.players) p.hand.clear();

      HeartsMatch? saved;
      int saveCalls = 0;
      await tester.pumpWidget(makeDisplay(match, (m) {
        saved = m;
        saveCalls++;
      }));
      await tester.pump();
      // The dialog fades in over 1000 ms; settle so the button is hittable.
      await tester.pump(const Duration(milliseconds: 1100));

      // The human's hand and the round's cards are on screen: the display did
      // not crash and built the trick/hand widgets.
      expect(tester.takeException(), isNull);
      expect(find.text("Continue"), findsOneWidget);

      await tester.tap(find.text("Continue"));
      await tester.pump();

      expect(saveCalls, greaterThan(0));
      expect(saved, isNotNull);
    });
  });

  group("PassCardsDialog wording / enable rule / label", () {
    PassCardsDialog dialog(int direction, List<PlayingCard> selected,
        {HeartsRuleSet? rules}) {
      final round = roundFor(direction, rules: rules);
      return PassCardsDialog(
        layout: makeLayout(),
        round: round,
        selectedCards: selected,
        onConfirm: () {},
      );
    }

    test("passDirection 0..3 each produce their exact passMessage string", () {
      expect(dialog(0, []).passMessage(), "No passing this round");
      expect(dialog(1, []).passMessage(), "Choose 3 cards to pass left");
      expect(dialog(2, []).passMessage(), "Choose 3 cards to pass across");
      expect(dialog(3, []).passMessage(), "Choose 3 cards to pass right");
    });

    test("out-of-range passDirection throws AssertionError", () {
      expect(() => dialog(4, []).passMessage(), throwsA(isA<AssertionError>()));
      expect(() => dialog(-1, []).passMessage(), throwsA(isA<AssertionError>()));
    });

    test("isButtonEnabled: true at direction 0, else exactly N selected", () {
      final hand = roundFor(1).players[0].hand;
      expect(dialog(0, []).isButtonEnabled(), isTrue);
      expect(dialog(0, hand.sublist(0, 1)).isButtonEnabled(), isTrue);
      expect(dialog(1, []).isButtonEnabled(), isFalse);
      expect(dialog(1, hand.sublist(0, 2)).isButtonEnabled(), isFalse);
      expect(dialog(1, hand.sublist(0, 3)).isButtonEnabled(), isTrue);
      // Pin: the rule is ==, not >=. More than N must NOT enable.
      expect(dialog(1, hand.sublist(0, 4)).isButtonEnabled(), isFalse);
    });

    test("buttonLabel: Start round / Select k more / Pass cards", () {
      final hand = roundFor(1).players[0].hand;
      expect(dialog(0, []).buttonLabel(), "Start round");
      expect(dialog(0, hand.sublist(0, 3)).buttonLabel(), "Start round");
      expect(dialog(1, []).buttonLabel(), "Select 3 more");
      expect(dialog(1, hand.sublist(0, 1)).buttonLabel(), "Select 2 more");
      expect(dialog(1, hand.sublist(0, 2)).buttonLabel(), "Select 1 more");
      expect(dialog(1, hand.sublist(0, 3)).buttonLabel(), "Pass cards");
    });

    test("numPassedCards=2 changes N everywhere (no hard-coded 3)", () {
      final rules = HeartsRuleSet()..numPassedCards = 2;
      final hand = roundFor(1, rules: rules).players[0].hand;
      expect(dialog(1, [], rules: rules).passMessage(),
          "Choose 2 cards to pass left");
      expect(dialog(2, [], rules: rules).passMessage(),
          "Choose 2 cards to pass across");
      expect(dialog(3, [], rules: rules).passMessage(),
          "Choose 2 cards to pass right");
      expect(dialog(1, hand.sublist(0, 1), rules: rules).isButtonEnabled(),
          isFalse);
      expect(dialog(1, hand.sublist(0, 2), rules: rules).isButtonEnabled(),
          isTrue);
      expect(dialog(1, hand.sublist(0, 1), rules: rules).buttonLabel(),
          "Select 1 more");
      expect(
          dialog(1, hand.sublist(0, 2), rules: rules).buttonLabel(), "Pass cards");
    });
  });

  group("EndOfRoundDialog", () {
    // Builds a match whose round is over (hands cleared), with the given
    // initialScores and previousTricks. pointsTaken() comes from the tricks;
    // match.scores is initialScores + pointsTaken.
    HeartsMatch matchOver({
      required HeartsRuleSet rules,
      required List<int> initialScores,
      required List<Trick> tricks,
      int seed = 7,
    }) {
      final match = HeartsMatch(rules, Random(seed));
      match.currentRound.initialScores = initialScores;
      match.currentRound.previousTricks = tricks;
      for (final p in match.currentRound.players) p.hand.clear();
      return match;
    }

    Widget endDialog(HeartsMatch match,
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

    Future<void> pumpDialog(WidgetTester tester, HeartsMatch match,
        {List<int> catImageIndices = const [0, 1, 2, 3]}) async {
      await tester.pumpWidget(endDialog(match, catImageIndices: catImageIndices));
      await tester.pump();
      // Settle the 1000 ms fade so the dialog is fully visible.
      await tester.pump(const Duration(milliseconds: 1100));
    }

    testWidgets("matchOverMessage: 'You win!' when player 0 is the sole winner",
        (tester) async {
      // p0 ends 14 (sole min), p1 21, p2 43 (over pointLimit 40), p3 40.
      final match = matchOver(
        rules: HeartsRuleSet()..pointLimit = 40,
        initialScores: [10, 20, 30, 40],
        tricks: [
          Trick(0, c("2H 3C 4C 5C"), 0), // +1 -> p0 = 14
          Trick(0, c("2S 3S 4S QS"), 1), // +13 -> p1 = 33
          Trick(0, c("2D 3D 4D 5H"), 2), // +1  -> p2 = 31
          Trick(0, c("6D 7D 8D 9D"), 3), // 0   -> p3 = 40
        ],
      );
      expect(match.isMatchOver(), isTrue);
      expect(match.winningPlayers(), [0]);
      await pumpDialog(tester, match);
      expect(find.text("You win!"), findsOneWidget);
      expect(find.text("You tied for the win!"), findsNothing);
      expect(find.text("You lose :("), findsNothing);
    });

    testWidgets("matchOverMessage: 'You tied for the win!' when player 0 ties",
        (tester) async {
      // p0 and p1 both end at 11; p2 crosses the pointLimit.
      final match = matchOver(
        rules: HeartsRuleSet()..pointLimit = 30,
        initialScores: [10, 10, 30, 40],
        tricks: [
          Trick(0, c("2H 3C 4C 5C"), 0), // +1 -> p0 = 11
          Trick(0, c("6H 7C 8C 9C"), 1), // +1 -> p1 = 11
          Trick(0, c("QS 2S 3S 4S"), 2), // +13 -> p2 = 43 (over)
          Trick(0, c("5S 6S 7S 8S"), 3), // 0
        ],
      );
      expect(match.isMatchOver(), isTrue);
      expect(match.winningPlayers(), containsAll([0, 1]));
      await pumpDialog(tester, match);
      expect(find.text("You tied for the win!"), findsOneWidget);
      expect(find.text("You win!"), findsNothing);
      expect(find.text("You lose :("), findsNothing);
    });

    testWidgets("matchOverMessage: 'You lose :(' when player 0 is not the winner",
        (tester) async {
      // p1 wins with the lowest score; p0 is over the pointLimit.
      final match = matchOver(
        rules: HeartsRuleSet()..pointLimit = 30,
        initialScores: [40, 10, 30, 30],
        tricks: [
          Trick(0, c("QS 2S 3S 4S"), 0), // +13 -> p0 = 53 (over)
          Trick(0, c("5S 6S 7S 8S"), 1), // 0   -> p1 = 10 (min)
          Trick(0, c("2C 3C 4C 5C"), 2), // 0
          Trick(0, c("6C 7C 8C 9C"), 3), // 0
        ],
      );
      expect(match.isMatchOver(), isTrue);
      expect(match.winningPlayers().contains(0), isFalse);
      await pumpDialog(tester, match);
      expect(find.text("You lose :("), findsOneWidget);
      expect(find.text("You win!"), findsNothing);
      expect(find.text("You tied for the win!"), findsNothing);
    });

    testWidgets("Previous / Round score / Total score Table rows match the engine",
        (tester) async {
      // Distinct values per cell so each score is findable exactly once.
      // initialScores = [11, 22, 33, 44]
      // pointsTaken   = [ 1,  2,  3,  4]   (1, 2, 3, 4 hearts to p0..p3)
      // match.scores  = [12, 24, 36, 48]
      final match = matchOver(
        rules: HeartsRuleSet(),
        initialScores: [11, 22, 33, 44],
        tricks: [
          Trick(0, c("2H 3C 4C 5C"), 0),
          Trick(0, c("6H 7H 8C 9C"), 1),
          Trick(0, c("AH KH QH 2S"), 2),
          Trick(0, c("3H 4H 5H 6H"), 3),
        ],
      );
      expect(match.currentRound.pointsTaken(), [1, 2, 3, 4]);
      expect(match.scores, [12, 24, 36, 48]);
      await pumpDialog(tester, match);

      // Row labels
      expect(find.text("Previous"), findsOneWidget);
      expect(find.text("Round score"), findsOneWidget);
      expect(find.text("Total score"), findsOneWidget);

      // Header cells ("" + "You" + cats)
      expect(find.text("You"), findsOneWidget);

      // Previous row = initialScores
      for (final v in ["11", "22", "33", "44"]) {
        expect(find.text(v), findsOneWidget, reason: "Previous row missing $v");
      }
      // Round score row = pointsTaken
      for (final v in ["1", "2", "3", "4"]) {
        // "1" also appears in "11","12","21","24"... but as separate Text widgets;
        // find.text matches exact widget text, not substring.
        expect(find.text(v), findsOneWidget, reason: "Round score row missing $v");
      }
      // Total score row = match.scores
      for (final v in ["12", "24", "36", "48"]) {
        expect(find.text(v), findsOneWidget, reason: "Total score row missing $v");
      }
    });

    testWidgets("not-over shows Continue only; over shows Rematch + Main Menu",
        (tester) async {
      // Not over: pointLimit huge.
      final notOver = matchOver(
        rules: HeartsRuleSet(),
        initialScores: [1, 2, 3, 4],
        tricks: [Trick(0, c("2H 3C 4C 5C"), 0)],
      );
      expect(notOver.isMatchOver(), isFalse);
      await pumpDialog(tester, notOver);
      expect(find.text("Continue"), findsOneWidget);
      expect(find.text("Rematch"), findsNothing);
      expect(find.text("Main Menu"), findsNothing);

      // Over: pointLimit tiny.
      final over = matchOver(
        rules: HeartsRuleSet()..pointLimit = 1,
        initialScores: [1, 2, 3, 4],
        tricks: [Trick(0, c("2H 3C 4C 5C"), 0)],
      );
      expect(over.isMatchOver(), isTrue);
      await pumpDialog(tester, over);
      expect(find.text("Rematch"), findsOneWidget);
      expect(find.text("Main Menu"), findsOneWidget);
      expect(find.text("Continue"), findsNothing);
    });

    testWidgets("cat header images come from catImageIndices[1..3]",
        (tester) async {
      final match = matchOver(
        rules: HeartsRuleSet(),
        initialScores: [1, 2, 3, 4],
        tricks: [Trick(0, c("2H 3C 4C 5C"), 0)],
      );
      // Indices 0..3 map to cat1..cat4 (catImageForIndex(k) => cat${k+1}.png).
      // cat1..cat4 all exist as assets; using indices 1..3 in the header is the
      // pin: cat4 only appears if catImageIndices[3] is used, not if [0..2] were.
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
  });

  group("tamper self-tests (scratch copies under build/hearts-ui)", () {
    final tamperDir = Directory("build/hearts-ui");

    // hearts_ui.dart uses relative imports; rewrite them to package: so the
    // scratch copies compile from build/hearts-ui/.
    String packageImports(String src) => src
        .replaceAll("import 'common_ui.dart';",
            "import 'package:cards_with_cats/common_ui.dart';")
        .replaceAll("import 'cards/card.dart';",
            "import 'package:cards_with_cats/cards/card.dart';")
        .replaceAll("import 'cards/rollout.dart';",
            "import 'package:cards_with_cats/cards/rollout.dart';")
        .replaceAll("import 'hearts/hearts.dart';",
            "import 'package:cards_with_cats/hearts/hearts.dart';")
        .replaceAll("import 'hearts/hearts_ai.dart';",
            "import 'package:cards_with_cats/hearts/hearts_ai.dart';")
        .replaceAll("import 'hearts/hearts_stats.dart';",
            "import 'package:cards_with_cats/hearts/hearts_stats.dart';");

    setUpAll(() {
      if (tamperDir.existsSync()) tamperDir.deleteSync(recursive: true);
      tamperDir.createSync(recursive: true);
      final cleanSrc = packageImports(File("lib/hearts_ui.dart").readAsStringSync());

      void write(String name, String content) =>
          File("${tamperDir.path}/$name").writeAsStringSync(content);

      write("hearts_ui_clean.dart", cleanSrc);

      // Tamper 1: swap "left" <-> "right" in passMessage wording.
      final swap = cleanSrc
          .replaceAll('case 1:\n        return "Choose \${round.rules.numPassedCards} cards to pass left";',
              'case 1:\n        return "Choose \${round.rules.numPassedCards} cards to pass right";')
          .replaceAll('case 3:\n        return "Choose \${round.rules.numPassedCards} cards to pass right";',
              'case 3:\n        return "Choose \${round.rules.numPassedCards} cards to pass left";');
      expect(swap, isNot(cleanSrc),
          reason: "swap tamper did not actually modify the source");
      write("hearts_ui_swap.dart", swap);

      // Tamper 2: enable rule from == to >=.
      final ge = cleanSrc.replaceAll(
          "round.passDirection == 0 || selectedCards.length == round.rules.numPassedCards;",
          "round.passDirection == 0 || selectedCards.length >= round.rules.numPassedCards;");
      expect(ge, isNot(cleanSrc),
          reason: ">= tamper did not actually modify the source");
      write("hearts_ui_ge.dart", ge);

      // Tamper 3: drop the tie branch of matchOverMessage.
      final tie = cleanSrc.replaceAll(
          'return (p.length == 1) ? "You win!" : "You tied for the win!";',
          'return "You win!";');
      expect(tie, isNot(cleanSrc),
          reason: "tie-branch tamper did not actually modify the source");
      write("hearts_ui_tie.dart", tie);

      // A single verify_test.dart that imports every tampered copy and runs
      // the original test's pinned expects against each. Every expect below
      // is what the clean test asserts; running it against a tampered copy
      // must make at least one expect fail.
      write("verify_test.dart", r'''
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cards_with_cats/cards/card.dart';
import 'package:cards_with_cats/cards/trick.dart';
import 'package:cards_with_cats/common_ui.dart';
import 'package:cards_with_cats/hearts/hearts.dart';

import 'hearts_ui_ge.dart' as ge;
import 'hearts_ui_swap.dart' as swap;
import 'hearts_ui_tie.dart' as tie;

const c = PlayingCard.cardsFromString;

Layout makeLayout() => Layout()
  ..displaySize = const Size(800, 600)
  ..playerHeight = 80
  ..padding = EdgeInsets.zero;

void main() {
  test("swap left/right breaks the direction-1 passMessage pin", () {
    final round = HeartsRound.deal(HeartsRuleSet(), [0, 0, 0, 0], 1, Random(1));
    final d = swap.PassCardsDialog(
      layout: makeLayout(),
      round: round,
      selectedCards: [],
      onConfirm: () {},
    );
    // Original pin:
    expect(d.passMessage(), "Choose 3 cards to pass left");
  });

  test("swap left/right breaks the direction-3 passMessage pin", () {
    final round = HeartsRound.deal(HeartsRuleSet(), [0, 0, 0, 0], 3, Random(1));
    final d = swap.PassCardsDialog(
      layout: makeLayout(),
      round: round,
      selectedCards: [],
      onConfirm: () {},
    );
    // Original pin:
    expect(d.passMessage(), "Choose 3 cards to pass right");
  });

  test("== -> >= breaks the >N enable-rule pin", () {
    final round = HeartsRound.deal(HeartsRuleSet(), [0, 0, 0, 0], 1, Random(1));
    final hand = round.players[0].hand;
    final d = ge.PassCardsDialog(
      layout: makeLayout(),
      round: round,
      selectedCards: hand.sublist(0, 4),
      onConfirm: () {},
    );
    // Original pin: rule is ==, so 4 selected (N=3) is NOT enabled.
    expect(d.isButtonEnabled(), isFalse);
  });

  testWidgets("dropped tie branch breaks the 'You tied for the win!' pin",
      (tester) async {
    final rules = HeartsRuleSet()..pointLimit = 30;
    final m = HeartsMatch(rules, Random(7));
    m.currentRound.initialScores = [10, 10, 30, 40];
    m.currentRound.previousTricks = [
      Trick(0, c("2H 3C 4C 5C"), 0),
      Trick(0, c("6H 7C 8C 9C"), 1),
      Trick(0, c("QS 2S 3S 4S"), 2),
      Trick(0, c("5S 6S 7S 8S"), 3),
    ];
    for (final p in m.currentRound.players) p.hand.clear();
    expect(m.winningPlayers(), containsAll([0, 1]));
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
    // Original pin:
    expect(find.text("You tied for the win!"), findsOneWidget);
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
        ["test", "--reporter=expanded", "build/hearts-ui/verify_test.dart"],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      final out = (result.stdout as String) + (result.stderr as String);
      expect(result.exitCode, isNot(0),
          reason: "tampered copies must break the original pins; output:\n$out");
      // Each of the four tampered pins must fail (flutter test prints "<name> [E]").
      for (final label in [
        "swap left/right breaks the direction-1 passMessage pin",
        "swap left/right breaks the direction-3 passMessage pin",
        "== -> >= breaks the >N enable-rule pin",
        "dropped tie branch breaks the 'You tied for the win!' pin",
      ]) {
        expect(out, contains("$label [E]"),
            reason: "verify test did not fail '$label'; output:\n$out");
      }
    });
  });
}
