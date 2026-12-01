import 'package:last_card_core/exact_score.dart';
import 'package:last_card_core/game.dart';
import 'package:last_card_core/hold_card.dart';
import 'package:last_card_core/i18n.dart';
import 'package:last_card_core/protocol.dart';
import 'package:last_card_core/table.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/party_widgets.dart';
import '../ui/playing_card.dart';
import '../ui/sfx.dart';
import '../ui/theme.dart';
import 'online_screens.dart' show modeById;
import 'reactions.dart';
import 'session.dart';

OnlineSession get _session => OnlineSession.instance;

/// True while a screen wants the whole width instead of a phone-sized
/// column (the TV view).
final fullWidth = ValueNotifier<bool>(false);

/// A TV (or any screen everyone can see) watching a room: the table as seen
/// from outside — top card, turn, how many cards each player holds, what just
/// happened, and the scores. Nobody's hand is ever shown.
class WatchScreen extends StatefulWidget {
  const WatchScreen({super.key, this.code});

  /// "ROOMID-1234" from a watch link; asked for when missing.
  final String? code;

  @override
  State<WatchScreen> createState() => _WatchScreenState();
}

class _WatchScreenState extends State<WatchScreen> {
  late final _room = TextEditingController(text: _part(0));
  late final _pass = TextEditingController(text: _part(1));
  bool _busy = false;
  String? _error;
  bool _watching = false;

