/// The daily challenge leaderboard: one score per device per day, kept for
/// a week.
library;

/// Days follow Indonesian time (WIB, UTC+7), like the app.
String dailyDate(DateTime now) {
  final d = now.toUtc().add(const Duration(hours: 7));
  String two(int x) => x.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

class DailyEntry {
  DailyEntry(this.name, this.score, this.at);

  final String name;

  /// 0 while the game is on (a game left unfinished stays at 0).
  int score;
  final int at;

  List<Object> toJson() => [name, score, at];

  static DailyEntry fromJson(List j) =>
      DailyEntry(j[0] as String, j[1] as int, j[2] as int);
}

class DailyBoard {
  /// Date → device id → entry.
  final Map<String, Map<String, DailyEntry>> days = {};

  static const maxScore = 5000;
  static const keepDays = 7;

  /// Today's one try for [device] begins. Error text, or null.
  String? start({
    required String date,
    required String device,
    required String name,
    required DateTime now,
  }) {
    final nick = name.trim();
    if (nick.isEmpty || nick.length > 16) {
      return 'Nickname is at most 16 characters';
    }
    if (device.length < 8 || device.length > 64) return 'Unknown device';
    final day = days.putIfAbsent(date, () => {});
    if (day.containsKey(device)) return 'You already played today';
    day[device] = DailyEntry(nick, 0, now.millisecondsSinceEpoch);
    return null;
  }

  /// The server finished [device]'s game of [date] with [score].
  void finish(String date, String device, int score) {
    days[date]?[device]?.score = score.clamp(0, maxScore);
  }

  /// The top of [date], best first (earlier wins ties), and [device]'s rank.
  Map<String, Object?> view(String date, String? device, {int top = 20}) {
    final entries = (days[date] ?? const {}).entries.toList()
      ..sort((a, b) {
        final c = b.value.score.compareTo(a.value.score);
        return c != 0 ? c : a.value.at.compareTo(b.value.at);
      });
    final rank = entries.indexWhere((e) => e.key == device);
    return {
      't': 'daily',
      'date': date,
      'players': entries.length,
      'top': [
        for (final e in entries.take(top))
          {'name': e.value.name, 'score': e.value.score},
      ],
      'rank': rank < 0 ? null : rank + 1,
      'score': rank < 0 ? null : entries[rank].value.score,
    };
  }

  /// Forgets days older than a week.
  void prune(DateTime now) {
    final keep = {
      for (var i = 0; i < keepDays; i++)
        dailyDate(now.subtract(Duration(days: i))),
    };
    days.removeWhere((d, _) => !keep.contains(d));
  }

  Map<String, Object?> toJson() => {
    for (final d in days.entries)
      d.key: {for (final e in d.value.entries) e.key: e.value.toJson()},
  };

  void load(Map<String, dynamic> j) {
    for (final d in j.entries) {
      days[d.key] = {
        for (final e in (d.value as Map<String, dynamic>).entries)
          e.key: DailyEntry.fromJson(e.value as List),
      };
    }
  }
}
