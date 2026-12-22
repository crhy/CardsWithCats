// Guards the shipped-but-untested lib/common_ui.dart, the shared game-screen
// widgets every game's UI composes. Pins, offline and asset-free:
//   * GameTypeDropdown: a DropdownButton<GameType> whose items are exactly
//     GameType.hearts -> Text "Hearts", GameType.spades -> "Spades",
//     GameType.ohHell -> "Oh Hell", GameType.scum -> "Scum" (labels render in
//     the open menu; Bridge stays commented out).
//   * SeatTallies: one readout per seat in player order from values[player]
//     (positions pin the seat placement), an empty string hides that seat's
//     readout entirely, an optional subtitle renders a second Text (an empty
//     subtitle does not), and highlighted seats draw their text in
//     Colors.yellow.shade200 instead of white.
//   * PlayerMessagesOverlay: one Text per message.
//   * catImageForIndex(index) -> exactly "assets/cats/cat${index + 1}.png".
//   * The exact member sets of AnimationMode, AiMode, Mood and
//     HandDisplayStyle.
//   * The shared match-display models and layout params: Layout (cardArea,
//     baseCardSize, trickCardAreaForPlayer seat fractions,
//     cardOriginAreaForPlayer off-screen origins, dialogScale clamp),
//     DisplayedHand and PlayerHandParams public fields/defaults, and
//     playerHandCardRects (suit-grouped rank-descending key order, the
//     0.2-height/521x726 card box, the single-row vs 760px two-row split with
//     0.69/0.79 row fracs and the half-overlap lower-row offset, the
//     player-2 row anchored at playerHeight, and the rotated left-side stack).
// What stays unguarded on purpose (this test pumps no asset-backed widgets):
// the actual card/cat/mood art, the TrickCards animation timing driven by
// AnimationMode, and the cat mood-image selection (AiPlayerImage, MoodBubble,
// SpeechBubble, PlayerMoods).
//
// Ends with tamper self-tests under build/common-ui/ scratch copies proving
// the guards are not vacuous.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cards_with_cats/cards/card.dart';
import 'package:cards_with_cats/common.dart';
import 'package:cards_with_cats/common_ui.dart';

const c = PlayingCard.cardsFromString;

Layout makeLayout() => Layout()
  ..displaySize = const Size(800, 600)
  ..playerHeight = 80
  ..padding = EdgeInsets.zero;

Future<void> pumpUi(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
}

void expectRect(Rect actual, Rect expected, {double delta = 0.01}) {
  expect(actual.left, closeTo(expected.left, delta));
  expect(actual.top, closeTo(expected.top, delta));
  expect(actual.right, closeTo(expected.right, delta));
  expect(actual.bottom, closeTo(expected.bottom, delta));
}

/// The shared card box at this layout: 0.2 * height tall, 521/726 aspect.
final cardW = 120 * 521 / 726; // 86.1157...
final cardPx = cardW * 2 / 3; // the 1/3-overlap step between cards

