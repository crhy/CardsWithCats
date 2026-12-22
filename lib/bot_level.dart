/// How well the cats play. On easier levels they sometimes make a random legal
/// play instead of their best one. Ruthless cats count every card, simulate the
/// rest of the round before each play and gang up on you. No level ever sees
/// hidden cards.
enum BotLevel {
  easy('Easy', 0.45),
  medium('Medium', 0.2),
  hard('Hard', 0.0),
  ruthless('Ruthless', 0.0);

  const BotLevel(this.label, this.mistakeChance);

  final String label;

  /// Probability that a turn is played at random among the legal choices.
  final double mistakeChance;

  static const defaultLevel = BotLevel.medium;

  static BotLevel fromName(String? name) =>
      BotLevel.values.asNameMap()[name] ?? defaultLevel;
}
