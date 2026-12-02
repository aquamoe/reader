class ListeningEnhancementPreference {
  const ListeningEnhancementPreference({
    this.enabled = false,
    this.gainDb = 0,
  });

  final bool enabled;
  final int gainDb;

  factory ListeningEnhancementPreference.fromJson(Map<dynamic, dynamic> json) =>
      ListeningEnhancementPreference(
        enabled: json['enabled'] == true,
        gainDb: json['gainDb'] is int ? json['gainDb'] as int : 0,
      );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'gainDb': gainDb,
  };
}

class ListeningEnhancement {
  ListeningEnhancementPreference _preference =
      const ListeningEnhancementPreference();

  ListeningEnhancementPreference get preference => _preference;

  Future<void> configure(
    ListeningEnhancementPreference value, {
    int? audioSessionId,
  }) async {
    _preference = value;
  }

  Future<void> setPreference(ListeningEnhancementPreference value) async {
    _preference = value;
  }

  Future<void> dispose() async {}
}
