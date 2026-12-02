import 'dart:math';

import 'package:last_card_core/cards.dart';
import 'package:last_card_core/exact_score.dart';
import 'package:last_card_core/game.dart';
import 'package:last_card_core/hold_card.dart';
import 'package:last_card_core/i18n.dart';
import 'package:last_card_core/protocol.dart';
import 'package:last_card_core/table.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/game_controller.dart' show TableBanner, eventBanner;

import 'package:last_card_core/party_tables.dart' show ExactStage;

import '../ui/exact_score_screen.dart' show CardSpotlight;
import '../ui/game_screen.dart' show TableBannerView;
import '../ui/home_screen.dart'
    show HomeScreen, LangButton, SoundButton, ThemeButton;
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

const _gold = Color(0xFFF4B620);

/// A TV (or any screen everyone can see) watching a room: the table as seen
/// from outside — top card, turn, how many cards each player holds, what just
/// happened, and the scores. Nobody's hand is ever shown.
class WatchScreen extends StatefulWidget {
  const WatchScreen({super.key, this.code}) : inRoom = false;

  /// A member of the room watching from its lobby: no connect form, and
  /// leaving goes back to the lobby without leaving the room.
  const WatchScreen.fromLobby({super.key}) : code = null, inRoom = true;

  /// "ROOMID-1234" from a watch link; asked for when missing.
  final String? code;
  final bool inRoom;

  @override
  State<WatchScreen> createState() => _WatchScreenState();
}

class _WatchScreenState extends State<WatchScreen> {
  late final _room = TextEditingController(text: _part(0));
  late final _pass = TextEditingController(text: _part(1));
  bool _busy = false;
  String? _error;
  late bool _watching = widget.inRoom;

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
    if (_watching && !widget.inRoom) _session.leave();
    _room.dispose();
    _pass.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    if (widget.inRoom && _session.room == null) {
      // Left the room (or it closed): nothing to watch from here.
      _watching = false;
      Navigator.of(context).maybePop();
      return;
    }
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

  /// Stops watching: back to the connect form, or home when there is none
  /// under it (the app was opened from a watch link).
  void _stopWatching() {
    if (widget.inRoom) {
      Navigator.of(context).pop();
      return;
    }
    if (_watching) {
      _watching = false;
      _session.leave();
    }
    setState(() {});
  }

