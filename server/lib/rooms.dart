import 'dart:async';
import 'dart:math';

import 'package:last_card_core/cards.dart';
import 'package:last_card_core/exact_score.dart';
import 'package:last_card_core/game.dart';
import 'package:last_card_core/hold_card.dart';
import 'package:last_card_core/i18n.dart';
import 'package:last_card_core/modes.dart';
import 'package:last_card_core/party_tables.dart';
import 'package:last_card_core/protocol.dart';
import 'package:last_card_core/rules.dart';
import 'package:last_card_core/shed_table.dart';
import 'package:last_card_core/snapshot.dart';
import 'package:last_card_core/table.dart';

import 'daily.dart';

/// One open connection; [send] delivers a JSON message.
abstract class Connection {
  void send(Map<String, Object?> message);
  void close();
}

/// Settings that tests shrink to run matches in milliseconds.
class ServerConfig {
  const ServerConfig({
    this.pace = 1.0,
    this.idleMs = 25000,
    this.introMs = 8400,
    this.emptyRoomTtl = const Duration(minutes: 30),
    this.quickWait = const Duration(seconds: 20),
  });

  final double pace;

  /// A person who does nothing this long on their turn is played for.
  final int idleMs;
  final int introMs;
  final Duration emptyRoomTtl;

  /// Quick Match: how long to wait for more people before bots fill in.
  final Duration quickWait;
}

/// Seats at a Quick Match table (people first, bots fill the rest).
const quickSize = 4;

const maxMembers = 6;

/// Screens watching a room (a TV in the living room), at most this many.
const maxSpectators = 4;

/// Reactions are picked from a fixed list in the app (emoji and phrases).
const reactionCount = 12;
const reactionGap = Duration(milliseconds: 1000);
const _codeChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const _botNames = ['Kira', 'Bimo', 'Sari', 'Dodo', 'Rara'];
const _adjectives = [
  'Brave',
  'Lucky',
  'Sneaky',
  'Swift',
  'Jolly',
  'Mighty',
  'Clever',
  'Wild',
  'Sunny',
  'Cosmic',
  'Fuzzy',
  'Spicy',
  'Rapid',
  'Chill',
  'Bold',
  'Witty',
];
const _animals = [
  'Otter',
  'Panda',
  'Tiger',
  'Koala',
  'Falcon',
  'Gecko',
  'Lynx',
  'Badger',
  'Orca',
  'Rhino',
  'Kitten',
  'Llama',
  'Moose',
  'Cobra',
  'Bison',
  'Hippo',
];

/// Points per finishing place in every match.
int pointsForPlace(int place) => switch (place) {
  1 => 10,
  2 => 6,
  3 => 3,
  _ => 1,
};

/// Something the player cannot do, as an English [key] with `{name}`
/// placeholders and their [args].
class Problem {
  const Problem(this.key, [this.args = const {}]);

  final String key;
  final Map<String, Object?> args;

  String get text => args.entries.fold(
    key,
    (s, e) => s.replaceAll('{${e.key}}', '${e.value}'),
  );

  Map<String, Object?> toJson() => {
    'msg': text,
    if (key != text) 'key': key,
    if (args.isNotEmpty) 'args': args,
  };
}

class Member {
  Member(this.id, this.token, this.name, this.color);

  final String id;
  final String token;
  String name;

  /// Avatar color index, kept for as long as the member stays in the room.
  final int color;

  /// When this member last sent a reaction (rate limit).
  DateTime? lastReaction;
  Connection? connection;
  int points = 0;

  /// Sits out the matches and watches them instead.
  bool watchOnly = false;
  bool get online => connection != null;

  Map<String, Object?> toJson() => {
    'id': id,
    'token': token,
    'name': name,
    'color': color,
    'points': points,
    'watchOnly': watchOnly,
  };

  static Member fromJson(Map<String, dynamic> j) =>
      Member(
          j['id'] as String,
          j['token'] as String,
          j['name'] as String,
          j['color'] as int,
        )
        ..points = j['points'] as int
        ..watchOnly = j['watchOnly'] as bool? ?? false;
}

class Setup {
  String modeId = 'classic';
  int bots = 0;
  Difficulty difficulty = Difficulty.normal;
  int target = 0;
  HoldGuess guess = HoldGuess.number;
  RuleSet custom = const RuleSet();

  GameMode get mode => gameModes.firstWhere(
    (m) => m.id == modeId,
    orElse: () => gameModes.first,
  );
  RuleSet get rules => mode.isCustom ? custom : mode.rules;