  String _part(int i) {
    final c = widget.code;
    if (c == null || !c.contains('-')) return '';
    final cut = c.indexOf('-');
    return i == 0 ? c.substring(0, cut) : c.substring(cut + 1);
  }

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => fullWidth.value = true);
  }

  @override
  void dispose() {
    fullWidth.value = false;
    _session.removeListener(_changed);
    if (_watching) _session.leave();
    _room.dispose();
    _pass.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    // The room was closed, or the server refused for good.
    if (_watching && _session.room == null && !_session.spectating) {
      _watching = false;
      _error = _session.error;
    }
    setState(() {});
  }

  /// Also the tap that lets the browser play sounds.
  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final problem = await _session.watch(_room.text, _pass.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = problem;
      _watching = problem == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final room = _session.room;
    if (!_watching || room == null) return _connect();
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth > 720 && box.maxWidth > box.maxHeight;
            final table = _TableView(room: room, wide: wide);
            final side = _SidePanel(room: room);
            return Stack(
              children: [
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Scaled down to fit any TV, never cut off.
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, area) => FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.topCenter,
                            child: SizedBox(width: area.maxWidth, child: table),
                          ),
                        ),
                      ),
                      SizedBox(width: 340, child: side),
                    ],
                  )
                else
                  ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [table, side],
                  ),
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: IgnorePointer(child: _Reactions(room: room)),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _connect() {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Palette.ink,
        surfaceTintColor: Colors.transparent,
        title: Text(t('Watch a room'), style: font(19, weight: 650)),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(20),
            children: [
              const Icon(Icons.tv_rounded, size: 56, color: Palette.brand),
              const SizedBox(height: 12),
              Text(
                t(
                  'Show the game on a TV or a computer everyone can see. Hands stay hidden: only what is on the table is shown.',
                ),
                textAlign: TextAlign.center,
                style: font(15, color: Palette.muted, height: 1.4),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _room,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: t('Room ID'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _pass,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: t('Password'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _busy ? null : _start,
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(t('Start watching')),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: font(15, weight: 600, color: Palette.warn),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- table

/// One seat at the table, as everyone sees it.
class _Seat {
  const _Seat(
    this.name,
    this.color,
    this.detail, {
    this.turn = false,
    this.chip,
  });

  final String name;
  final int color;

  /// Cards left, points, etc.
  final String detail;
  final bool turn;
  final String? chip;
}

class _TableView extends StatefulWidget {
  const _TableView({required this.room, required this.wide});

  final Map<String, dynamic> room;
  final bool wide;

  @override
  State<_TableView> createState() => _TableViewState();
}

class _TableViewState extends State<_TableView> {
  /// The newest event or note that already played its sound.
  int _heard = -1;
  int? _matchId;

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final match = _session.match;
    final running =
        match != null &&
        match['id'] == room['matchId'] &&
        room['playing'] == true;
    final mode = modeById(
      running ? match['mode'] as String? : (room['setup'] as Map)['mode'],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  mode.name,
                  style: font(widget.wide ? 30 : 24, weight: 700),
                ),
              ),
              PartyChip(
                '📺 ${_session.connected ? t('Watching') : t('Reconnecting…')}',
                color: _session.connected
                    ? const Color(0xFF3A3F4A)
                    : const Color(0xFF9B2A21),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (!running) _waiting(room) else ..._match(match),
        ],
      ),
    );
  }

  Widget _waiting(Map<String, dynamic> room) {
    final members = (room['members'] as List).cast<Map<String, dynamic>>();
    return Column(
      children: [
        const SizedBox(height: 30),
        const Icon(Icons.hourglass_top_rounded, size: 48),
        const SizedBox(height: 12),
        Text(
          room['finished'] == true
              ? t('The session is over. Thanks for playing!')
              : t('Waiting for the next match…'),
          textAlign: TextAlign.center,
          style: font(widget.wide ? 26 : 20, weight: 650),
        ),
        const SizedBox(height: 20),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 14,
          runSpacing: 14,
          children: [
            for (final m in members)
              _SeatTile(
                _Seat(m['name'] as String, m['color'] as int, ''),
                big: widget.wide,
              ),
          ],
        ),
      ],
    );
  }

  List<Widget> _match(Map<String, dynamic> match) {
    if (match['id'] != _matchId) {
      _matchId = match['id'] as int;
      _heard = -1;
    }
    final colors = [for (final c in match['colors'] as List) c as int];
    final view = match['view'] as Map<String, dynamic>;
    final nobody = List.filled(colors.length, false);
    return switch (match['kind']) {
      'shed' => _shed(match, gameFromView(view, humans: nobody), colors),
      'exact' => _exact(match, exactFromView(view, humans: nobody), colors),
      _ => _hold(match, holdFromView(view, humans: nobody), colors),
    };
  }

  /// Lines in the "what just happened" log.
  int get _lines => widget.wide ? 4 : 6;

  Seating _who(List<String> names) =>
      Seating(name: (s) => names[s], you: (_) => false);

  Widget _seats(List<_Seat> seats) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 14,
    runSpacing: 14,
    children: [for (final s in seats) _SeatTile(s, big: widget.wide)],
  );

  Widget _log(List<String> lines) => Container(
    margin: const EdgeInsets.only(top: 18),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Palette.surface,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, line) in lines.reversed.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(
              line,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: font(
                widget.wide ? 18 : 14,
                weight: i == 0 ? 650 : 500,
                color: i == 0 ? Palette.text : Palette.muted,
              ),
            ),
          ),
      ],
    ),
  );

  // --------------------------------------------------------- shedding

  List<Widget> _shed(Map<String, dynamic> match, Game g, List<int> colors) {
    final names = [for (final p in g.players) p.name];
    // Sounds for what is new since the last update.
    for (final e in g.events) {
      if (e.id <= _heard) continue;
      if (_heard >= 0) _sound(e.type);
    }
    if (g.events.isNotEmpty) _heard = g.events.last.id;

    final seats = [
      for (final p in g.players)
        _Seat(
          p.name,
          colors[p.seat],
          p.out ? t('Out') : tn(p.hand.length, '1 card', '{n} cards'),
          turn: !g.isRoundOver && g.current == p.seat,
          chip: p.hand.length == 1 && p.calledLast ? t('LAST') : null,
        ),
    ];
    final opening = match['opening'] == true;
    final top = g.discard.isEmpty ? null : g.topFace;
    final cardW = widget.wide ? 130.0 : 92.0;
    final who = _who(names);
    final lines = [
      for (final e in g.events.skip(
        g.events.length > _lines ? g.events.length - _lines : 0,
      ))
        render(e.msg, who),
    ];
    return [
      _seats(seats),
      const SizedBox(height: 22),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Column(
            children: [
              PlayingCard(width: cardW),
              const SizedBox(height: 6),
              Text(
                t('{n} left', {'n': g.drawPile.length}),
                style: font(16, color: Palette.muted),
              ),
            ],
          ),
          SizedBox(width: widget.wide ? 40 : 22),
          if (top != null && !opening)
            PlayingCard(face: top, width: cardW, wildColors: g.sideColors)
          else
            SizedBox(width: cardW),
          SizedBox(width: widget.wide ? 40 : 22),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                g.direction == 1
                    ? Icons.rotate_right_rounded
                    : Icons.rotate_left_rounded,
                size: widget.wide ? 48 : 36,
                color: Palette.muted,
              ),
              const SizedBox(height: 8),
              if (!opening)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Palette.of(g.activeColor),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    colorLabel(g.activeColor),
                    style: font(
                      widget.wide ? 20 : 15,
                      weight: 700,
                      color: Palette.onColor(g.activeColor),
                    ),
                  ),
                ),
              if (g.pendingDraw > 0) ...[
                const SizedBox(height: 8),
                Text(
                  '+${g.pendingDraw}',
                  style: font(28, weight: 700, color: Palette.brand),
                ),
              ],
            ],
          ),
        ],
      ),
      const SizedBox(height: 10),
      Text(
        opening
            ? t('Shuffling and dealing…')
            : g.isRoundOver
            ? (g.lastRound == null
                  ? ''
                  : render(
                      Msg(
                        g.rules.teams ? 'teamRound' : 'round',
                        p: [g.lastRound!.winner],
                      ),
                      who,
                    ))
            : t("{a}'s turn…", {'a': names[g.current]}),
        textAlign: TextAlign.center,
        style: font(widget.wide ? 24 : 18, weight: 650),
      ),
      if (lines.isNotEmpty) _log(lines),
    ];
  }

  void _sound(EventType type) {
    final s = switch (type) {
      EventType.play || EventType.jumpIn => Sfx.card,
      EventType.draw => Sfx.draw,
      EventType.penalty ||
      EventType.challenge ||
      EventType.falseCall => Sfx.penalty,
      EventType.skip => Sfx.skip,
      EventType.reverse => Sfx.reverse,
      EventType.lastCall => Sfx.last,
      EventType.caught => Sfx.caught,
      EventType.roundEnd => Sfx.win,
      _ => null,
    };
    if (s != null) playSfx(s);
  }

  // ------------------------------------------------------- party games

  List<String> _notes(Map<String, dynamic> match, List<String> names) {
    final notes = [
      for (final n in match['notes'] as List)
        TableNote.fromJson(n as Map<String, dynamic>),
    ];
    for (final n in notes) {
      if (n.id <= _heard) continue;
      if (_heard >= 0 && n.sound != null) playSfxNamed(n.sound!);
    }
    if (notes.isNotEmpty) _heard = notes.last.id;
    final who = _who(names);
    return [
      for (final n in notes)
        if (!n.title.isEmpty)
          [
            render(n.title, who),
            if (!n.subtitle.isEmpty) render(n.subtitle, who),
          ].join(' · '),
    ];
  }

  List<Widget> _exact(
    Map<String, dynamic> match,
    ExactScoreGame g,
    List<int> colors,
  ) {
    final names = [for (final p in g.players) p.name];
    final lines = _notes(match, names);
    final drawn = g.drawnFace;
    final last = match['last'] as List?;
    final face = drawn ?? (last == null ? null : cardFromJson(last).light);
    return [
      Text(
        t('TARGET {n}', {'n': g.target}),
        textAlign: TextAlign.center,
        style: font(widget.wide ? 26 : 20, weight: 700),
      ),
      const SizedBox(height: 14),
      _seats([
        for (final p in g.players)
          _Seat(
            p.name,
            colors[p.seat],
            '${p.score}/${g.target}',
            turn: g.phase != ScorePhase.over && g.current == p.seat,
          ),
      ]),
      const SizedBox(height: 20),
      Center(
        child: face == null
            ? const SizedBox(height: 120)
            : PlayingCard(face: face, width: widget.wide ? 130 : 92),
      ),
      const SizedBox(height: 10),
      Text(
        g.phase == ScorePhase.over && g.winner != null
            ? t('{a} wins', {'a': names[g.winner!]})
            : t("{a}'s turn…", {'a': names[g.current]}),
        textAlign: TextAlign.center,
        style: font(widget.wide ? 24 : 18, weight: 650),
      ),
      if (lines.isNotEmpty)
        _log(
          lines
              .skip(lines.length > _lines ? lines.length - _lines : 0)
              .toList(),
        ),
    ];
  }

  List<Widget> _hold(
    Map<String, dynamic> match,
    HoldCardGame g,
    List<int> colors,
  ) {
    final names = [for (final p in g.players) p.name];
    final lines = _notes(match, names);
    final last = g.last;
    return [
      _seats([
        for (final p in g.players)
          _Seat(
            p.name,
            colors[p.seat],
            tn(p.hand.length, '1 card', '{n} cards'),
            turn: g.phase == HoldPhase.call && g.current == p.seat,
            chip: g.presses.contains(p.seat)
                ? '#${g.presses.indexOf(p.seat) + 1}'
                : null,
          ),
      ]),
      const SizedBox(height: 20),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Column(
            children: [
              PlayingCard(width: widget.wide ? 110 : 80),
              const SizedBox(height: 6),
              Text(
                '${t('Box')} · ${g.box.length}',
                style: font(16, color: Palette.muted),
              ),
            ],
          ),
          if (last != null) ...[
            SizedBox(width: widget.wide ? 40 : 22),
            Column(
              children: [
                PlayingCard(
                  face: last.card.light,
                  width: widget.wide ? 110 : 80,
                ),
                const SizedBox(height: 6),
                PartyChip(
                  last.match ? t('MATCH') : t('NO MATCH'),
                  color: last.match
                      ? const Color(0xFFE09A00)
                      : const Color(0xFF3A3F4A),
                ),
              ],
            ),
          ],
        ],
      ),
      const SizedBox(height: 10),
      Text(
        g.phase == HoldPhase.race
            ? t('MATCH! Press HOLD!')
            : last == null
            ? t("{a}'s turn…", {'a': names[g.current]})
            : t('{a} called {call}', {
                'a': names[last.seat],
                'call': last.call.label,
              }),
        textAlign: TextAlign.center,
        style: font(widget.wide ? 24 : 18, weight: 650),
      ),
      if (lines.isNotEmpty)
        _log(
          lines
              .skip(lines.length > _lines ? lines.length - _lines : 0)
              .toList(),
        ),
    ];
  }
}