void main() {
  group("GameTypeDropdown", () {
    testWidgets("items are exactly hearts/spades/ohHell/scum with exact labels",
        (tester) async {
      await pumpUi(tester, GameTypeDropdown(
        gameType: GameType.hearts,
        onChanged: (_) {},
        textStyle: const TextStyle(),
      ));

      final dropdown =
          tester.widget<DropdownButton<GameType>>(find.byType(DropdownButton<GameType>));
      expect(dropdown.value, GameType.hearts);
      expect(
        dropdown.items!.map((i) => i.value).toList(),
        [GameType.hearts, GameType.spades, GameType.ohHell, GameType.scum],
      );
      expect(
        dropdown.items!.map((i) => (i.child as Text).data!).toList(),
        ['Hearts', 'Spades', 'Oh Hell', 'Scum'],
      );

      // Closed, the button shows only the selected label.
      expect(find.text('Hearts'), findsOneWidget);
      expect(find.text('Spades'), findsNothing);
      expect(find.text('Oh Hell'), findsNothing);
      expect(find.text('Scum'), findsNothing);

      // Opening the menu renders all four labels; the selected one appears
      // both in the button and in the menu.
      await tester.tap(find.byType(DropdownButton<GameType>));
      await tester.pumpAndSettle();
      expect(find.text('Hearts'), findsNWidgets(2));
      expect(find.text('Spades'), findsOneWidget);
      expect(find.text('Oh Hell'), findsOneWidget);
      expect(find.text('Scum'), findsOneWidget);
      expect(find.text('Bridge'), findsNothing);
    });
  });

  group("SeatTallies", () {
    testWidgets("one readout per seat in player order, positioned per seat",
        (tester) async {
      await pumpUi(tester, SizedBox(
        width: 800,
        height: 600,
        child: SeatTallies(
          layout: makeLayout(),
          values: const ["S0", "S1", "S2", "S3"],
        ),
      ));

      expect(find.byType(Text), findsNWidgets(4));
      // displaySize 800x600, playerHeight 80: humanTop = 600*0.69 - 46 = 368,
      // sideTop = 600/2 - 80*1.7 = 164, seat2 top = 80*0.95 = 76; the pill
      // adds EdgeInsets.symmetric(horizontal: 7, vertical: 3).
      // (humanTop = 600*0.69 - 46 carries binary fractions, hence closeTo.)
      expect(tester.getTopLeft(find.text("S0")).dx, closeTo(11, 0.01));
      expect(tester.getTopLeft(find.text("S0")).dy, closeTo(371, 0.01));
      expect(tester.getTopLeft(find.text("S1")).dx, closeTo(11, 0.01));
      expect(tester.getTopLeft(find.text("S1")).dy, closeTo(167, 0.01));
      expect(tester.getTopLeft(find.text("S2")).dy, closeTo(79, 0.01));
      expect(tester.getTopRight(find.text("S3")).dx, closeTo(789, 0.01));
      // Seat 2 is centered on the table.
      expect(tester.getCenter(find.text("S2")).dx, closeTo(400, 0.01));
    });

    testWidgets("an empty string hides that seat's readout entirely",
        (tester) async {
      await pumpUi(tester, SizedBox(
        width: 800,
        height: 600,
        child: SeatTallies(
          layout: makeLayout(),
          values: const ["S0", "S1", "", "S3"],
        ),
      ));

      expect(find.byType(Text), findsNWidgets(3));
      expect(find.text("S0"), findsOneWidget);
      expect(find.text("S1"), findsOneWidget);
      expect(find.text("S3"), findsOneWidget);
      expect(find.text(""), findsNothing);
    });

    testWidgets("subtitle renders a second Text; an empty subtitle does not",
        (tester) async {
      await pumpUi(tester, SizedBox(
        width: 800,
        height: 600,
        child: SeatTallies(
          layout: makeLayout(),
          values: const ["S0", "S1", "S2", "S3"],
          subtitles: const ["sub0", "", null],
        ),
      ));

      expect(find.text("sub0"), findsOneWidget);
      expect(find.text(""), findsNothing);
      // 4 main lines + the single subtitle; seats 1..3 have no subtitle line.
      expect(find.byType(Text), findsNWidgets(5));
    });

    testWidgets("highlighted seats draw their text with extra emphasis",
        (tester) async {
      await pumpUi(tester, SizedBox(
        width: 800,
        height: 600,
        child: SeatTallies(
          layout: makeLayout(),
          values: const ["S0", "S1", "S2", "S3"],
          highlighted: const {1},
        ),
      ));

      expect(tester.widget<Text>(find.text("S1")).style!.color,
          Colors.yellow.shade200);
      for (final label in ["S0", "S2", "S3"]) {
        expect(tester.widget<Text>(find.text(label)).style!.color, Colors.white);
      }
      // The pill style itself (bold 13pt) is part of the shared readout.
      expect(tester.widget<Text>(find.text("S0")).style!.fontWeight, FontWeight.bold);
      expect(tester.widget<Text>(find.text("S0")).style!.fontSize, 13);
    });
  });

  group("PlayerMessagesOverlay", () {
    testWidgets("renders one Text per message", (tester) async {
      await pumpUi(tester, SizedBox(
        width: 800,
        height: 600,
        child: PlayerMessagesOverlay(
          layout: makeLayout(),
          messages: const ["msg p0", "msg p1", "msg p2", "msg p3"],
        ),
      ));

      for (final msg in ["msg p0", "msg p1", "msg p2", "msg p3"]) {
        expect(find.text(msg), findsOneWidget);
      }
      expect(find.byType(Text), findsNWidgets(4));
    });
  });

  group("catImageForIndex", () {
    test("path is exactly assets/cats/cat<index + 1>.png", () {
      expect(catImageForIndex(0), "assets/cats/cat1.png");
      expect(catImageForIndex(3), "assets/cats/cat4.png");
      expect(catImageForIndex(41), "assets/cats/cat42.png");
    });
  });

  group("enums", () {
    test("AnimationMode carries exactly these members, in order", () {
      expect(
        AnimationMode.values.map((e) => e.name).toList(),
        ["none", "movingTrickCard", "holdingCompletedTrick", "movingTrickToWinner"],
      );
    });

    test("AiMode carries exactly allAi and humanPlayer0", () {
      expect(AiMode.values.map((e) => e.name).toList(), ["allAi", "humanPlayer0"]);
    });

    test("Mood carries exactly happy, veryHappy, mad", () {
      expect(Mood.values.map((e) => e.name).toList(), ["happy", "veryHappy", "mad"]);
    });

    test("HandDisplayStyle carries exactly normal and dummy", () {
      expect(HandDisplayStyle.values.map((e) => e.name).toList(), ["normal", "dummy"]);
    });
  });

  group("Layout (seat placement the shared display relies on)", () {
    test("cardArea insets by playerHeight * 0.9", () {
      // border = 80 * 0.9 = 72.
      expectRect(makeLayout().cardArea(), const Rect.fromLTRB(72, 72, 728, 528));
    });

    test("baseCardSize is 40% of the card area", () {
      final size = makeLayout().baseCardSize();
      expect(size.width, closeTo(656 * 0.4, 0.01));
      expect(size.height, closeTo(456 * 0.4, 0.01));
    });

    test("trickCardAreaForPlayer uses the per-seat center fractions", () {
      // cardArea 656x456 at (72,72); base card 262.4x182.4;
      // center fractions: p0 (0.5, 0.75), p1 (0.25, 0.5), p2 (0.5, 0.25),
      // p3 (0.75, 0.5).
      final layout = makeLayout();
      expectRect(layout.trickCardAreaForPlayer(0), const Rect.fromLTRB(268.8, 322.8, 531.2, 505.2));
      expectRect(layout.trickCardAreaForPlayer(1), const Rect.fromLTRB(104.8, 208.8, 367.2, 391.2));
      expectRect(layout.trickCardAreaForPlayer(2), const Rect.fromLTRB(268.8, 94.8, 531.2, 277.2));
      expectRect(layout.trickCardAreaForPlayer(3), const Rect.fromLTRB(432.8, 208.8, 695.2, 391.2));
    });

    test("cardOriginAreaForPlayer parks each seat off its screen edge", () {
      // cardWidth 262.4, cardHeight 182.4 in the 656x456 card area.
      final layout = makeLayout();
      expectRect(layout.cardOriginAreaForPlayer(0), const Rect.fromLTRB(268.8, 600, 531.2, 782.4));
      expectRect(layout.cardOriginAreaForPlayer(1), const Rect.fromLTRB(-262.4, 208.8, 0, 391.2));
      expectRect(layout.cardOriginAreaForPlayer(2), const Rect.fromLTRB(268.8, -182.4, 531.2, 0));
      expectRect(layout.cardOriginAreaForPlayer(3), const Rect.fromLTRB(800, 208.8, 1062.4, 391.2));
      expect(() => layout.cardOriginAreaForPlayer(4), throwsException);
    });

    test("dialogScale clamps shortestSide / 350 into [1, 2]", () {
      expect(makeLayout().dialogScale(), closeTo(600 / 350, 0.0001));
      final small = Layout()
        ..displaySize = const Size(300, 300)
        ..playerHeight = 30
        ..padding = EdgeInsets.zero;
      expect(small.dialogScale(), 1.0);
      final big = Layout()
        ..displaySize = const Size(1000, 900)
        ..playerHeight = 100
        ..padding = EdgeInsets.zero;
      expect(big.dialogScale(), 2.0);
    });
  });

  group("hand models (contents the shared display relies on)", () {
    test("DisplayedHand keeps its fields and defaults to normal styling", () {
      final hand = DisplayedHand(playerIndex: 2, cards: c("2H 3S"));
      expect(hand.playerIndex, 2);
      expect(hand.cards, [c("2H")[0], c("3S")[0]]);
      expect(hand.displayStyle, HandDisplayStyle.normal);
      // The game screens mutate these in place.
      hand.displayStyle = HandDisplayStyle.dummy;
      hand.cards = [];
      hand.playerIndex = 0;
      expect(hand.displayStyle, HandDisplayStyle.dummy);
      expect(hand.cards, isEmpty);
      expect(hand.playerIndex, 0);
    });

    test("PlayerHandParams keeps its fields and defaults", () {
      final cards = c("2H 3S");
      final params = PlayerHandParams(
        playerIndex: 1,
        cards: cards,
        highlightedCards: const [],
      );
      expect(params.key, isNull);
      expect(params.playerIndex, 1);
      expect(params.cards, cards);
      expect(params.highlightedCards, isEmpty);
      expect(params.animateFromCards, isNull);
      expect(params.onCardClicked, isNull);
      expect(params.displayStyle, HandDisplayStyle.normal);

      final clicked = PlayerHandParams(
        key: const Key("hand"),
        playerIndex: 3,
        cards: cards,
        highlightedCards: [cards[0]],
        animateFromCards: const [],
        onCardClicked: (_) {},
        displayStyle: HandDisplayStyle.dummy,
      );
      expect(clicked.key, const Key("hand"));
      expect(clicked.animateFromCards, isEmpty);
      expect(clicked.onCardClicked, isNotNull);
      expect(clicked.displayStyle, HandDisplayStyle.dummy);
    });
  });

  group("playerHandCardRects (hand-layout params)", () {
    test("bottom row: suit-grouped, rank-descending, single row at 0.74", () {
      final rects = playerHandCardRects(makeLayout(), c("2H 3H AH"), [Suit.hearts]);
      final keys = rects.keys.toList();
      expect(keys, [c("AH")[0], c("3H")[0], c("2H")[0]]);
      // widthOfNCards(3) = 86.1157 + 2 * 57.4105 = 200.9366 < 760: one row,
      // centered at 0.74 * 600 = 444.
      final startX = (800 - (cardW + 2 * cardPx)) / 2;
      final values = rects.values.toList();
      for (var i = 0; i < values.length; i++) {
        expect(values[i].width, closeTo(cardW, 0.01));
        expect(values[i].height, closeTo(120, 0.01));
        expect(values[i].top, closeTo(444, 0.01));
        expect(values[i].left, closeTo(startX + i * cardPx, 0.01));
      }
    });

    test("suitDisplayOrder groups by suit before rank", () {
      final rects = playerHandCardRects(
          makeLayout(), c("2H KH 2S"), [Suit.spades, Suit.hearts]);
      expect(rects.keys.toList(), [c("2S")[0], c("KH")[0], c("2H")[0]]);
    });

    test("customCardSort replaces the default ordering", () {
      final rects = playerHandCardRects(
        makeLayout(),
        c("AH 2H"),
        [Suit.hearts],
        customCardSort: (cards) => cards.toList().reversed.toList(),
      );
      expect(rects.keys.toList(), [c("2H")[0], c("AH")[0]]);
    });

    test("12 cards still fit one row; 13 split into 0.69/0.79 rows", () {
      final twelve = c("AH KH QH JH 10H 9H 8H 7H 6H 5H 4H 3H");
      final twelveRects = playerHandCardRects(makeLayout(), twelve, [Suit.hearts]);
      expect(twelveRects.length, 12);
      for (final rect in twelveRects.values) {
        expect(rect.top, closeTo(444, 0.01));
      }

      final thirteen = [...twelve, c("2H")[0]];
      final rects = playerHandCardRects(makeLayout(), thirteen, [Suit.hearts]);
      expect(rects.keys.toList(), thirteen);
      final upper = rects.values.where((r) => (r.top - 414).abs() < 0.01).toList();
      final lower = rects.values.where((r) => (r.top - 474).abs() < 0.01).toList();
      // 13 ~/ 2 = 6 upper cards go to the lower row; the first 7 stay up.
      expect(upper.length, 7);
      expect(lower.length, 6);
      // upperStartX = (800 - widthOfNCards(7)) / 2; lower is offset right by
      // half the inter-card step.
      final upperStartX = (800 - (cardW + 6 * cardPx)) / 2;
      for (var i = 0; i < upper.length; i++) {
        expect(upper[i].left, closeTo(upperStartX + i * cardPx, 0.01));
      }
      for (var i = 0; i < lower.length; i++) {
        expect(lower[i].left, closeTo(upperStartX + cardPx / 2 + i * cardPx, 0.01));
      }
    });

    test("the top opponent's rows anchor at playerHeight, not the fracs", () {
      final hearts = c("AH KH QH JH 10H 9H 8H 7H 6H 5H 4H 3H 2H");
      expect(hearts.length, 13);
      final p0 = playerHandCardRects(makeLayout(), hearts, [Suit.hearts]);
      final p2 = playerHandCardRects(makeLayout(), hearts, [Suit.hearts], playerIndex: 2);
      // p0 rows at 414/474 (0.69/0.79 fracs); p2: upper = playerHeight = 80,
      // lower = upper + (474 - 414) = 140.
      expect(p0.values.where((r) => (r.top - 414).abs() < 0.01).length, 7);
      expect(p0.values.where((r) => (r.top - 474).abs() < 0.01).length, 6);
      expect(p2.values.where((r) => (r.top - 80).abs() < 0.01).length, 7);
      expect(p2.values.where((r) => (r.top - 140).abs() < 0.01).length, 6);
    });

    test("left side stacks bottom-up with the 90-degree width/height swap", () {
      final rects = playerHandCardRects(makeLayout(), c("3H 2H"), [Suit.hearts], playerIndex: 1);
      expect(rects.keys.toList(), [c("3H")[0], c("2H")[0]]);
      // actual card 120 wide x 86.1157 tall, stored swapped (rotated);
      // xCenter = playerHeight + 60 = 140; step = 0.4 * 86.1157 = 34.4463,
      // first card at the bottom: yCenter = 300 + 34.4463/2.
      final cardH = 120 * 521 / 726;
      final step = 0.4 * cardH;
      final first = rects[c("3H")[0]]!;
      final second = rects[c("2H")[0]]!;
      expect(first.width, closeTo(cardH, 0.01));
      expect(first.height, closeTo(120, 0.01));
      expect(first.left, closeTo(140 - cardH / 2, 0.01));
      expect(first.top, closeTo(300 + step / 2 - 60, 0.01));
      expect(second.top, closeTo(300 + step / 2 - step - 60, 0.01));
    });
  });

  group("tamper self-tests (scratch copies under build/common-ui)", () {
    final tamperDir = Directory("build/common-ui");

    // common_ui.dart imports cards/card.dart, cards/trick.dart and
    // common.dart relatively; rewrite them to package: so the scratch copies
    // compile from build/common-ui/.
    String packageImports(String src) => src
        .replaceAll("import 'cards/card.dart';",
            "import 'package:cards_with_cats/cards/card.dart';")
        .replaceAll("import 'cards/trick.dart';",
            "import 'package:cards_with_cats/cards/trick.dart';")
        .replaceAll("import 'common.dart';",
            "import 'package:cards_with_cats/common.dart';");

    setUpAll(() {
      if (tamperDir.existsSync()) tamperDir.deleteSync(recursive: true);
      tamperDir.createSync(recursive: true);
      final cleanSrc =
          packageImports(File("lib/common_ui.dart").readAsStringSync());

      void write(String name, String content) =>
          File("${tamperDir.path}/$name").writeAsStringSync(content);

      // Tamper 1: rename the Hearts dropdown label.
      final label = cleanSrc.replaceAll("Text('Hearts', style: textStyle)",
          "Text('Härtz', style: textStyle)");
      expect(label, isNot(cleanSrc),
          reason: "the Hearts label tamper did not modify the source");
      write("ui_label.dart", label);

      // Tamper 2: drop the empty-string-hides-seat branch.
      final hide = cleanSrc
          .replaceAll("if (player >= values.length || values[player].isEmpty) return null;",
              "if (player >= values.length) return null;");
      expect(hide, isNot(cleanSrc),
          reason: "the empty-string-hide tamper did not modify the source");
      write("ui_hide.dart", hide);

      // Tamper 3: the subtitle line no longer renders.
      final subtitle = cleanSrc
          .replaceAll("if (subtitle != null && subtitle.isNotEmpty)",
              "if (subtitle != null && subtitle.isEmpty)");
      expect(subtitle, isNot(cleanSrc),
          reason: "the subtitle-line tamper did not modify the source");
      write("ui_subtitle.dart", subtitle);

      // Tamper 4: flip the emphasizedSeats emphasis colors.
      final emphasis = cleanSrc
          .replaceAll("color: isHighlighted ? Colors.yellow.shade200 : Colors.white,",
              "color: isHighlighted ? Colors.white : Colors.yellow.shade200,");
      expect(emphasis, isNot(cleanSrc),
          reason: "the emphasizedSeats flip did not modify the source");
      write("ui_emphasis.dart", emphasis);

      // Tamper 5: alter catImageForIndex's off-by-one.
      final cat = cleanSrc.replaceAll('"assets/cats/cat\${index + 1}.png"',
          '"assets/cats/cat\${index}.png"');
      expect(cat, isNot(cleanSrc),
          reason: "the catImageForIndex tamper did not modify the source");
      write("ui_cat.dart", cat);

      // Tamper 6: rename an AnimationMode member (uses included).
      final enumMember = cleanSrc.replaceAll("movingTrickCard", "movingCard");
      expect(enumMember, isNot(cleanSrc),
          reason: "the AnimationMode member rename did not modify the source");
      write("ui_enum.dart", enumMember);

      // verify_test.dart re-runs the original pins against each tampered copy;
      // every test below must fail, because the tamper broke a pinned contract.
      write("verify_test.dart", r'''
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cards_with_cats/cards/card.dart';
import 'package:cards_with_cats/common.dart';

import 'ui_label.dart' as label;
import 'ui_hide.dart' as hide;
import 'ui_subtitle.dart' as subtitle;
import 'ui_emphasis.dart' as emphasis;
import 'ui_cat.dart' as cat;
import 'ui_enum.dart' as enummember;

// Each tampered copy defines its own Layout, so each test makes its layout
// from its own namespace.
hide.Layout hideLayout() =>
    hide.Layout()..displaySize = const Size(800, 600)
      ..playerHeight = 80
      ..padding = EdgeInsets.zero;

subtitle.Layout subtitleLayout() =>
    subtitle.Layout()..displaySize = const Size(800, 600)
      ..playerHeight = 80
      ..padding = EdgeInsets.zero;

emphasis.Layout emphasisLayout() =>
    emphasis.Layout()..displaySize = const Size(800, 600)
      ..playerHeight = 80
      ..padding = EdgeInsets.zero;

Future<void> pumpUi(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
}

void main() {
  testWidgets("renamed Hearts label breaks the dropdown label pin",
      (tester) async {
    await pumpUi(tester, label.GameTypeDropdown(
      gameType: GameType.hearts,
      onChanged: (_) {},
      textStyle: const TextStyle(),
    ));
    final dropdown =
        tester.widget<DropdownButton<GameType>>(find.byType(DropdownButton<GameType>));
    // Original pin: the exact dropdown labels.
    expect(
      dropdown.items!.map((i) => (i.child as Text).data!).toList(),
      ['Hearts', 'Spades', 'Oh Hell', 'Scum'],
    );
  });

  testWidgets("dropped empty-string-hide breaks the seat-hidden pin",
      (tester) async {
    await pumpUi(tester, SizedBox(
      width: 800,
      height: 600,
      child: hide.SeatTallies(
        layout: hideLayout(),
        values: const ["S0", "S1", "", "S3"],
      ),
    ));
    // Original pin: an empty string hides that seat's readout entirely.
    expect(find.byType(Text), findsNWidgets(3));
  });

  testWidgets("removed subtitle line breaks the subtitle pin", (tester) async {
    await pumpUi(tester, SizedBox(
      width: 800,
      height: 600,
        child: subtitle.SeatTallies(
          layout: subtitleLayout(),
          values: const ["S0", "S1", "S2", "S3"],
          subtitles: const ["sub0", "", null],
      ),
    ));
    // Original pin: an optional subtitle renders a second Text.
    expect(find.text("sub0"), findsOneWidget);
  });

  testWidgets("flipped emphasizedSeats breaks the emphasis pin", (tester) async {
    await pumpUi(tester, SizedBox(
      width: 800,
      height: 600,
        child: emphasis.SeatTallies(
          layout: emphasisLayout(),
          values: const ["S0", "S1", "S2", "S3"],
          highlighted: const {1},
        ),
    ));
    // Original pin: highlighted seats draw their text in yellow.shade200.
    expect(tester.widget<Text>(find.text("S1")).style!.color,
        Colors.yellow.shade200);
  });

  test("altered catImageForIndex breaks the image path pin", () {
    // Original pin: the 1-based cat asset path.
    expect(cat.catImageForIndex(0), "assets/cats/cat1.png");
  });

  test("renamed AnimationMode member breaks the enum pin", () {
    // Original pin: the exact AnimationMode member names.
    expect(
      enummember.AnimationMode.values.map((e) => e.name).toList(),
      ["none", "movingTrickCard", "holdingCompletedTrick", "movingTrickToWinner"],
    );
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
        ["test", "--reporter=expanded", "build/common-ui/verify_test.dart"],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      final out = (result.stdout as String) + (result.stderr as String);
      expect(result.exitCode, isNot(0),
          reason: "tampered copies must break the original pins; output:\n$out");
      // Each of the six tampered pins must fail (flutter test prints "<name> [E]").
      for (final name in [
        "renamed Hearts label breaks the dropdown label pin",
        "dropped empty-string-hide breaks the seat-hidden pin",
        "removed subtitle line breaks the subtitle pin",
        "flipped emphasizedSeats breaks the emphasis pin",
        "altered catImageForIndex breaks the image path pin",
        "renamed AnimationMode member breaks the enum pin",
      ]) {
        expect(out, contains("$name [E]"),
            reason: "verify test did not fail '$name'; output:\n$out");
      }
    });
  });
}