  Map<String, Object?> toJson() => {
    'mode': modeId,
    'bots': bots,
    'difficulty': difficulty.index,
    'target': target,
    'guess': guess.index,
    'custom': rulesToJson(custom),
  };

  void restore(Map<String, dynamic> j) {
    modeId = j['mode'] as String;
    bots = j['bots'] as int;
    difficulty = Difficulty.values[j['difficulty'] as int];
    target = j['target'] as int;
    guess = HoldGuess.values[j['guess'] as int];
    custom = rulesFromJson(j['custom'] as Map<String, dynamic>);
  }
}

/// A running match: who sits where and the table that runs it.
class Match {
  Match(this.id, this.mode, this.seats, this.table);

  final int id;
  final GameMode mode;

  /// Member id per seat; null for bots.
  final List<String?> seats;
  final TableRuntime table;
  final List<String> names = [];

  /// Avatar color index per seat.
  final List<int> colors = [];
  bool recorded = false;

  int? seatOf(String memberId) {
    final i = seats.indexOf(memberId);
    return i < 0 ? null : i;
  }
}

class MatchRecord {
  MatchRecord(this.mode, this.ranks);

  static MatchRecord fromJson(Map<String, dynamic> j) =>
      MatchRecord(j['mode'] as String, [
        for (final r in j['ranks'] as List)
          (
            name: r['name'] as String,
            place: r['place'] as int,
            points: r['points'] as int,
            bot: r['bot'] as bool,
          ),
      ]);

  final String mode;
  final List<({String name, int place, int points, bool bot})> ranks;

  Map<String, Object?> toJson() => {
    'mode': mode,
    'ranks': [
      for (final r in ranks)
        {'name': r.name, 'place': r.place, 'points': r.points, 'bot': r.bot},
    ],
  };
}

class Room {
  Room(this.id, this.password, this.config, this.rng);

  final String id;
  final String password;
  final ServerConfig config;
  final Random rng;
  final List<Member> members = [];
  final Setup setup = Setup();
  final List<MatchRecord> history = [];
  String? hostId;
  Match? match;
  int _matchSerial = 0;
  bool finished = false;
  DateTime lastActive = DateTime.now();

  /// The mode of a match the server dropped while restarting, until the
  /// next match starts.
  String? interrupted;

  /// Quick Match room still gathering players; starts at [quickAt].
  DateTime? quickAt;

  /// The daily challenge of [dailyDevice] on [dailyDate]: one game, played
  /// and scored here so nobody can send a made-up score.
  String? dailyDate;
  String? dailyDevice;
  void Function(Room room, int score)? onDaily;
  Timer? quickTimer;

  /// Everything needed to bring the room back after a restart, a running
  /// match included (it carries on where it was).
  Map<String, Object?> toJson() {
    final m = match;
    return {
      'id': id,
      'pass': password,
      'host': hostId,
      'members': [for (final x in members) x.toJson()],
      'setup': setup.toJson(),
      'history': [for (final h in history) h.toJson()],
      'serial': _matchSerial,
      'finished': finished,
      'interrupted': interrupted,
      'dailyDate': dailyDate,
      'dailyDevice': dailyDevice,
      'match': m == null || m.table.isOver
          ? null
          : {
              'id': m.id,
              'mode': m.mode.id,
              'seats': m.seats,
              'names': m.names,
              'colors': m.colors,
              'difficulty': switch (m.table) {
                final ShedTable t => t.difficulty.index,
                final ExactScoreTable t => t.difficulty.index,
                final HoldCardTable t => t.difficulty.index,
                _ => Difficulty.normal.index,
              },
              'table': saveTable(m.table),
            },
    };
  }

  /// Carries on a match saved by [toJson].
  void _resumeMatch(Map<String, dynamic> j) {
    final mode = gameModes.firstWhere((x) => x.id == j['mode']);
    final table = loadTable(
      j['table'] as Map<String, dynamic>,
      difficulty: Difficulty.values[j['difficulty'] as int],
      pace: config.pace,
      idleMs: config.idleMs,
      introMs: config.introMs,
      rng: rng,
    );
    final m =
        Match(j['id'] as int, mode, [
            for (final s in j['seats'] as List) s as String?,
          ], table)
          ..names.addAll([for (final n in j['names'] as List) n as String])
          ..colors.addAll([for (final c in j['colors'] as List) c as int]);
    match = m;
    table.onChange = () => _onMatchChange(m);
    resumeTable(table);
  }

