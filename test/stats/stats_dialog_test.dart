// Guards the untested StatsDialog (lib/stats_dialog.dart): the per-game stats
// tables the settings UI reads. Port of the shipped f350 ScumWithFriends guard
// onto the cards_with_cats package and the populated* fixtures owned by
// test/stats/stats_store_test.dart. Pins the "Statistics" title and the
// OK/onClose button, that the table only renders once _loadStats has
// completed, the three selectedMatchType branches (hearts/spades/ohHell, plus
// the Scum fall-through to SizedBox), the exact row label lists, the computed
// values (Rounds played (no J♦) = numRounds - numRoundsWithJdRule, the
// "<made>/<attempted>" slash strings), the toStringAsFixed(1)/(2) precisions,
// and the "--" fallbacks when a denominator is 0 (empty stats).
// Ends with tamper self-tests under build/stats-dialog/ scratch copies proving
// the guards are not vacuous.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cards_with_cats/common.dart';
import 'package:cards_with_cats/common_ui.dart';
import 'package:cards_with_cats/hearts/hearts_stats.dart';
import 'package:cards_with_cats/ohhell/ohhell_stats.dart';
import 'package:cards_with_cats/spades/spades_stats.dart';
import 'package:cards_with_cats/stats/stats_store.dart';
import 'package:cards_with_cats/stats_dialog.dart';

import 'stats_store_test.dart' show populatedHearts, populatedSpades, populatedOhHell;

Layout makeLayout() => Layout()
  ..displaySize = const Size(800, 600)
  ..playerHeight = 80
  ..padding = EdgeInsets.zero;

// The full ordered name/value cell list of the hearts table for
// populatedHearts(numMatches: 7, totalMatchPointsTaken: 96, numRounds: 12,
// numRoundsWithJdRule: 4, ...):
//   Average points/match = 96/7 = 13.7 (toStringAsFixed(1))
//   Rounds played (no J♦) = numRounds - numRoundsWithJdRule = 12 - 4 = 8
//   Avg points/round (no J♦) = 26/8 = 3.25 (toStringAsFixed(2))
//   Rounds played (with J♦) = 4
//   Avg points/round (with J♦) = 12/4 = 3.00 (toStringAsFixed(2))
const expectedHeartsCells = [
  "Matches played", "7",
  "Matches won", "2",
  "Matches tied", "1",
  "Average points/match", "13.7",
  "Rounds played (no J♦)", "8",
  "Avg points/round (no J♦)", "3.25",
  "Rounds played (with J♦)", "4",
  "Avg points/round (with J♦)", "3.00",
  "Q♠ taken", "3",
  "J♦ taken", "1",
  "Moon shoots", "2",
  "Opponent moon shoots", "5",
];

// populatedSpades(numMatches: 11, totalMatchPoints: 1200, totalOpponentMatchPoints: 1100, ...):
//   Average points/match = 1200/11 = 109.1 (toStringAsFixed(1))
//   Opp. average points/match = 1100/11 = 100.0 (toStringAsFixed(1))
//   Bids made/attempted = 19/28, Average bid = 88/28 = 3.14 (toStringAsFixed(2))
//   Nil made/attempted = 1/3, Average bags = 14/20 = 0.70 (toStringAsFixed(2))
//   Opp. bids made/attempted = 16/27, Opp. average bid = 80/27 = 2.96
//   Opp. nil made/attempted = 1/2, Opp. average bags = 12/20 = 0.60
const expectedSpadesCells = [
  "Matches played", "11",
  "Matches won", "4",
  "Average points/match", "109.1",
  "Opp. average points/match", "100.0",
  "Bids made/attempted", "19/28",
  "Average bid", "3.14",
  "Nil made/attempted", "1/3",
  "Average bags", "0.70",
  "Opp. bids made/attempted", "16/27",
  "Opp. average bid", "2.96",
  "Opp. nil made/attempted", "1/2",
  "Opp. average bags", "0.60",
];