  void _exit() {
    if (widget.inRoom) {
      Navigator.of(context).pop();
      return;
    }
    _stopWatching();
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      nav.pushReplacement(
        MaterialPageRoute(builder: (_) => const HomeScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = _session.room;
    if (!_watching || room == null) return _connect();
    final accent = _accent(room);
    return Scaffold(
      backgroundColor: Palette.ink,
      body: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: accent),
        duration: const Duration(milliseconds: 700),
        builder: (context, color, child) => DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(-0.2, -0.1),
              radius: 1.25,
              colors: [
                Color.alphaBlend(
                  (color ?? accent).withValues(alpha: 0.30),
                  Palette.felt,
                ),
                Palette.ink,
              ],
            ),
          ),
          child: child,
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth > 720 && box.maxWidth > box.maxHeight;
              final header = _Header(
                room: room,
                wide: wide,
                inRoom: widget.inRoom,
                onExit: _exit,
                onStop: _stopWatching,
              );
              final table = _TableView(room: room, wide: wide);
              final side = _SidePanel(room: room, wide: wide);
              // Outside the table, at a fixed height, so new lines never
              // resize (and rescale) the table.
              final log = _LogPanel(lines: _logLines(room), wide: wide);
              return Stack(
                children: [
                  if (wide)
                    Column(
                      children: [
                        header,
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Scaled down to fit any TV, never cut off.
                              Expanded(
                                child: LayoutBuilder(
                                  builder: (context, area) => FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.topCenter,
                                    child: SizedBox(
                                      width: area.maxWidth,
                                      child: table,
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 360,
                                child: Column(
                                  children: [
                                    log,
                                    Expanded(
                                      child: SingleChildScrollView(child: side),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  else
                    ListView(
                      padding: const EdgeInsets.only(bottom: 24),
                      children: [header, log, table, side],
                    ),
                  Positioned(
                    left: 16,
                    bottom: 16,
                    child: IgnorePointer(
                      child: _Reactions(room: room, wide: wide),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// The color the room glows in: the active color of a shedding game,
  /// else the brand red.
  Color _accent(Map<String, dynamic> room) {
    final m = _session.match;
    if (m == null || m['id'] != room['matchId'] || m['kind'] != 'shed') {
      return Palette.brand;
    }
    final view = m['view'] as Map<String, dynamic>;
    final color = view['color'];
    if (color is int && color < CardColor.values.length) {
      final c = CardColor.values[color];
      if (c != CardColor.wild) return Palette.of(c);
    }
    return Palette.brand;
  }

  Widget _connect() {
    final root = !Navigator.of(context).canPop();
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Palette.ink,
        surfaceTintColor: Colors.transparent,
        leading: root
            ? IconButton(
                tooltip: t('Home'),
                onPressed: _exit,
                icon: const Icon(Icons.home_rounded),
              )
            : null,
        title: Text(t('Watch a room'), style: font(19, weight: 650)),
        actions: const [LangButton(), ThemeButton(), SizedBox(width: 4)],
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
                onSubmitted: (_) => _busy ? null : _start(),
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

// ---------------------------------------------------------------- header

class _Header extends StatelessWidget {
  const _Header({
    required this.room,
    required this.wide,
    required this.inRoom,
    required this.onExit,
    required this.onStop,
  });

  final Map<String, dynamic> room;
  final bool wide;
  final bool inRoom;
  final VoidCallback onExit;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final match = _session.match;
    final running =
        match != null &&
        match['id'] == room['matchId'] &&
        room['playing'] == true;
    final mode = modeById(
      running ? match['mode'] as String? : (room['setup'] as Map)['mode'],
    );
    final watching = room['watching'] as int? ?? 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 20 : 12, 10, 8, 4),
      child: Row(
        children: [
          _LiveBadge(live: running && _session.connected),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mode.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: font(wide ? 28 : 20, weight: 700, height: 1.1),
                ),
                Text(
                  [
                    '${t('Room')} ${room['id']}',
                    if (watching > 0)
                      tn(watching, '1 screen watching', '{n} screens watching'),
                    if (!_session.connected) t('Reconnecting…'),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: font(
                    wide ? 15 : 13,
                    weight: 550,
                    color: _session.connected ? Palette.muted : Palette.warn,
                  ),
                ),
              ],
            ),
          ),
          const SoundButton(),
          const LangButton(),
          const ThemeButton(),
          if (inRoom)
            IconButton(
              tooltip: t('Back to lobby'),
              onPressed: onExit,
              icon: Icon(Icons.logout_rounded, color: Palette.text),
            )
          else
            PopupMenuButton<String>(
              tooltip: t('Leave'),
              color: Palette.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              icon: Icon(Icons.logout_rounded, color: Palette.text),
              onSelected: (v) => v == 'room' ? onStop() : onExit(),
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'room',
                  child: Text(
                    t('Watch another room'),
                    style: font(15, weight: 550),
                  ),
                ),
                PopupMenuItem(
                  value: 'exit',
                  child: Text(t('Stop watching'), style: font(15, weight: 550)),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// A red "LIVE" tag that breathes while a match is on.
class _LiveBadge extends StatefulWidget {
  const _LiveBadge({required this.live});

  final bool live;

  @override
  State<_LiveBadge> createState() => _LiveBadgeState();
}

class _LiveBadgeState extends State<_LiveBadge>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.live;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: live ? Palette.brand : const Color(0xFF3A3F4A),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FadeTransition(
            opacity: live ? _pulse : const AlwaysStoppedAnimation(1),
            child: Container(
              width: 9,
              height: 9,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            live ? t('LIVE') : '📺',
            style: font(13, weight: 700, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- table

/// One seat at the table, as everyone sees it.
class _Seat {
  const _Seat(
    this.name,
    this.color, {
    this.detail = '',
    this.cards,
    this.turn = false,
    this.thinking = false,
    this.chip,
    this.chipColor = _gold,
    this.dim = false,
  });

  final String name;
  final int color;

  /// Points, "Out", etc.
  final String detail;

  /// Cards in hand, drawn as a small fan; null when not shown.
  final int? cards;
  final bool turn;
  final bool thinking;
  final String? chip;
  final Color chipColor;
  final bool dim;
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

  /// The latest announcement; [TableBannerView] shows each one once.
  TableBanner? _banner;

  bool get _wide => widget.wide;

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final match = _session.match;
    final running =
        match != null &&
        match['id'] == room['matchId'] &&
        room['playing'] == true;
    return Padding(
      padding: EdgeInsets.fromLTRB(_wide ? 20 : 12, 8, _wide ? 12 : 12, 16),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [if (!running) _waiting(room) else ..._match(match)],
          ),
          if (running)
            Positioned(
              top: _wide ? 230 : 190,
              child: Transform.scale(
                scale: _wide ? 1.7 : 1.15,
                child: TableBannerView(banner: _banner),
              ),
            ),
        ],
      ),
    );
  }

  Widget _waiting(Map<String, dynamic> room) {
    final members = (room['members'] as List).cast<Map<String, dynamic>>();
    final over = room['finished'] == true;
    return Column(
      children: [
        SizedBox(height: _wide ? 40 : 20),
        Icon(
          over ? Icons.emoji_events_rounded : Icons.hourglass_top_rounded,
          size: _wide ? 72 : 52,
          color: over ? _gold : Palette.muted,
        ),
        const SizedBox(height: 14),
        Text(
          over
              ? t('The session is over. Thanks for playing!')
              : t('Waiting for the next match…'),
          textAlign: TextAlign.center,
          style: font(_wide ? 34 : 22, weight: 700),
        ),
        if (!over) ...[
          const SizedBox(height: 8),
          Text(
            t('Join from your phone: {link}', {'link': _joinAddress()}),
            textAlign: TextAlign.center,
            style: font(_wide ? 20 : 15, weight: 550, color: Palette.muted),
          ),
        ],
        SizedBox(height: _wide ? 34 : 22),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 14,
          runSpacing: 14,
          children: [
            for (final m in members)
              _SeatTile(
                _Seat(
                  m['name'] as String,
                  m['color'] as int,
                  detail: t('{n} pts', {'n': m['points']}),
                  dim: m['online'] != true,
                ),
                big: _wide,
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
      _banner = null;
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

  Seating _who(List<String> names) =>
      Seating(name: (s) => s < names.length ? names[s] : '', you: (_) => false);

  /// Seats around an oval: the first half along the top, left to right, the
  /// rest along the bottom, right to left, so play goes round the table.
  Widget _around(List<_Seat> seats, Widget middle) {
    final top = seats.take((seats.length + 1) ~/ 2).toList();
    final bottom = seats.skip(top.length).toList().reversed.toList();
    Widget row(List<_Seat> list) => Wrap(
      alignment: WrapAlignment.center,
      spacing: _wide ? 18 : 10,
      runSpacing: 10,
      children: [for (final s in list) _SeatTile(s, big: _wide)],
    );
    return Column(
      children: [
        row(top),
        SizedBox(height: _wide ? 16 : 12),
        middle,
        SizedBox(height: _wide ? 16 : 12),
        if (bottom.isNotEmpty) row(bottom),
      ],
    );
  }

  /// The felt oval in the middle of the table.
  Widget _felt(Widget child, Color glow) => AnimatedContainer(
    duration: const Duration(milliseconds: 500),
    height: _wide ? 250 : 190,
    constraints: BoxConstraints(maxWidth: _wide ? 760 : 520),
    padding: const EdgeInsets.symmetric(horizontal: 24),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(200),
      gradient: RadialGradient(
        radius: 1.2,
        colors: [
          Color.alphaBlend(glow.withValues(alpha: 0.22), Palette.surface),
          Palette.surface.withValues(alpha: 0.6),
        ],
      ),
      border: Border.all(color: glow.withValues(alpha: 0.55), width: 3),
      boxShadow: [
        BoxShadow(
          color: glow.withValues(alpha: 0.25),
          blurRadius: 40,
          spreadRadius: 2,
        ),
      ],
    ),
    child: Center(child: child),
  );

  Widget _status(String text, {Color? color}) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: Text(
        text,
        key: ValueKey(text),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: font(_wide ? 28 : 19, weight: 700, color: color),
      ),
    ),
  );

  // --------------------------------------------------------- shedding

  List<Widget> _shed(Map<String, dynamic> match, Game g, List<int> colors) {
    final names = [for (final p in g.players) p.name];
    final who = _who(names);
    // Sounds and a banner for what is new since the last update.
    TableBanner? next;
    for (final e in g.events) {
      if (e.id <= _heard || _heard < 0) continue;
      _sound(e.type);
      next = _bannerFor(g, e, who) ?? next;
    }
    if (next != null) _banner = next;
    if (g.events.isNotEmpty) _heard = g.events.last.id;

    final thinking = match['thinking'] as int?;
    final seats = [
      for (final p in g.players)
        _Seat(
          p.name,
          colors[p.seat],
          cards: p.out ? null : p.hand.length,
          detail: p.out ? t('Out') : '',
          turn: !g.isRoundOver && g.current == p.seat,
          thinking: thinking == p.seat,
          chip: p.hand.length == 1 && !p.out
              ? (p.calledLast ? t('LAST CARD!') : t('1 CARD'))
              : null,
          chipColor: p.calledLast ? Palette.brand : _gold,
          dim: p.out,
        ),
    ];
    final opening = match['opening'] == true;
    final top = g.discard.isEmpty ? null : g.topFace;
    final cardW = _wide ? 124.0 : 84.0;
    final accent = g.activeColor == CardColor.wild
        ? Palette.brand
        : Palette.of(g.activeColor);
    final middle = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Pile(width: cardW * 0.82),
            const SizedBox(height: 6),
            Text(
              t('{n} left', {'n': g.drawPile.length}),
              style: font(_wide ? 16 : 13, color: Palette.muted),
            ),
          ],
        ),
        SizedBox(width: _wide ? 44 : 20),
        SizedBox(
          width: cardW,
          height: cardW * 1.5,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 380),
            transitionBuilder: (child, anim) => ScaleTransition(
              scale: Tween(begin: 1.35, end: 1.0).animate(
                CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
              ),
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: top == null || opening
                ? SizedBox(key: const ValueKey('none'), width: cardW)
                : KeyedSubtree(
                    key: ValueKey('${g.discard.last.id}-${g.side}'),
                    child: PlayingCard(
                      face: top,
                      width: cardW,
                      wildColors: g.sideColors,
                    ),
                  ),
          ),
        ),
        SizedBox(width: _wide ? 44 : 20),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Spinner(clockwise: g.direction == 1, size: _wide ? 52 : 36),
            const SizedBox(height: 8),
            if (!opening)
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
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
                    _wide ? 20 : 14,
                    weight: 700,
                    color: Palette.onColor(g.activeColor),
                  ),
                ),
              ),
            if (g.pendingDraw > 0) ...[
              const SizedBox(height: 8),
              _Pop(
                key: ValueKey(g.pendingDraw),
                child: Text(
                  '+${g.pendingDraw}',
                  style: font(
                    _wide ? 34 : 24,
                    weight: 700,
                    color: Palette.brand,
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
    final round = g.lastRound;
    return [
      _around(seats, _felt(middle, accent)),
      _status(
        opening
            ? t('Shuffling and dealing…')
            : g.isRoundOver
            ? (round == null
                  ? ''
                  : '🏆 ${render(Msg(g.rules.teams ? 'teamRound' : 'round', p: [round.winner]), who)}')
            : t("{a}'s turn…", {'a': names[g.current]}),
        color: g.isRoundOver ? _gold : null,
      ),
    ];
  }

  TableBanner? _bannerFor(Game g, GameEvent e, Seating who) {
    if (e.type == EventType.roundEnd && e.seat != null) {
      return TableBanner(
        e.id,
        t('WINNER!'),
        subtitle: who.name(e.seat!),
        color: const Color(0xFFE09A00),
      );
    }
    return eventBanner(g, e, seating: who);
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

  /// Plays sounds and posts a banner for notes new since the last update.
  void _notes(Map<String, dynamic> match, List<String> names) {
    final notes = [
      for (final n in match['notes'] as List)
        TableNote.fromJson(n as Map<String, dynamic>),
    ];
    final who = _who(names);
    for (final n in notes) {
      if (n.id <= _heard || _heard < 0) continue;
      if (n.sound != null) playSfxNamed(n.sound!);
      if (!n.title.isEmpty) {
        _banner = TableBanner(
          n.id,
          render(n.title, who),
          subtitle: n.subtitle.isEmpty ? null : render(n.subtitle, who),
          color: n.alert ? Palette.brand : null,
        );
      }
    }
    if (notes.isNotEmpty) _heard = notes.last.id;
  }

  List<Widget> _exact(
    Map<String, dynamic> match,
    ExactScoreGame g,
    List<int> colors,
  ) {
    final names = [for (final p in g.players) p.name];
    _notes(match, names);
    final drawn = g.drawnFace;
    final stageIndex = match['stage'] as int?;
    final stage = stageIndex == null ? null : ExactStage.values[stageIndex];
    final lastJson = match['last'] as List?;
    final last = lastJson == null ? null : cardFromJson(lastJson).light;
    final cardW = _wide ? 112.0 : 76.0;
    final over = g.phase == ScorePhase.over;
    final middle = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              t('TARGET'),
              style: font(_wide ? 16 : 12, weight: 700, color: Palette.muted),
            ),
            Text(
              '${g.target}',
              style: font(_wide ? 64 : 42, weight: 700, height: 1),
            ),
          ],
        ),
        SizedBox(width: _wide ? 40 : 18),
        _Pile(width: cardW * 0.85),
        SizedBox(width: _wide ? 40 : 18),
        // The drawn card leaves the deck face down and turns over exactly
        // as on the players' phones; between turns the last one stays faded.
        SizedBox(
          width: cardW * 1.15,
          height: cardW * 1.5 * 1.15,
          child: Center(
            child: drawn != null && stage != null
                ? CardSpotlight(
                    key: ValueKey(match['turnId']),
                    face: drawn,
                    stage: stage,
                    width: cardW,
                  )
                : last != null
                ? Opacity(
                    opacity: 0.4,
                    child: PlayingCard(face: last, width: cardW),
                  )
                : null,
          ),
        ),
      ],
    );
    return [
      _around([
        for (final p in g.players)
          _Seat(
            p.name,
            colors[p.seat],
            detail: '${p.score}/${g.target}',
            turn: !over && g.current == p.seat,
            chip: over && g.winner == p.seat ? t('WINNER!') : null,
          ),
      ], _felt(middle, Palette.brand)),
      _status(
        over && g.winner != null
            ? '🏆 ${t('{a} wins', {'a': names[g.winner!]})}'
            : t("{a}'s turn…", {'a': names[g.current]}),
        color: over ? _gold : null,
      ),
    ];
  }

  List<Widget> _hold(
    Map<String, dynamic> match,
    HoldCardGame g,
    List<int> colors,
  ) {
    final names = [for (final p in g.players) p.name];
    _notes(match, names);
    final last = g.last;
    final cardW = _wide ? 112.0 : 78.0;
    final race = g.phase == HoldPhase.race;
    final middle = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Pile(width: cardW * 0.85),
            const SizedBox(height: 6),
            Text(
              '${t('Box')} · ${g.box.length}',
              style: font(_wide ? 16 : 13, color: Palette.muted),
            ),
          ],
        ),
        if (last != null) ...[
          SizedBox(width: _wide ? 44 : 22),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TweenAnimationBuilder<double>(
                key: ValueKey(match['playId']),
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 460),
                curve: Curves.easeOutBack,
                builder: (context, v, child) => Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0015)
                    ..rotateY((1 - v.clamp(0.0, 1.0)) * pi / 2),
                  child: child,
                ),
                child: PlayingCard(
                  face: last.card.light,
                  width: cardW,
                  glow: race ? _gold : null,
                ),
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
    );
    return [
      _around([
        for (final p in g.players)
          _Seat(
            p.name,
            colors[p.seat],
            cards: p.hand.length,
            turn: g.phase == HoldPhase.call && g.current == p.seat,
            chip: g.presses.contains(p.seat)
                ? '#${g.presses.indexOf(p.seat) + 1}'
                : null,
          ),
      ], _felt(middle, race ? _gold : Palette.brand)),
      _status(
        race
            ? t('MATCH! Press HOLD!')
            : last == null
            ? t("{a}'s turn…", {'a': names[g.current]})
            : t('{a} called {call}', {
                'a': names[last.seat],
                'call': last.call.label,
              }),
        color: race ? _gold : null,
      ),
    ];
  }
}

/// What just happened in the running match, oldest first, in the viewer's
/// language; empty between matches.
List<String> _logLines(Map<String, dynamic> room) {
  final match = _session.match;
  if (match == null ||
      match['id'] != room['matchId'] ||
      room['playing'] != true) {
    return const [];
  }
  final view = match['view'] as Map<String, dynamic>;
  final nobody = List.filled((match['colors'] as List).length, false);
  final List<String> names;
  if (match['kind'] == 'shed') {
    final g = gameFromView(view, humans: nobody);
    names = [for (final p in g.players) p.name];
    final who = Seating(name: (s) => names[s], you: (_) => false);
    return [for (final e in g.events) render(e.msg, who)];
  }
  names = match['kind'] == 'exact'
      ? [for (final p in exactFromView(view, humans: nobody).players) p.name]
      : [for (final p in holdFromView(view, humans: nobody).players) p.name];
  final who = Seating(
    name: (s) => s < names.length ? names[s] : '',
    you: (_) => false,
  );
  return [
    for (final raw in match['notes'] as List)
      if (TableNote.fromJson(raw as Map<String, dynamic>) case final n
          when !n.title.isEmpty)
        [
          render(n.title, who),
          if (!n.subtitle.isEmpty) render(n.subtitle, who),
        ].join(' · '),
  ];
}

/// The play-by-play: a card of fixed height, newest line on top.
class _LogPanel extends StatelessWidget {
  const _LogPanel({required this.lines, required this.wide});

  final List<String> lines;
  final bool wide;

  static const _shown = 4;

  @override
  Widget build(BuildContext context) {
    final lineH = wide ? 24.0 : 20.0;
    final recent = lines.reversed.take(_shown).toList();
    return Container(
      height: 46 + lineH * _shown,
      margin: EdgeInsets.fromLTRB(wide ? 4 : 12, 8, wide ? 16 : 12, 0),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: Palette.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bolt_rounded, size: 18, color: Palette.muted),
              const SizedBox(width: 4),
              Text(
                t('Play by play'),
                style: font(14, weight: 650, color: Palette.muted),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final (i, line) in recent.indexed)
            SizedBox(
              height: lineH,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, -0.4),
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                ),
                child: Align(
                  key: ValueKey('${lines.length - i}:$line'),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: font(
                      wide ? 17 : 14,
                      weight: i == 0 ? 650 : 500,
                      color: i == 0
                          ? Palette.text
                          : Palette.muted.withValues(alpha: 1 - i * 0.18),
                    ),
                  ),
                ),
              ),
            ),
          if (recent.isEmpty)
            Text(
              t('Waiting for the first move…'),
              style: font(wide ? 17 : 14, color: Palette.muted),
            ),
        ],
      ),
    );
  }
}