  static Room fromJson(
    Map<String, dynamic> j,
    ServerConfig config,
    Random rng,
  ) {
    final r = Room(j['id'] as String, j['pass'] as String, config, rng)
      ..hostId = j['host'] as String?
      .._matchSerial = j['serial'] as int
      ..finished = j['finished'] as bool
      ..interrupted = j['interrupted'] as String?
      ..dailyDate = j['dailyDate'] as String?
      ..dailyDevice = j['dailyDevice'] as String?;
    r.members.addAll([
      for (final x in j['members'] as List)
        Member.fromJson(x as Map<String, dynamic>),
    ]);
    r.setup.restore(j['setup'] as Map<String, dynamic>);
    r.history.addAll([
      for (final h in j['history'] as List)
        MatchRecord.fromJson(h as Map<String, dynamic>),
    ]);
    final m = j['match'] as Map<String, dynamic>?;
    if (m != null) {
      try {
        r._resumeMatch(m);
      } catch (_) {
        // A save this version cannot read: say so in the lobby instead.
        r.match?.table.dispose();
        r.match = null;
        r.interrupted = gameModes
            .firstWhere((x) => x.id == m['mode'], orElse: () => gameModes.first)
            .name;
      }
    }
    return r;
  }

  Member? member(String id) {
    for (final m in members) {
      if (m.id == id) return m;
    }
    return null;
  }

  bool get anyoneOnline => members.any((m) => m.online);

  /// Connections watching without playing.
  final Set<Connection> spectators = {};

  String randomName() {
    for (var i = 0; i < 200; i++) {
      final name =
          '${_adjectives[rng.nextInt(_adjectives.length)]} '
          '${_animals[rng.nextInt(_animals.length)]}';
      if (!members.any((m) => m.name == name)) return name;
    }
    return 'Player ${members.length + 1}';
  }

  /// What is wrong with [name] for [who], or null if it can be used.
  Problem? checkName(String name, Member who) {
    if (name.isEmpty) return const Problem('Nickname cannot be empty');
    if (name.length > 16) {
      return const Problem('Nickname is at most 16 characters');
    }
    if (members.any((m) => m != who && m.name == name)) {
      return Problem('"{name}" is already taken in this room', {'name': name});
    }
    return null;
  }

  // -------------------------------------------------------------- views

  /// The room for [you]; null for a spectator.
  Map<String, Object?> view(Member? you) {
    final m = match;
    return {
      't': 'room',
      'id': id,
      'pass': password,
      'you': you?.id,
      'spectator': you == null,
      'watching': spectators.length,
      'host': hostId,
      'members': [
        for (final x in members)
          {
            'id': x.id,
            'name': x.name,
            'online': x.online,
            'color': x.color,
            'points': x.points,
            'watchOnly': x.watchOnly,
            'playing': m != null && !m.table.isOver && m.seatOf(x.id) != null,
          },
      ],
      'setup': setup.toJson(),
      'playing': m != null && !m.table.isOver,
      'matchId': m?.id,
      'matchMode': m?.mode.id,
      'finished': finished,
      'interrupted': interrupted,
      'daily': dailyDate != null,
      'quickInMs': quickAt == null
          ? null
          : max(0, quickAt!.difference(DateTime.now()).inMilliseconds),
      'history': [for (final h in history) h.toJson()],
    };
  }

  void broadcastRoom() {
    for (final x in members) {
      x.connection?.send(view(x));
    }
    final watching = view(null);
    for (final c in spectators) {
      c.send(watching);
    }
  }

  /// Sends to everyone watching.
  void toSpectators(Map<String, Object?> msg) {
    for (final c in spectators) {
      c.send(msg);
    }
  }