// populatedOhHell(numMatches: 5, numRounds: 18, numBidsMade: 11):
// Bids made/attempted is numBidsMade/numRounds = 11/18.
const expectedOhHellCells = [
  "Matches played", "5",
  "Matches won", "2",
  "Matches tied", "1",
  "Bids made/attempted", "11/18",
];

/// A store whose reads hang until each Completer fires; used to pin that the
/// table only appears after _loadStats' three awaits have completed.
class DeferredStatsStore implements StatsStore {
  final Completer<HeartsStats?> hearts = Completer<HeartsStats?>();
  final Completer<SpadesStats?> spades = Completer<SpadesStats?>();
  final Completer<OhHellStats?> ohHell = Completer<OhHellStats?>();

  @override
  Future<HeartsStats?> readHeartsStats() => hearts.future;
  @override
  Future<void> writeHeartsStats(HeartsStats stats) async {}
  @override
  Future<SpadesStats?> readSpadesStats() => spades.future;
  @override
  Future<void> writeSpadesStats(SpadesStats stats) async {}
  @override
  Future<OhHellStats?> readOhHellStats() => ohHell.future;
  @override
  Future<void> writeOhHellStats(OhHellStats stats) async {}
}

Future<void> pumpStats(WidgetTester tester, StatsStore store,
    {void Function()? onClose}) async {
  await tester.pumpWidget(MaterialApp(
    home: StatsDialog(
      layout: makeLayout(),
      statsStore: store,
      onClose: onClose ?? () {},
    ),
  ));
  await tester.pumpAndSettle();
}

/// The dialog's table cells in document order: name, value, name, value, ...
List<String> tableCells(WidgetTester tester) => tester
    .widgetList<Text>(find.descendant(of: find.byType(Table), matching: find.byType(Text)))
    .map((t) => t.data ?? t.textSpan!.toPlainText())
    .toList();

void selectMatch(WidgetTester tester, GameType type) {
  tester.widget<GameTypeDropdown>(find.byType(GameTypeDropdown)).onChanged(type);
}

