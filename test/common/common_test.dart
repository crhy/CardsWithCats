// Guards the shipped-but-never-directly-asserted lib/common.dart, the pure
// GameType enum every game's UI and CLI parses from a string. Before this
// file test/common/ did not exist and the only `fromString` hits in test/
// were ContractBid.fromString (a different class), so a one-line edit to
// GameType (rename, reorder, re-case a member, loosen the matcher) would
// silently change what "hearts"/"spades"/"ohHell"/"scum"/"bridge" mean
// across the app. The file is identical to the ScumWithFriends copy of
// common.dart, so this guard is the f365 guard ported with only the
// package:scum_with_friends -> cards_with_cats import swapped.
//
// Pinned contract (deterministic, pure, no audio/io):
//   * the exact member set and order of GameType is
//     [hearts, spades, ohHell, scum, bridge] (ohHell is camel-cased, and
//     bridge stays a member even though the UI dropdown leaves it out),
//   * fromString round-trips every member through its .name
//     (fromString(e.name) == e for all five),
//   * matching is exact and case-sensitive: "Hearts", "hearts ", "" and
//     "nope" all yield null, so the round-trip pin is not vacuous,
//   * GameType.scum is a distinct member from GameType.hearts and parses
//     from "scum": the scum-vs-hearts scoring distinction the lane depends
//     on.

import "package:flutter_test/flutter_test.dart";
import "package:cards_with_cats/common.dart";

void main() {
  test("GameType has exactly [hearts, spades, ohHell, scum, bridge] in order",
      () {
    expect(
      GameType.values,
      equals(const [
        GameType.hearts,
        GameType.spades,
        GameType.ohHell,
        GameType.scum,
        GameType.bridge,
      ]),
    );
  });

  test("member names are exactly hearts, spades, ohHell, scum, bridge", () {
    expect(
      GameType.values.map((e) => e.name),
      equals(const ["hearts", "spades", "ohHell", "scum", "bridge"]),
    );
  });

  test("fromString round-trips every member through its .name", () {
    for (final e in GameType.values) {
      expect(GameType.fromString(e.name), e);
    }
  });

  test("fromString is exact and case-sensitive: near-misses yield null", () {
    expect(GameType.fromString("Hearts"), isNull); // wrong case
    expect(GameType.fromString("hearts "), isNull); // trailing space
    expect(GameType.fromString(""), isNull); // empty
    expect(GameType.fromString("nope"), isNull); // unknown
    expect(GameType.fromString("ohhell"), isNull); // ohHell is camel-cased
    expect(GameType.fromString("Oh Hell"), isNull); // the label, not the name
  });

  test("scum is a distinct member from hearts and parses from \"scum\"", () {
    expect(GameType.scum == GameType.hearts, isFalse);
    expect(GameType.fromString("scum"), GameType.scum);
    expect(GameType.fromString("scum"), isNot(GameType.hearts));
  });
}