  /// The match as seen from [seat]; a [spectator] sees no hand at all and
  /// only the notes meant for everyone.
  Map<String, Object?> matchView(Match m, int seat, {bool spectator = false}) {
    final s = Seats(seat, m.seats.length);
    final t = m.table;
    final notes = [
      for (final n in t.notes)
        if (!spectator || n.forSeat == null) n.toJson(s.toLocal),
    ];
    final base = <String, Object?>{
      't': 'match',
      'id': m.id,
      'mode': m.mode.id,
      'over': t.isOver,
      'notes': notes,
      'colors': [for (var i = 0; i < s.count; i++) m.colors[s.toReal(i)]],
      // Who sits where (null for bots), to place reactions.
      'members': [for (var i = 0; i < s.count; i++) m.seats[s.toReal(i)]],
    };
    switch (t) {
      case ShedTable():
        final deadline = t.turnDeadline;
        return {
          ...base,
          'kind': 'shed',
          'view': gameView(t.game, seat, spectator: spectator),
          'opening': t.opening,
          'thinking': s.toLocalOrNull(t.thinkingSeat),
          'clockMs': deadline == null
              ? null
              : max(0, deadline.difference(DateTime.now()).inMilliseconds),
        };
      case ExactScoreTable():
        return {
          ...base,
          'kind': 'exact',
          'view': exactView(t.game, seat),
          'stage': t.stage?.index,
          'turnId': t.turnId,
          'fillFrom': {
            for (final e in t.fillFrom.entries) '${s.toLocal(e.key)}': e.value,
          },
          'last': t.last == null ? null : cardToJson(t.last!),
        };
      case HoldCardTable():
        return {
          ...base,
          'kind': 'hold',
          'view': holdView(t.game, seat),
          'playId': t.playId,
        };
      default:
        throw StateError('Unknown table');
    }
  }

  void broadcastMatch() {
    final m = match;
    if (m == null) return;
    for (var seat = 0; seat < m.seats.length; seat++) {
      final id = m.seats[seat];
      if (id == null) continue;
      member(id)?.connection?.send(matchView(m, seat));
    }
    // Spectators, and members without a seat (watching, late or gone out),
    // see the table without any hand.
    final outside = [
      for (final x in members)
        if (x.connection != null && m.seatOf(x.id) == null) x.connection!,
    ];
    if (spectators.isNotEmpty || outside.isNotEmpty) {
      final view = matchView(m, 0, spectator: true);
      toSpectators(view);
      for (final c in outside) {
        c.send(view);
      }
    }
  }

  // ------------------------------------------------------------ matches

  /// Starts a match with everyone in the room plus the configured bots.
  /// Returns what prevents it, or null on success.
  Problem? start() {
    if (match != null && !match!.table.isOver) {
      return const Problem('A match is running');
    }
    final mode = setup.mode;
    final people = [
      for (final m in members)
        if (m.online && !m.watchOnly) m,
    ];
    final total = people.length + setup.bots;
    final rules = setup.rules;
    final min = rules.teams
        ? 4
        : (rules.format == MatchFormat.elimination ? 3 : 2);
    final maxPlayers = rules.teams ? 4 : 6;
    if (total < min) {
      return Problem(
        '{mode} needs at least {n} players: add bots or invite friends',
        {'mode': mode.name, 'n': min},
      );
    }
    if (total > maxPlayers) {
      return Problem('{mode} allows at most {n} players: remove bots', {
        'mode': mode.name,
        'n': maxPlayers,
      });
    }
    // People keep their lobby color; bots take the free ones.
    final free = [
      for (var i = 0; i < maxMembers; i++)
        if (!people.any((p) => p.color == i)) i,
    ];
    final sitters = <({String? id, String name, int color})>[
      for (final p in people) (id: p.id, name: p.name, color: p.color),
      for (var i = 0; i < setup.bots; i++)
        (id: null, name: '${_botNames[i]} (bot)', color: free[i % free.length]),
    ];
    // A fresh seating every match; the daily deal keeps its fixed seats so
    // it is the same for everyone.
    if (dailyDate == null) sitters.shuffle(rng);
    final seats = [for (final x in sitters) x.id];
    final names = [for (final x in sitters) x.name];
    final colors = [for (final x in sitters) x.color];
    final humans = {
      for (var i = 0; i < seats.length; i++)
        if (seats[i] != null) i,
    };
    final TableRuntime table;
    switch (mode.kind) {
      case GameKind.shedding:
        table = ShedTable(
          game: Game(
            rules: rules,
            players: [for (var i = 0; i < total; i++) Player(i, names[i])],
            rng: rng,
          ),
          humans: humans,
          difficulty: setup.difficulty,
          pace: config.pace,
          idleMs: config.idleMs,
          introMs: config.introMs,
          rng: rng,
        );
      case GameKind.exactScore:
        table = ExactScoreTable(
          game: ExactScoreGame(
            players: [for (var i = 0; i < total; i++) ScorePlayer(i, names[i])],
            target: setup.target == 0 ? 20 + rng.nextInt(7) * 5 : setup.target,
            rng: rng,
          ),
          humans: humans,
          difficulty: setup.difficulty,
          pace: config.pace,
          idleMs: config.idleMs,
          rng: rng,
        );
      case GameKind.holdCard:
        table = HoldCardTable(
          game: HoldCardGame(
            players: [for (var i = 0; i < total; i++) HoldPlayer(i, names[i])],
            guess: setup.guess,
            rng: rng,
          ),
          humans: humans,
          difficulty: setup.difficulty,
          pace: config.pace,
          idleMs: config.idleMs,
          rng: rng,
        );
    }
    final m = Match(++_matchSerial, mode, seats, table)
      ..names.addAll(names)
      ..colors.addAll(colors);
    match = m;
    finished = false;
    interrupted = null;
    table.onChange = () => _onMatchChange(m);
    table.start();
    broadcastRoom();
    return null;
  }