/// The room's join link without the scheme, short enough to type.
String _joinAddress() =>
    _session.inviteLink.replaceFirst(RegExp(r'^https?://'), '');

/// A face-down stack.
class _Pile extends StatelessWidget {
  const _Pile({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width + 6,
      height: width * 1.5 + 6,
      child: Stack(
        children: [
          Positioned(left: 6, top: 6, child: PlayingCard(width: width)),
          Positioned(left: 3, top: 3, child: PlayingCard(width: width)),
          PlayingCard(width: width),
        ],
      ),
    );
  }
}

/// The direction of play, turning slowly.
class _Spinner extends StatefulWidget {
  const _Spinner({required this.clockwise, required this.size});

  final bool clockwise;
  final double size;

  @override
  State<_Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<_Spinner>
    with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..repeat();

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Transform.flip(
      flipX: !widget.clockwise,
      child: RotationTransition(
        turns: _turn,
        child: Icon(
          Icons.autorenew_rounded,
          size: widget.size,
          color: Palette.text.withValues(alpha: 0.75),
        ),
      ),
    );
  }
}

/// Pops its child in each time its key changes.
class _Pop extends StatelessWidget {
  const _Pop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1.6, end: 1),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutBack,
      builder: (context, s, child) => Transform.scale(scale: s, child: child),
      child: child,
    );
  }
}

