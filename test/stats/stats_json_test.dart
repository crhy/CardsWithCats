import "dart:io";
import "package:flutter_test/flutter_test.dart";
import "package:path/path.dart" as p;
import "package:cards_with_cats/hearts/hearts_stats.dart";
import "package:cards_with_cats/ohhell/ohhell_stats.dart";
import "package:cards_with_cats/spades/spades_stats.dart";
import "package:cards_with_cats/stats/stats_json.dart";
import "package:cards_with_cats/stats/stats_store.dart";

HeartsStats populatedHearts() => HeartsStats(
      numMatches: 7,
      matchesWon: 2,
      matchesTied: 1,
      totalMatchPointsTaken: 96,
      numRounds: 12,
      numRoundsWithJdRule: 4,
      totalRoundPointsTakenWithoutJdRule: 26,
      totalRoundPointsTakenWithJdRule: 12,
      numQsTaken: 3,
      numJdTaken: 1,
      numMoonShoots: 2,
      numOpponentMoonShoots: 5,
    );

SpadesStats populatedSpades() => SpadesStats(
      numMatches: 11,
      matchesWon: 4,
      matchesTied: 1,
      totalMatchPoints: 1200,
      numBagPenalties: 2,
      numRounds: 30,
      numRoundsWithBagsEnabled: 20,
      totalRoundPoints: 900,
      numBidsAttempted: 28,
      numBidsMade: 19,
      totalBids: 88,
      totalBagsTaken: 14,
      numNilBidsAttempted: 3,
      numNilBidsMade: 1,
      totalOpponentMatchPoints: 1100,
      totalOpponentRoundPoints: 850,
      numOpponentBidsAttempted: 27,
      numOpponentBidsMade: 16,
      totalOpponentBids: 80,
      totalOpponentBagsTaken: 12,
      numOpponentNilBidsAttempted: 2,
      numOpponentNilBidsMade: 1,
    );

OhHellStats populatedOhHell() => OhHellStats(
      numMatches: 5,
      matchesWon: 2,
      matchesTied: 1,
      numRounds: 18,
      numBidsMade: 11,
    );

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync("cardswithcats_stats_json_");
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test("the three file names are exactly hearts/spades/ohhell.json under the base dir", () {
    final store = JsonFileStatsStore(baseDirectory: dir);
    expect(store.heartsPath(), p.join(dir.path, "hearts.json"));
    expect(store.spadesPath(), p.join(dir.path, "spades.json"));
    expect(store.ohHellPath(), p.join(dir.path, "ohhell.json"));
  });

  test("every read* returns null before any file exists", () async {
    final store = JsonFileStatsStore(baseDirectory: dir);
    expect(await store.readHeartsStats(), isNull);
    expect(await store.readSpadesStats(), isNull);
    expect(await store.readOhHellStats(), isNull);
  });

  test("write then read round-trips with toJson/fromJson fidelity", () async {
    final store = JsonFileStatsStore(baseDirectory: dir);

    final h = populatedHearts();
    await store.writeHeartsStats(h);
    final backH = await store.readHeartsStats();
    expect(backH, isNotNull);
    expect(backH!.toJson(), h.toJson());
    expect(File(store.heartsPath()).existsSync(), true);

    final s = populatedSpades();
    await store.writeSpadesStats(s);
    final backS = await store.readSpadesStats();
    expect(backS, isNotNull);
    expect(backS!.toJson(), s.toJson());
    expect(File(store.spadesPath()).existsSync(), true);

    final o = populatedOhHell();
    await store.writeOhHellStats(o);
    final backO = await store.readOhHellStats();
    expect(backO, isNotNull);
    expect(backO!.toJson(), o.toJson());
    expect(File(store.ohHellPath()).existsSync(), true);
  });

  test("readJsonFromFile returns null when the file is missing", () async {
    final missing = p.join(dir.path, "does-not-exist.json");
    expect(await readJsonFromFile(missing), isNull);
  });

  test("readJsonFromFile returns null for present-but-undecodable content (catch path)", () async {
    final bad = File(p.join(dir.path, "broken.json"));
    bad.writeAsStringSync("{ this is not valid json ");
    expect(await readJsonFromFile(bad.path), isNull);
  });

  test("readJsonFromFile returns the decoded value for valid JSON", () async {
    final good = File(p.join(dir.path, "good.json"));
    good.writeAsStringSync("{\"a\": 1, \"b\": [2, 3]}");
    final decoded = await readJsonFromFile(good.path);
    expect(decoded, isA<Map<String, dynamic>>());
    expect(decoded["a"], 1);
    expect((decoded["b"] as List).length, 2);
  });
}