  void _onMatchChange(Match m) {
    if (match != m) return;
    lastActive = DateTime.now();
    broadcastMatch();
    if (m.table.isOver && !m.recorded) {
      m.recorded = true;
      _record(m);
      if (dailyDate != null) onDaily?.call(this, _dailyScore(m));
      broadcastRoom();
    }
  }

  /// The points left in the opponents' hands when the player won, else 0.
  int _dailyScore(Match m) {
    final t = m.table;
    if (t is! ShedTable) return 0;
    final seat = m.seats.indexWhere((id) => id != null);
    final round = t.game.lastRound;
    return round != null && round.winner == seat ? round.points : 0;
  }

  void _record(Match m) {
    final ranks = <({String name, int place, int points, bool bot})>[];
    var place = 1;
    for (final group in m.table.standings()) {
      for (final seat in group) {
        final points = pointsForPlace(place);
        final id = m.seats[seat];
        ranks.add((
          name: m.names[seat],
          place: place,
          points: points,
          bot: id == null,
        ));
        if (id != null) member(id)?.points += points;
      }
      place += group.length;
    }
    history.add(MatchRecord(m.mode.name, ranks));
  }

  /// Routes a move from [who] to the running match.
  bool act(Member who, Map<String, dynamic> msg) {
    final m = match;
    if (m == null || m.table.isOver) return false;
    final seat = m.seatOf(who.id);
    if (seat == null) return false;
    final s = Seats(seat, m.seats.length);
    int real(Object? local) => s.toReal(local as int);
    final a = msg['a'];
    final t = m.table;
    switch (t) {
      case ShedTable():
        return switch (a) {
          'play' => t.play(
            seat,
            msg['card'] as int,
            color: msg['color'] == null
                ? null
                : CardColor.values[msg['color'] as int],
            swapWith: msg['swap'] == null ? null : real(msg['swap']),
            extra: [for (final x in (msg['extra'] as List? ?? [])) x as int],
          ),
          'draw' => t.draw(seat),
          'pass' => t.pass(seat),
          'challenge' => t.challenge(seat),
          'last' => t.callLast(seat),
          'catch' => t.catchPlayer(seat, real(msg['target'])),
          _ => false,
        };
      case ExactScoreTable():
        return switch (a) {
          'draw' => t.draw(seat),
          'wild' => t.chooseWild(seat, msg['value'] as int),
          'victim' => t.chooseVictim(seat, real(msg['target'])),
          _ => false,
        };
      case HoldCardTable():
        return switch (a) {
          'place' => t.place(
            seat,
            msg['number'] != null
                ? HoldCall.number(msg['number'] as int)
                : HoldCall.color(CardColor.values[msg['color'] as int]),
            msg['index'] as int,
          ),
          'press' => t.press(seat),
          _ => false,
        };
      default:
        return false;
    }
  }

  /// A member left for good: hand their seat to a bot and drop them.
  /// [who] leaves the running match: a bot plays their seat to the end and
  /// they score nothing for it. Returns false when they were not playing.
  bool forfeit(Member who) {
    final m = match;
    final seat = m?.seatOf(who.id);
    if (m == null || seat == null || m.table.isOver) return false;
    m.seats[seat] = null;
    m.table.humans.remove(seat);
    m.table.say(Msg('leftMatch', p: [seat]), sound: 'nope');
    m.table.resume();
    broadcastMatch();
    broadcastRoom();
    return true;
  }

  /// The host stops the running match for everyone; it is not scored.
  bool abort() {
    final m = match;
    if (m == null || m.table.isOver) return false;
    m.table.dispose();
    match = null;
    for (final x in members) {
      x.connection?.send({'t': 'error', 'msg': 'The host stopped the match'});
    }
    broadcastRoom();
    return true;
  }

  void remove(Member who) {
    forfeit(who);
    members.remove(who);
    if (hostId == who.id) {
      hostId = members.isEmpty ? null : members.first.id;
    }
    broadcastRoom();
  }