void main() {
  final seeded = () {
    final store = InMemoryStatsStore();
    store.writeHeartsStats(populatedHearts());
    store.writeSpadesStats(populatedSpades());
    store.writeOhHellStats(populatedOhHell());
    return store;
  };

  group("StatsDialog chrome", () {
    testWidgets("shows the Statistics title and an OK button bound to onClose",
        (tester) async {
      var closed = 0;
      await pumpStats(tester, seeded(), onClose: () => closed++);

      expect(find.text("Statistics"), findsOneWidget);
      expect(find.text("OK"), findsOneWidget);
      expect(closed, 0);

      await tester.tap(find.text("OK"));
      await tester.pumpAndSettle();
      expect(closed, 1);
    });

    testWidgets("the table renders only after _loadStats completes, not before",
        (tester) async {
      final store = DeferredStatsStore();
      await tester.pumpWidget(MaterialApp(
        home: StatsDialog(layout: makeLayout(), statsStore: store, onClose: () {}),
      ));
      await tester.pump();

      // loaded == false: the dialog is up but no table rows yet.
      expect(find.text("Statistics"), findsOneWidget);
      expect(find.text("OK"), findsOneWidget);
      expect(find.byType(Table), findsNothing);
      expect(find.text("Matches played"), findsNothing);

      store.hearts.complete(populatedHearts());
      store.spades.complete(populatedSpades());
      store.ohHell.complete(populatedOhHell());
      await tester.pumpAndSettle();

      expect(find.byType(Table), findsOneWidget);
      expect(tableCells(tester), equals(expectedHeartsCells));
    });
  });

  group("selectedMatchType table branches", () {
    testWidgets("defaults to the hearts table", (tester) async {
      await pumpStats(tester, seeded());
      expect(tester.widget<GameTypeDropdown>(find.byType(GameTypeDropdown)).gameType,
          GameType.hearts);
      expect(tableCells(tester), equals(expectedHeartsCells));
    });

    testWidgets("switching to Spades swaps in the spades table", (tester) async {
      await pumpStats(tester, seeded());
      selectMatch(tester, GameType.spades);
      await tester.pumpAndSettle();
      expect(tableCells(tester), equals(expectedSpadesCells));
    });

    testWidgets("switching to Oh Hell swaps in the ohHell table", (tester) async {
      await pumpStats(tester, seeded());
      selectMatch(tester, GameType.ohHell);
      await tester.pumpAndSettle();
      expect(tableCells(tester), equals(expectedOhHellCells));
    });

    testWidgets("any other GameType (Scum) falls through to SizedBox: no table",
        (tester) async {
      await pumpStats(tester, seeded());
      selectMatch(tester, GameType.scum);
      await tester.pumpAndSettle();
      expect(find.byType(Table), findsNothing);
      expect(find.text("Statistics"), findsOneWidget);
      expect(find.text("OK"), findsOneWidget);
    });
  });

  group("computed rows and precisions", () {
    testWidgets("hearts: Rounds played (no J♦) = numRounds - numRoundsWithJdRule "
        "and the 1/2-decimal precisions", (tester) async {
      // Fixture: numRounds 12, numRoundsWithJdRule 4 -> 8; 26/8=3.25; 12/4=3.00.
      await pumpStats(tester, seeded());
      expect(tableCells(tester), equals(expectedHeartsCells));
      final cells = tableCells(tester);
      expect(cells[cells.indexOf("Rounds played (no J♦)") + 1], "8");
      expect(cells[cells.indexOf("Avg points/round (no J♦)") + 1], "3.25");
      expect(cells[cells.indexOf("Avg points/round (with J♦)") + 1], "3.00");
    });

    testWidgets("spades: the made/attempted slash strings and precisions",
        (tester) async {
      await pumpStats(tester, seeded());
      selectMatch(tester, GameType.spades);
      await tester.pumpAndSettle();
      final cells = tableCells(tester);
      expect(cells[cells.indexOf("Bids made/attempted") + 1], "19/28");
      expect(cells[cells.indexOf("Nil made/attempted") + 1], "1/3");
      expect(cells[cells.indexOf("Opp. bids made/attempted") + 1], "16/27");
      expect(cells[cells.indexOf("Opp. nil made/attempted") + 1], "1/2");
      expect(cells[cells.indexOf("Average bid") + 1], "3.14");
      expect(cells[cells.indexOf("Average bags") + 1], "0.70");
      expect(cells[cells.indexOf("Opp. average bid") + 1], "2.96");
      expect(cells[cells.indexOf("Opp. average bags") + 1], "0.60");
      expect(cells[cells.indexOf("Average points/match") + 1], "109.1");
      expect(cells[cells.indexOf("Opp. average points/match") + 1], "100.0");
    });

    testWidgets("ohHell: Bids made/attempted = numBidsMade/numRounds",
        (tester) async {
      await pumpStats(tester, seeded());
      selectMatch(tester, GameType.ohHell);
      await tester.pumpAndSettle();
      final cells = tableCells(tester);
      expect(cells[cells.indexOf("Bids made/attempted") + 1], "11/18");
    });
  });

  group("'--' fallbacks on empty stats (every denominator 0)", () {
    testWidgets("hearts empty: three null averages show '--'", (tester) async {
      await pumpStats(tester, InMemoryStatsStore());
      // Average points/match, Avg points/round (no J♦), Avg points/round (with J♦).
      expect(find.text("--"), findsNWidgets(3));
    });

    testWidgets("spades empty: six null averages show '--', counts are '0/0'",
        (tester) async {
      await pumpStats(tester, InMemoryStatsStore());
      selectMatch(tester, GameType.spades);
      await tester.pumpAndSettle();
      expect(find.text("--"), findsNWidgets(6));
      expect(find.text("0/0"), findsNWidgets(4));
    });

    testWidgets("ohHell empty: no averages, bids show 0/0 and no '--'",
        (tester) async {
      await pumpStats(tester, InMemoryStatsStore());
      selectMatch(tester, GameType.ohHell);
      await tester.pumpAndSettle();
      expect(find.text("--"), findsNothing);
      expect(find.text("0/0"), findsOneWidget);
    });
  });

  group("tamper self-tests (scratch copies under build/stats-dialog)", () {
    final tamperDir = Directory("build/stats-dialog");

    // stats_dialog.dart imports 'common.dart', 'common_ui.dart' and
    // 'hearts/hearts_stats.dart' relatively; rewrite them to package: so the
    // scratch copies compile from build/stats-dialog/.
    String packageImports(String src) => src
        .replaceAll("import 'common.dart';",
            "import 'package:cards_with_cats/common.dart';")
        .replaceAll("import 'common_ui.dart';",
            "import 'package:cards_with_cats/common_ui.dart';")
        .replaceAll("import 'hearts/hearts_stats.dart';",
            "import 'package:cards_with_cats/hearts/hearts_stats.dart';");

    setUpAll(() {
      if (tamperDir.existsSync()) tamperDir.deleteSync(recursive: true);
      tamperDir.createSync(recursive: true);
      final cleanSrc =
          packageImports(File("lib/stats_dialog.dart").readAsStringSync());

      void write(String name, String content) =>
          File("${tamperDir.path}/$name").writeAsStringSync(content);

      write("stats_dialog_clean.dart", cleanSrc);

      // Tamper 1: drop the OK button's binding to onClose.
      final noClose = cleanSrc.replaceAll(
          'onPressed: widget.onClose,', 'onPressed: () {},');
      expect(noClose, isNot(cleanSrc),
          reason: "the OK/onClose tamper did not modify the source");
      write("stats_dialog_noclose.dart", noClose);

      // Tamper 2: remove the loaded gate -> the table builds before the reads.
      final nogate = cleanSrc.replaceAll(
          'if (loaded) Flexible(child: Scrollbar(',
          'Flexible(child: Scrollbar(');
      expect(nogate, isNot(cleanSrc),
          reason: "the loaded-gate tamper did not modify the source");
      write("stats_dialog_nogate.dart", nogate);

      // Tamper 3: rename a hearts row label.
      final label = cleanSrc.replaceAll(
          'statsTableRow("Matches played", stats.numMatches.toString()),',
          'statsTableRow("Matches finished", stats.numMatches.toString()),');
      expect(label, isNot(cleanSrc),
          reason: "the label tamper did not modify the source");
      write("stats_dialog_label.dart", label);

      // Tamper 4: "Rounds played (no J♦)" stops subtracting numRoundsWithJdRule.
      final computed = cleanSrc.replaceAll(
          'statsTableRow("Rounds played (no J♦)", roundsWithoutJd.toString()),',
          'statsTableRow("Rounds played (no J♦)", stats.numRounds.toString()),');
      expect(computed, isNot(cleanSrc),
          reason: "the computed-row tamper did not modify the source");
      write("stats_dialog_computed.dart", computed);

      // Tamper 5: the ohHell branch no longer matches -> falls to SizedBox.
      final branch = cleanSrc.replaceAll(
          "selectedMatchType == GameType.ohHell ?",
          "selectedMatchType == GameType.bridge ?");
      expect(branch, isNot(cleanSrc),
          reason: "the selectedMatchType branch flip did not modify the source");
      write("stats_dialog_branch.dart", branch);

      // Tamper 6: the fall-through is no longer an empty SizedBox.
      final fallthrough = cleanSrc.replaceAll(
          'const SizedBox(),',
          'ohHellStatsTable(ohHellStats, widget.layout),');
      expect(fallthrough, isNot(cleanSrc),
          reason: "the fall-through tamper did not modify the source");
      write("stats_dialog_fallthrough.dart", fallthrough);

      // A single verify_test.dart that imports every tampered copy and runs the
      // original test's pinned expects against each. Every expect below is what
      // the clean test asserts; running it against a tampered copy must make at
      // least one expect fail.
      write("verify_test.dart", r'''
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cards_with_cats/common.dart';
import 'package:cards_with_cats/common_ui.dart';
import 'package:cards_with_cats/hearts/hearts_stats.dart';
import 'package:cards_with_cats/ohhell/ohhell_stats.dart';
import 'package:cards_with_cats/spades/spades_stats.dart';
import 'package:cards_with_cats/stats/stats_store.dart';

import 'stats_dialog_noclose.dart' as noclose;
import 'stats_dialog_nogate.dart' as nogate;
import 'stats_dialog_label.dart' as label;
import 'stats_dialog_computed.dart' as computed;
import 'stats_dialog_branch.dart' as branch;
import 'stats_dialog_fallthrough.dart' as fallthrough;

Layout makeLayout() => Layout()
  ..displaySize = const Size(800, 600)
  ..playerHeight = 80
  ..padding = EdgeInsets.zero;

// The same fixture values test/stats/stats_store_test.dart's populated* use.
HeartsStats populatedHearts() => HeartsStats(
      numMatches: 7, matchesWon: 2, matchesTied: 1, totalMatchPointsTaken: 96,
      numRounds: 12, numRoundsWithJdRule: 4,
      totalRoundPointsTakenWithoutJdRule: 26, totalRoundPointsTakenWithJdRule: 12,
      numQsTaken: 3, numJdTaken: 1, numMoonShoots: 2, numOpponentMoonShoots: 5,
    );
SpadesStats populatedSpades() => SpadesStats(
      numMatches: 11, matchesWon: 4, matchesTied: 1, totalMatchPoints: 1200,
      numBagPenalties: 2, numRounds: 30, numRoundsWithBagsEnabled: 20,
      totalRoundPoints: 900, numBidsAttempted: 28, numBidsMade: 19, totalBids: 88,
      totalBagsTaken: 14, numNilBidsAttempted: 3, numNilBidsMade: 1,
      totalOpponentMatchPoints: 1100, totalOpponentRoundPoints: 850,
      numOpponentBidsAttempted: 27, numOpponentBidsMade: 16,
      totalOpponentBids: 80, totalOpponentBagsTaken: 12,
      numOpponentNilBidsAttempted: 2, numOpponentNilBidsMade: 1,
    );
OhHellStats populatedOhHell() => OhHellStats(
      numMatches: 5, matchesWon: 2, matchesTied: 1, numRounds: 18, numBidsMade: 11,
    );

StatsStore seeded() {
  final store = InMemoryStatsStore();
  store.writeHeartsStats(populatedHearts());
  store.writeSpadesStats(populatedSpades());
  store.writeOhHellStats(populatedOhHell());
  return store;
}

class DeferredStatsStore implements StatsStore {
  final Completer<HeartsStats?> hearts = Completer<HeartsStats?>();
  final Completer<SpadesStats?> spades = Completer<SpadesStats?>();
  final Completer<OhHellStats?> ohHell = Completer<OhHellStats?>();

  @override
  Future<HeartsStats?> readHeartsStats() => hearts.future;
  @override
  Future<void> writeHeartsStats(HeartsStats stats) async {}
  @override
  Future<SpadesStats?> readSpadesStats() => spades.future;
  @override
  Future<void> writeSpadesStats(SpadesStats stats) async {}
  @override
  Future<OhHellStats?> readOhHellStats() => ohHell.future;
  @override
  Future<void> writeOhHellStats(OhHellStats stats) async {}
}

List<String> tableCells(WidgetTester tester) => tester
    .widgetList<Text>(find.descendant(of: find.byType(Table), matching: find.byType(Text)))
    .map((t) => t.data ?? t.textSpan!.toPlainText())
    .toList();

const expectedHeartsCells = [
  "Matches played", "7",
  "Matches won", "2",
  "Matches tied", "1",
  "Average points/match", "13.7",
  "Rounds played (no J♦)", "8",
  "Avg points/round (no J♦)", "3.25",
  "Rounds played (with J♦)", "4",
  "Avg points/round (with J♦)", "3.00",
  "Q♠ taken", "3",
  "J♦ taken", "1",
  "Moon shoots", "2",
  "Opponent moon shoots", "5",
];

Future<void> pump(WidgetTester tester, Widget dialog) async {
  await tester.pumpWidget(MaterialApp(home: dialog));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets("dropped OK/onClose binding breaks the OK closes-the-dialog pin",
      (tester) async {
    var closed = 0;
    await pump(tester, noclose.StatsDialog(
        layout: makeLayout(), statsStore: seeded(), onClose: () => closed++));
    // Original pin: tapping OK calls onClose exactly once.
    await tester.tap(find.text("OK"));
    await tester.pumpAndSettle();
    expect(closed, 1);
  });

  testWidgets("removed loaded gate builds the table before the reads complete",
      (tester) async {
    // Original pin: with all three reads pending, no table and no rows yet.
    // Without the gate the build reads the unassigned late stats fields.
    await pump(tester, nogate.StatsDialog(
        layout: makeLayout(), statsStore: DeferredStatsStore(), onClose: () {}));
    expect(find.byType(Table), findsNothing);
  });

  testWidgets("renamed hearts row label breaks the hearts cell-list pin",
      (tester) async {
    await pump(tester, label.StatsDialog(
        layout: makeLayout(), statsStore: seeded(), onClose: () {}));
    // Original pin: the exact hearts cell list, from "Matches played" on.
    expect(tableCells(tester), equals(expectedHeartsCells));
  });

  testWidgets("uncomputed Rounds played (no J♦) row breaks the 8 pin",
      (tester) async {
    await pump(tester, computed.StatsDialog(
        layout: makeLayout(), statsStore: seeded(), onClose: () {}));
    // Original pin: 12 - 4 = 8 rounds without the J♦ rule.
    final cells = tableCells(tester);
    expect(cells[cells.indexOf("Rounds played (no J♦)") + 1], "8");
  });

  testWidgets("flipped ohHell branch breaks the Oh Hell table pin",
      (tester) async {
    await pump(tester, branch.StatsDialog(
        layout: makeLayout(), statsStore: seeded(), onClose: () {}));
    tester.widget<GameTypeDropdown>(find.byType(GameTypeDropdown))
        .onChanged(GameType.ohHell);
    await tester.pumpAndSettle();
    // Original pin: Oh Hell shows the Bids made/attempted row.
    expect(find.text("Bids made/attempted"), findsOneWidget);
  });

  testWidgets("non-SizedBox fall-through breaks the Scum no-table pin",
      (tester) async {
    await pump(tester, fallthrough.StatsDialog(
        layout: makeLayout(), statsStore: seeded(), onClose: () {}));
    tester.widget<GameTypeDropdown>(find.byType(GameTypeDropdown))
        .onChanged(GameType.scum);
    await tester.pumpAndSettle();
    // Original pin: Scum shows no stats table at all.
    expect(find.byType(Table), findsNothing);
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
        ["test", "--reporter=expanded", "build/stats-dialog/verify_test.dart"],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      final out = (result.stdout as String) + (result.stderr as String);
      expect(result.exitCode, isNot(0),
          reason: "tampered copies must break the original pins; output:\n$out");
      // Each of the six tampered pins must fail (flutter test prints "<name> [E]").
      for (final label in [
        "dropped OK/onClose binding breaks the OK closes-the-dialog pin",
        "removed loaded gate builds the table before the reads complete",
        "renamed hearts row label breaks the hearts cell-list pin",
        "uncomputed Rounds played (no J♦) row breaks the 8 pin",
        "flipped ohHell branch breaks the Oh Hell table pin",
        "non-SizedBox fall-through breaks the Scum no-table pin",
      ]) {
        expect(out, contains("$label [E]"),
            reason: "verify test did not fail '$label'; output:\n$out");
      }
    });
  });
}