class _SeatTile extends StatelessWidget {
  const _SeatTile(this.seat, {required this.big});

  final _Seat seat;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final cards = seat.cards;
    return AnimatedScale(
      scale: seat.turn ? 1.08 : 1,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutBack,
      child: AnimatedOpacity(
        opacity: seat.dim ? 0.45 : 1,
        duration: const Duration(milliseconds: 300),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          width: big ? 156 : 104,
          padding: EdgeInsets.symmetric(vertical: big ? 12 : 8, horizontal: 8),
          decoration: BoxDecoration(
            color: Palette.surface.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: seat.turn ? _gold : Palette.line.withValues(alpha: 0.4),
              width: seat.turn ? 3 : 1,
            ),
            boxShadow: [
              if (seat.turn)
                BoxShadow(
                  color: _gold.withValues(alpha: 0.45),
                  blurRadius: 22,
                  spreadRadius: 1,
                ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SeatAvatar(
                seat: 0,
                color: seat.color,
                name: seat.name,
                size: big ? 52 : 36,
                active: seat.turn,
              ),
              const SizedBox(height: 4),
              Text(
                seat.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: font(big ? 18 : 14, weight: 650),
              ),
              // One fixed-height line, whatever it shows, so the table
              // never changes size.
              SizedBox(
                height: big ? 36 : 28,
                child: Center(
                  child: cards != null
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _Fan(count: cards, big: big),
                            const SizedBox(width: 6),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 250),
                              transitionBuilder: (child, anim) =>
                                  ScaleTransition(scale: anim, child: child),
                              child: Text(
                                '$cards',
                                key: ValueKey(cards),
                                style: font(big ? 24 : 17, weight: 700),
                              ),
                            ),
                          ],
                        )
                      : Text(
                          seat.detail,
                          style: font(
                            big ? 20 : 15,
                            weight: 700,
                            color: Palette.muted,
                          ),
                        ),
                ),
              ),
              SizedBox(
                height: big ? 24 : 20,
                child: Center(
                  child: seat.thinking
                      ? const ThinkingDots()
                      : seat.chip != null
                      ? _Pop(
                          key: ValueKey(seat.chip),
                          child: PartyChip(seat.chip!, color: seat.chipColor),
                        )
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A hand of [count] cards, face down and fanned out.
class _Fan extends StatelessWidget {
  const _Fan({required this.count, required this.big});

  final int count;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final shown = min(count, 7);
    final w = big ? 16.0 : 12.0;
    final step = big ? 7.0 : 5.0;
    return SizedBox(
      width: shown == 0 ? 0 : w + step * (shown - 1) + 4,
      height: w * 1.5 + 6,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < shown; i++)
            Positioned(
              left: i * step,
              top: 3,
              child: Transform.rotate(
                angle: (i - (shown - 1) / 2) * 0.12,
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: w,
                  height: w * 1.5,
                  decoration: BoxDecoration(
                    color: Palette.brand,
                    borderRadius: BorderRadius.circular(3),
                    border: Border.all(color: Palette.cardWhite, width: 1.5),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------- scores

class _SidePanel extends StatelessWidget {
  const _SidePanel({required this.room, required this.wide});

  final Map<String, dynamic> room;
  final bool wide;

  static const _medals = ['🥇', '🥈', '🥉'];

  @override
  Widget build(BuildContext context) {
    final members = (room['members'] as List).cast<Map<String, dynamic>>()
      ..sort((a, b) => (b['points'] as int).compareTo(a['points'] as int));
    final history = (room['history'] as List?) ?? const [];
    final best = members.isEmpty ? 0 : members.first['points'] as int;
    Widget card(List<Widget> children) => Container(
      margin: EdgeInsets.fromLTRB(wide ? 4 : 12, 8, wide ? 16 : 12, 8),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Palette.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        card([
          Row(
            children: [
              const Icon(Icons.leaderboard_rounded, color: _gold),
              const SizedBox(width: 8),
              Text(t('Scoreboard'), style: font(22, weight: 700)),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            tn(history.length, '1 match played', '{n} matches played'),
            style: font(14, color: Palette.muted),
          ),
          const SizedBox(height: 10),
          for (final (i, m) in members.indexed)
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              margin: const EdgeInsets.symmetric(vertical: 3),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: i == 0 && best > 0
                    ? _gold.withValues(alpha: 0.16)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 32,
                    child: Text(
                      i < 3 && (m['points'] as int) > 0
                          ? _medals[i]
                          : '${i + 1}.',
                      style: font(18, weight: 700, color: Palette.muted),
                    ),
                  ),
                  Opacity(
                    opacity: m['online'] == true ? 1 : 0.45,
                    child: SeatAvatar(
                      seat: 0,
                      color: m['color'] as int,
                      name: m['name'] as String,
                      size: 30,
                    ),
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
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    transitionBuilder: (child, anim) =>
                        ScaleTransition(scale: anim, child: child),
                    child: Text(
                      t('{n} pts', {'n': m['points']}),
                      key: ValueKey(m['points']),
                      style: font(18, weight: 700),
                    ),
                  ),
                ],
              ),
            ),
        ]),
        if (history.isNotEmpty)
          card([
            Text(
              t('Recent matches'),
              style: font(16, weight: 650, color: Palette.muted),
            ),
            const SizedBox(height: 6),
            for (final h in history.reversed.take(3))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    const Text('🏆 '),
                    Expanded(
                      child: Text(
                        _winner(h as Map<String, dynamic>),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: font(16, weight: 650),
                      ),
                    ),
                    Text(
                      t(h['mode'] as String),
                      style: font(14, color: Palette.muted),
                    ),
                  ],
                ),
              ),
          ]),
        card([
          Text(
            t('Join this room'),
            style: font(16, weight: 650, color: Palette.muted),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _Code(label: t('ROOM ID'), value: room['id'] as String),
              _Code(label: t('PASSWORD'), value: room['pass'] as String),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            _joinAddress(),
            style: font(15, weight: 600, color: Palette.muted),
          ),
        ]),
      ],
    );
  }

  String _winner(Map<String, dynamic> h) {
    final ranks = (h['ranks'] as List).cast<Map<String, dynamic>>();
    return [
      for (final r in ranks)
        if (r['place'] == 1) r['name'] as String,
    ].join(' & ');
  }
}

class _Code extends StatelessWidget {
  const _Code({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: font(12, weight: 600, color: Palette.muted)),
          Text(value, style: font(26, weight: 700).copyWith(letterSpacing: 2)),
        ],
      ),
    );
  }
}

/// Reactions players send, floating up on the TV.
class _Reactions extends StatelessWidget {
  const _Reactions({required this.room, required this.wide});

  final Map<String, dynamic> room;
  final bool wide;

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
            TweenAnimationBuilder<double>(
              key: ValueKey(r.id),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 450),
              curve: Curves.easeOutBack,
              builder: (context, v, child) => Transform.translate(
                offset: Offset(0, (1 - v) * 40),
                child: Opacity(opacity: v.clamp(0, 1), child: child),
              ),
              child: Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Palette.surface,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.3),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Text(
                  '${_name(r.from)}  ${reactionText(r.pick)}',
                  style: font(wide ? 24 : 18, weight: 650),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