  void dispose() {
    toSpectators({'t': 'error', 'msg': 'The room was closed', 'fatal': true});
    spectators.clear();
    quickTimer?.cancel();
    match?.table.dispose();
  }
}

/// All rooms on this server and the message handling for connections.
class Lobby {
  Lobby({this.config = const ServerConfig(), Random? rng})
    : rng = rng ?? Random.secure() {
    _sweeper = Timer.periodic(const Duration(minutes: 1), (_) => sweep());
  }

  final ServerConfig config;
  final Random rng;
  final Map<String, Room> rooms = {};
  late final Timer _sweeper;

  String _code(int length, String chars) =>
      List.generate(length, (_) => chars[rng.nextInt(chars.length)]).join();

  /// Drops rooms nobody has been connected to for a while.
  void sweep() {
    final now = DateTime.now();
    daily.prune(now);
    rooms.removeWhere((_, r) {
      final stale =
          !r.anyoneOnline && now.difference(r.lastActive) > config.emptyRoomTtl;
      if (stale) r.dispose();
      return stale;
    });
  }

  /// Daily challenge scores.
  final daily = DailyBoard();

  void _dailyDone(Room r, int score) =>
      daily.finish(r.dailyDate!, r.dailyDevice!, score);

  /// Quick Match rooms gathering players, by mode id.
  final Map<String, Room> quick = {};

  /// Starts a Quick Match with the people there and bots in empty seats.
  void launchQuick(Room r) {
    if (r.quickAt == null) return;
    r.quickTimer?.cancel();
    r.quickAt = null;
    quick.removeWhere((_, q) => q == r);
    final people = r.members.where((m) => m.online && !m.watchOnly).length;
    if (people == 0) return;
    r.setup.bots = max(0, quickSize - people);
    final problem = r.start();
    if (problem != null) r.broadcastRoom();
  }

  /// All rooms, for saving across restarts.
  Map<String, Object?> snapshot() => {
    'version': 1,
    // A Quick Match still waiting for players is not worth bringing back.
    'rooms': [
      for (final r in rooms.values)
        if (r.quickAt == null) r.toJson(),
    ],
    'daily': daily.toJson(),
  };

  /// Brings back rooms from [snapshot]; returns how many. Members reconnect
  /// with their saved tokens.
  int restore(Map<String, dynamic> snapshot) {
    if (snapshot['version'] != 1) return 0;
    try {
      daily
        ..load((snapshot['daily'] as Map<String, dynamic>?) ?? const {})
        ..prune(DateTime.now());
    } catch (_) {
      // A leaderboard that cannot be read starts empty.
    }
    var count = 0;
    for (final j in snapshot['rooms'] as List) {
      try {
        final r = Room.fromJson(j as Map<String, dynamic>, config, rng)
          ..onDaily = _dailyDone;
        rooms[r.id] = r;
        count++;
      } catch (_) {
        // A room that cannot be read is dropped; the rest still load.
      }
    }
    return count;
  }

  void close() {
    _sweeper.cancel();
    for (final r in rooms.values) {
      r.dispose();
    }
    rooms.clear();
  }

