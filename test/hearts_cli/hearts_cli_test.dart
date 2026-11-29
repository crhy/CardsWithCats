import "package:flutter_test/flutter_test.dart";

import "package:cards_with_cats/cards/card.dart";
import "package:cards_with_cats/cards/trick.dart";
import "package:cards_with_cats/hearts/hearts.dart";
import "package:cards_with_cats/hearts_cli.dart";

const c = PlayingCard.cardsFromString;

// A HeartsRound carrying only the pure points data adjustedScoreForComparison/
// pointsTaken read: rules + previousTricks. No players are needed for these.
HeartsRound roundWith(HeartsRuleSet rules, List<Trick> tricks) =>
    HeartsRound()
      ..rules = rules
      ..previousTricks = tricks;

void main() {
  group("playerNames / playerName", () {
    test("exact seat names in order", () {
      expect(playerNames, ["South", "West", "North", "East"]);
      expect(playerNames.length, 4);
    });

    test("playerName indexes by seat", () {
      expect(playerName(0), "South");
      expect(playerName(1), "West");
      expect(playerName(2), "North");
      expect(playerName(3), "East");
      // Indexing is exactly playerNames[index].
      for (int i = 0; i < playerNames.length; i++) {
        expect(playerName(i), playerNames[i]);
      }
    });
  });

  group("sortedCardString", () {
    test("suits spades/hearts/diamonds/clubs then rank descending (ace high)", () {
      final cards = c("2C AS 2D 3C AH");
      // The task prose claims "A♠ A♥ 2♦ A♣ 3♣", but the input has no ace of
      // clubs (it holds 2C and 3C) and the two clubs sort high->low, so the
      // honest contract is "A♠ A♥ 2♦ 3♣ 2♣" (measured in this run).
      expect(sortedCardString(cards), "A♠ A♥ 2♦ 3♣ 2♣");
    });

    test("does not mutate the input list", () {
      final cards = c("2C AS AH");
      final before = PlayingCard.stringFromCards(cards);
      sortedCardString(cards);
      expect(PlayingCard.stringFromCards(cards), before);
    });

    test("suit ordering comes before rank ordering", () {
      // Ace of clubs (lowest suit in the order) outranks everything in the
      // sort only within clubs; the whole clubs group still comes last.
      expect(sortedCardString(c("AC 2S")), "2♠ A♣");
    });

    test("empty list -> empty string", () {
      expect(sortedCardString(<PlayingCard>[]), "");
    });
  });

  group("parseCard", () {
    final hand = c("AS 2S AH 2D TS");

    test("accepts ASCII forms in the hand", () {
      expect(parseCard("as", hand), PlayingCard(Rank.ace, Suit.spades));
      expect(parseCard("2S", hand), PlayingCard(Rank.two, Suit.spades));
      expect(parseCard("TS", hand), PlayingCard(Rank.ten, Suit.spades));
      expect(parseCard("10S", hand), PlayingCard(Rank.ten, Suit.spades));
    });

    test("accepts Unicode symbol suit forms in the hand", () {
      expect(parseCard("2♠", hand), PlayingCard(Rank.two, Suit.spades));
      expect(parseCard("A♠", hand), PlayingCard(Rank.ace, Suit.spades));
      expect(parseCard("T♠", hand), PlayingCard(Rank.ten, Suit.spades));
    });

    test("trims and uppercases input", () {
      expect(parseCard("  as  ", hand), PlayingCard(Rank.ace, Suit.spades));
      expect(parseCard("\taS\n", hand), PlayingCard(Rank.ace, Suit.spades));
    });

    test("rejects empty / malformed / unknown tokens", () {
      expect(parseCard("", hand), isNull);
      expect(parseCard("   ", hand), isNull);
      expect(parseCard("A", hand), isNull);
      expect(parseCard("QQ", hand), isNull);
      expect(parseCard("13S", hand), isNull);
    });

    test("rejects a well-formed card that is not in the supplied hand", () {
      expect(parseCard("KS", hand), isNull); // parseable but not in hand
      expect(parseCard("2H", hand), isNull); // parseable but not in hand
      expect(parseCard("Q♠", hand), isNull);
    });
  });

  group("adjustedScoreForComparison vs pointsTaken", () {
    test("HeartsRuleSet defaults + pointsForCard", () {
      final rules = HeartsRuleSet();
      expect(rules.numPlayers, 4);
      expect(rules.moonShooting, MoonShooting.opponentsPlus26);
      expect(pointsForCard(PlayingCard(Rank.five, Suit.hearts), rules), 1);
      expect(pointsForCard(queenOfSpades, rules), 13);
      expect(pointsForCard(PlayingCard(Rank.five, Suit.clubs), rules), 0);
    });

    test("no moon shooter: normal points for that player", () {
      final round = roundWith(HeartsRuleSet(), [Trick(0, c("2H 3H 4H 5H"), 2)]);
      // Four hearts won by player 2 -> 4 points (the task prose said 1; the
      // trick actually holds four hearts, so the honest value is 4).
      expect(round.pointsTaken()[2], 4);
      expect(adjustedScoreForComparison(round, 2), 4);
      // Players who took nothing stay at 0, and the shooter path is not taken.
      expect(round.pointsTaken()[0], 0);
    });

    test("player 0 shot the moon -> -26", () {
      final round = roundWith(HeartsRuleSet(), [
        Trick(0, c("QS AH KH QH"), 0),
        Trick(0, c("JH TH 9H 8H"), 0),
        Trick(0, c("7H 6H 5H 4H"), 0),
        Trick(0, c("3H 2H 2C 3C"), 0),
      ]);
      expect(moonShooter(round.previousTricks), 0);
      // Raw 26 for player 0, then opponentsPlus26 adjusts to 0.
      expect(round.pointsTaken()[0], 0);
      expect(adjustedScoreForComparison(round, 0), -26);
    });

    test("opponent 1 shot the moon -> 13 for a non-shooter, 26 raw", () {
      final round = roundWith(HeartsRuleSet(), [
        Trick(0, c("QS AH KH QH"), 1),
        Trick(0, c("JH TH 9H 8H"), 1),
        Trick(0, c("7H 6H 5H 4H"), 1),
        Trick(0, c("3H 2H 2C 3C"), 1),
      ]);
      expect(moonShooter(round.previousTricks), 1);
      expect(round.pointsTaken()[0], 26);
      expect(adjustedScoreForComparison(round, 0), 13);
    });
  });
}