class _SeatTile extends StatelessWidget {
  const _SeatTile(this.seat, {required this.big});

  final _Seat seat;
  final bool big;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      width: big ? 150 : 104,
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: Palette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: seat.turn ? const Color(0xFFF4B620) : Colors.transparent,
          width: 3,
        ),
      ),
      child: Column(
        children: [
          SeatAvatar(
            seat: 0,
            color: seat.color,
            name: seat.name,
            size: big ? 54 : 40,
            active: seat.turn,
          ),
          const SizedBox(height: 6),
          Text(
            seat.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: font(big ? 17 : 14, weight: 650),
          ),
          if (seat.detail.isNotEmpty)
            Text(
              seat.detail,
              style: font(big ? 20 : 15, weight: 700, color: Palette.muted),
            ),
          if (seat.chip != null) ...[
            const SizedBox(height: 4),
            PartyChip(seat.chip!, color: const Color(0xFFE09A00)),
          ],
        ],
      ),
    );
  }
}

// -------------------------------------------------------------- scores

class _SidePanel extends StatelessWidget {
  const _SidePanel({required this.room});

  final Map<String, dynamic> room;

  @override
  Widget build(BuildContext context) {
    final members = (room['members'] as List).cast<Map<String, dynamic>>()
      ..sort((a, b) => (b['points'] as int).compareTo(a['points'] as int));
    final history = (room['history'] as List?) ?? const [];
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Palette.surface,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(t('Scoreboard'), style: font(22, weight: 700)),
          const SizedBox(height: 4),
          Text(
            tn(history.length, '1 match played', '{n} matches played'),
            style: font(14, color: Palette.muted),
          ),
          const SizedBox(height: 12),
          for (final (i, m) in members.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: Text(
                      '${i + 1}.',
                      style: font(18, weight: 700, color: Palette.muted),
                    ),
                  ),
                  SeatAvatar(
                    seat: 0,
                    color: m['color'] as int,
                    name: m['name'] as String,
                    size: 30,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      m['name'] as String,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: font(17, weight: 600),
                    ),
                  ),
                  Text(
                    t('{n} pts', {'n': m['points']}),
                    style: font(18, weight: 700),
                  ),
                ],
              ),
            ),
          const Divider(height: 28),
          Text(
            t('Join this room'),
            style: font(15, weight: 650, color: Palette.muted),
          ),
          const SizedBox(height: 4),
          Text(
            '${t('ROOM ID')} ${room['id']} · ${t('PASSWORD')} ${room['pass']}',
            style: font(17, weight: 700),
          ),
        ],
      ),
    );
  }
}

/// Reactions players send, shown on the TV too.
class _Reactions extends StatelessWidget {
  const _Reactions({required this.room});

  final Map<String, dynamic> room;

  String _name(String id) {
    for (final m in room['members'] as List) {
      if (m['id'] == id) return m['name'] as String;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<Reaction>>(
      valueListenable: _session.reactions,
      builder: (context, list, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final r in list)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: Palette.surface,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(
                '${_name(r.from)}  ${reactionText(r.pick)}',
                style: font(20, weight: 650),
              ),
            ),
        ],
      ),
    );
  }
}