  /// A new connection: returns the handler for its messages and its close.
  ({void Function(Map<String, dynamic>) onMessage, void Function() onClose})
  connect(Connection c) {
    Room? room;
    Member? me;

    /// The room this connection watches as a spectator.
    Room? watching;

    void unwatch() {
      final w = watching;
      if (w == null) return;
      watching = null;
      w.spectators.remove(c);
      w.broadcastRoom();
    }

    // The English text plus its template and values, so each app can show
    // it in its own language.
    void error(String text, [Map<String, Object?> args = const {}]) =>
        c.send({...Problem(text, args).toJson(), 't': 'error'});

    void attach(Room r, Member m) {
      // A newer connection for the same member replaces the old one.
      final old = m.connection;
      if (old != null && old != c) {
        old.send({'t': 'error', 'msg': 'Opened in another tab', 'fatal': true});
        old.close();
      }
      m.connection = c;
      room = r;
      me = m;
      r.lastActive = DateTime.now();
      c.send({
        't': 'welcome',
        'room': r.id,
        'pass': r.password,
        'token': m.token,
        'daily': r.dailyDate != null,
      });
      r.broadcastRoom();
      final match = r.match;
      final seat = match?.seatOf(m.id);
      if (match != null && !match.table.isOver) {
        c.send(
          seat != null
              ? r.matchView(match, seat)
              : r.matchView(match, 0, spectator: true),
        );
      } else if (match != null && seat != null) {
        c.send(r.matchView(match, seat));
      }
    }

    Member newMember(Room r) => Member(
      _code(10, _codeChars),
      _code(24, _codeChars),
      r.randomName(),
      // The first color nobody in the room is using.
      List.generate(maxMembers, (i) => i).firstWhere(
        (i) => !r.members.any((x) => x.color == i),
        orElse: () => r.members.length % maxMembers,
      ),
    );

    void onMessage(Map<String, dynamic> msg) {
      final r = room;
      final m = me;
      // A spectator only watches.
      if (watching != null && msg['t'] != 'ping' && msg['t'] != 'leave') {
        return error('Spectators cannot play');
      }
      switch (msg['t']) {
        case 'ping':
          c.send({'t': 'pong'});
        case 'watch':
          final target = rooms['${msg['room'] ?? ''}'.toUpperCase().trim()];
          if (target == null ||
              target.password != '${msg['pass'] ?? ''}'.trim()) {
            return error('Wrong room ID or password');
          }
          if (r != null) return error('Leave your room first');
          if (target.spectators.length >= maxSpectators) {
            return error('This room already has {n} spectators', {
              'n': maxSpectators,
            });
          }
          watching = target;
          target.spectators.add(c);
          c.send({
            't': 'welcome',
            'room': target.id,
            'pass': target.password,
            'spectator': true,
          });
          target.broadcastRoom();
          final match = target.match;
          if (match != null) {
            c.send(target.matchView(match, 0, spectator: true));
          }
        case 'daily_get':
          final date = msg['date'] as String? ?? dailyDate(DateTime.now());
          c.send(daily.view(date, msg['device'] as String?));
        case 'daily_start':
          final now = DateTime.now();
          final date = dailyDate(now);
          final device = '${msg['device'] ?? ''}';
          final name = '${msg['name'] ?? ''}'.trim();
          final problem = daily.start(
            date: date,
            device: device,
            name: name,
            now: now,
          );
          if (problem != null) return error(problem);
          String id;
          do {
            id = _code(6, _codeChars);
          } while (rooms.containsKey(id));
          // Seeded by the day: the same deal for everyone.
          final seed = int.parse(date.replaceAll('-', ''));
          final r = Room(id, _code(4, '0123456789'), config, Random(seed))
            ..dailyDate = date
            ..dailyDevice = device
            ..onDaily = _dailyDone;
          rooms[id] = r;
          final player = newMember(r)..name = name;
          r.members.add(player);
          r.hostId = player.id;
          attach(r, player);
          r.setup
            ..modeId = 'classic'
            ..bots = 3
            ..difficulty = Difficulty.normal;
          r.start();
        case 'create':
          String id;
          do {
            id = _code(6, _codeChars);
          } while (rooms.containsKey(id));
          final created = Room(id, _code(4, '0123456789'), config, rng);
          rooms[id] = created;
          final host = newMember(created);
          created.members.add(host);
          created.hostId = host.id;
          attach(created, host);
        case 'quick':
          // Any mode but Custom; one gathering table per mode.
          final mode = gameModes
              .where((x) => x.id == msg['mode'] && !x.isCustom)
              .firstOrNull;
          final modeId = mode?.id ?? 'classic';
          var q = quick[modeId];
          if (q == null || !rooms.containsKey(q.id) || q.quickAt == null) {
            String id;
            do {
              id = _code(6, _codeChars);
            } while (rooms.containsKey(id));
            q = Room(id, _code(4, '0123456789'), config, rng)
              ..quickAt = DateTime.now().add(config.quickWait);
            q.setup.modeId = modeId;
            final room = q;
            q.quickTimer = Timer(config.quickWait, () => launchQuick(room));
            rooms[id] = q;
            quick[modeId] = q;
          }
          final joined = newMember(q);
          q.members.add(joined);
          q.hostId ??= joined.id;
          attach(q, joined);
          if (q.members.where((m) => m.online).length >= quickSize) {
            launchQuick(q);
          }
        case 'join':
          final target = rooms['${msg['room'] ?? ''}'.toUpperCase().trim()];
          if (target == null ||
              target.password != '${msg['pass'] ?? ''}'.trim()) {
            return error('Wrong room ID or password');
          }
          final token = msg['token'] as String?;
          final back = token == null
              ? null
              : target.members.where((x) => x.token == token).firstOrNull;
          if (back != null) return attach(target, back);
          if (target.members.length >= maxMembers) {
            return error('This room is full ({n} players)', {'n': maxMembers});
          }
          final joined = newMember(target);
          target.members.add(joined);
          target.hostId ??= joined.id;
          attach(target, joined);
        case 'leave' when watching != null:
          unwatch();
          c.send({'t': 'left'});
        case 'leave':
          if (r == null || m == null) return;
          r.remove(m);
          m.connection = null;
          room = null;
          me = null;
          if (r.members.isEmpty) {
            r.dispose();
            rooms.remove(r.id);
          }
          c.send({'t': 'left'});
        default:
          if (r == null || m == null) return error('Join a room first');
          r.lastActive = DateTime.now();
          _inRoom(r, m, msg, error);
      }
    }

    void onClose() {
      unwatch();
      final r = room;
      final m = me;
      if (r == null || m == null || m.connection != c) return;
      m.connection = null;
      r.lastActive = DateTime.now();
      r.broadcastRoom();
    }

    return (onMessage: onMessage, onClose: onClose);
  }

  void _inRoom(
    Room r,
    Member m,
    Map<String, dynamic> msg,
    void Function(String, [Map<String, Object?>]) error,
  ) {
    final host = r.hostId == m.id;
    switch (msg['t']) {
      case 'nick':
        final name = '${msg['name'] ?? ''}'.trim();
        final problem = r.checkName(name, m);
        if (problem != null) return error(problem.key, problem.args);
        m.name = name;
        r.broadcastRoom();
      case 'setup' when r.dailyDate != null:
      case 'start' when r.dailyDate != null:
        error('The daily challenge is one game');
      case 'setup':
        if (!host) return error('Only the host can change the game');
        if (r.match != null && !r.match!.table.isOver) {
          return error('Wait for the match to end');
        }
        final s = r.setup;
        final mode = msg['mode'] as String?;
        if (mode != null && gameModes.any((x) => x.id == mode)) s.modeId = mode;
        final bots = msg['bots'] as int?;
        if (bots != null) s.bots = bots.clamp(0, 5);
        final d = msg['difficulty'] as int?;
        if (d != null && d >= 0 && d < Difficulty.values.length) {
          s.difficulty = Difficulty.values[d];
        }
        final target = msg['target'] as int?;
        if (target != null && [0, 20, 30, 40, 50].contains(target)) {
          s.target = target;
        }
        final guess = msg['guess'] as int?;
        if (guess != null && guess >= 0 && guess < HoldGuess.values.length) {
          s.guess = HoldGuess.values[guess];
        }
        final custom = msg['custom'] as Map<String, dynamic>?;
        if (custom != null) {
          RuleSet? rules;
          try {
            rules = rulesFromJson(custom);
          } catch (_) {}
          // Only the choices the rule editor offers.
          if (rules == null ||
              ![250, 500, 1000].contains(rules.targetScore) ||
              ![null, 8].contains(rules.turnSeconds) ||
              ![null, 25].contains(rules.handLimit) ||
              (rules.teams && rules.format == MatchFormat.elimination)) {
            return error('Invalid custom rules');
          }
          s.custom = rules;
        }
        r.broadcastRoom();
      case 'start':
        if (!host) return error('Only the host can start');
        // Quick Match: the host does not want to wait any longer.
        if (r.quickAt != null) return launchQuick(r);
        final problem = r.start();
        if (problem != null) error(problem.key, problem.args);
      case 'act':
        if (!r.act(m, msg)) {
          m.connection?.send({'t': 'rejected'});
        }
      case 'watch_only':
        m.watchOnly = msg['on'] == true;
        r.broadcastRoom();
      case 'react':
        // A fixed set only (no free text), at most one every second.
        final pick = msg['r'];
        if (pick is! int || pick < 0 || pick >= reactionCount) return;
        final now = DateTime.now();
        final last = m.lastReaction;
        if (last != null && now.difference(last) < reactionGap) return;
        m.lastReaction = now;
        final reaction = {'t': 'react', 'from': m.id, 'r': pick};
        for (final x in r.members) {
          x.connection?.send(reaction);
        }
        r.toSpectators(reaction);
      case 'forfeit':
        if (!r.forfeit(m)) {
          error('You are not playing this match');
        }
      case 'abort':
        if (!host) return error('Only the host can stop the match');
        if (r.dailyDate != null) {
          return error('The daily challenge is one game');
        }
        r.abort();
      case 'end':
        if (!host) return error('Only the host can end the session');
        r.finished = true;
        r.broadcastRoom();
      default:
        error('Unknown message');
    }
  }
}
