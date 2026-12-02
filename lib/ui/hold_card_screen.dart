import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:last_card_core/cards.dart';
import 'package:last_card_core/hold_card.dart';
import 'package:last_card_core/i18n.dart';
import 'package:last_card_core/modes.dart';
import 'package:last_card_core/party_tables.dart';
import 'package:last_card_core/rules.dart';

import '../online/session.dart';
import 'game_controller.dart' show TableBanner, seatBots;
import 'game_screen.dart' show TableBannerView;
import 'guide_screen.dart';
import 'party_widgets.dart';
import 'playing_card.dart';
import 'sfx.dart';
import 'stats.dart';
import 'theme.dart';

class HoldCardScreen extends StatefulWidget {
  const HoldCardScreen({
    super.key,
    required this.mode,
    this.players = 4,
    this.difficulty = Difficulty.normal,
    this.guess = HoldGuess.number,
    this.table,
    this.onRematch,
  });

  final GameMode mode;
  final int players;
  final Difficulty difficulty;
  final HoldGuess guess;

  /// An online table mirrored from the server; null plays offline vs bots.
  final HoldCardTable? table;

  /// Online, for the host: start the same mode again.
  final VoidCallback? onRematch;

  @override
  State<HoldCardScreen> createState() => _HoldCardScreenState();
}

class _HoldCardScreenState extends State<HoldCardScreen> {
  static const me = 0;
  static const gold = Color(0xFFF4B620);
  final _rng = Random();
  late HoldCardTable table;
  TableBanner? _banner;
  int _seenNote = 0;
  bool _endPlayed = false;

  /// The human's call for this turn, before picking a card.
  HoldCall? _call;
  int _callForPlay = -1;

  bool get online => widget.table != null;
  HoldCardGame get g => table.game;

  @override
  void initState() {
    super.initState();
    if (online) {
      table = widget.table!;
      _seenNote = table.notes.isEmpty ? 0 : table.notes.last.id;
      table.onChange = _onChange;
    } else {
      _newGame();
    }
  }

  @override
  void dispose() {
    if (online) {
      table.onChange = null;
    } else {
      table.dispose();
    }
    super.dispose();
  }

  void _newGame() {
    table = HoldCardTable(
      game: HoldCardGame(
        players: [
          HoldPlayer(me, t('You'), isHuman: true),
          for (final (i, name) in seatBots(widget.players - 1, _rng).indexed)
            HoldPlayer(i + 1, name),
        ],
        guess: widget.guess,
        rng: _rng,
      ),
      humans: {me},
      difficulty: widget.difficulty,
      rng: _rng,
    )..onChange = _onChange;
    _seenNote = 0;
    _endPlayed = false;
    _banner = null;
    _call = null;
    table.start();
  }

  /// Turns new notes into banners and sounds, then repaints.
  void _onChange() {
    if (!mounted) return;
    for (final n in table.notes) {
      if (n.id <= _seenNote) continue;
      if (n.forSeat != null && n.forSeat != me) continue;
      if (!n.title.isEmpty) {
        // Each reader sees names, "you" and the language from their seat.
        final who = Seating(
          name: (s) => g.players[s].name,
          you: (s) => s == me,
        );
        _banner = TableBanner(
          n.id,
          render(n.title, who),
          subtitle: n.subtitle.isEmpty ? null : render(n.subtitle, who),
          color: n.alert ? Palette.brand : null,
        );
      }
      if (n.sound != null) playSfxNamed(n.sound!);
    }
    if (table.notes.isNotEmpty) _seenNote = table.notes.last.id;
    // A new turn clears the human's previous call.
    if (_callForPlay != table.playId) _call = null;
    if (table.isOver && !_endPlayed) {
      _endPlayed = true;
      playSfx(g.winners.contains(me) ? Sfx.win : Sfx.lose);
      Stats.instance.recordGame(
        mode: widget.mode.id,
        won: g.winners.contains(me),
        online: online,
      );
    }
    setState(() {});
  }

  Future<void> _menu() async {
    if (!online) table.pause();
    final action = await showPartyMenu(context, widget.mode, online: online);
    if (!mounted) return;
    switch (action) {
      case 'guide':
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => GuideScreen(mode: widget.mode)),
        );
        if (mounted && !online) table.unpause();
      case 'restart':
        table.dispose();
        setState(_newGame);
      case 'quit':
        Navigator.pop(context);
      case 'leave' || 'stop':
        if (await confirmOnlineQuit(context, action!) && mounted) {
          Navigator.pop(context);
        }
      default:
        if (!online) table.unpause();
    }
  }

  // ------------------------------------------------------------- human

  void _chooseCall(HoldCall call) {
    HapticFeedback.selectionClick();
    playSfx(Sfx.tick);
    setState(() {
      _call = call;
      _callForPlay = table.playId;
    });
  }

  void _pickCard(int index) {
    final call = _call;
    if (call == null || g.current != me || g.phase != HoldPhase.call) return;
    HapticFeedback.lightImpact();
    playSfx(Sfx.card);
    table.place(me, call, index);
  }

  void _press(int seat) {
    HapticFeedback.heavyImpact();
    table.press(seat);
  }

  // ------------------------------------------------------------------- UI

  bool get _myTurn => g.current == me && g.phase == HoldPhase.call;

  String get _status {
    final last = g.last;
    switch (g.phase) {
      case HoldPhase.race:
        final i = g.presses.indexOf(me);
        return i >= 0
            ? t('You pressed #{n}', {'n': i + 1})
            : t('MATCH! Press HOLD!');
      case HoldPhase.over:
        return '';
      case HoldPhase.call:
        if (_myTurn) {
          return _call == null
              ? (g.guess == HoldGuess.number
                    ? t('1 · Call a number')
                    : t('1 · Call a color'))
              : t('2 · Pick one of your cards (called {call})', {
                  'call': _call!.label,
                });
        }
        if (last != null && !last.match) {
          return t('No match — the box keeps {n}', {'n': g.box.length});
        }
        return t("{a}'s turn…", {'a': g.players[g.current].name});
    }
  }

  @override
  Widget build(BuildContext context) {
    final race = g.phase == HoldPhase.race;
    return PartyScaffold(
      mode: widget.mode,
      subtitle:
          '${g.guess == HoldGuess.number ? t('Guess the number') : t('Guess the color')} · '
          '${online ? OnlineSession.instance.statusLabel : widget.difficulty.label}',
      accent: race ? gold : Palette.brand,
      onMenu: _menu,
      child: Stack(
        children: [
          Column(
            children: [
              _opponents(),
              Expanded(child: _table()),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                child: Text(
                  _status,
                  style: font(
                    15,
                    weight: 600,
                    color: race ? gold : Palette.text,
                  ),
                ),
              ),
              if (_myTurn && _call == null) _callPanel(),
              _holdButton(race),
              _hand(),
            ],
          ),
          if (g.phase == HoldPhase.over) Positioned.fill(child: _results()),
        ],
      ),
    );
  }

  Widget _opponents() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      child: Row(
        children: [
          for (final p in g.players.where((p) => !p.isHuman))
            Expanded(child: _seat(p)),
        ],
      ),
    );
  }

  Widget _seat(HoldPlayer p) {
    final turn = g.current == p.seat && g.phase == HoldPhase.call;
    final press = g.presses.indexOf(p.seat);
    return Column(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            SeatAvatar(seat: p.seat, name: p.name, active: turn),
            Positioned(
              right: -6,
              bottom: -2,
              child: _CountBadge(count: p.hand.length),
            ),
            if (turn)
              const Positioned(right: -16, top: -4, child: ThinkingDots()),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          p.name,
          style: font(
            13,
            weight: 600,
            color: turn ? Palette.text : Palette.muted,
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 22,
          child: g.phase == HoldPhase.race && press >= 0
              ? PartyChip('#${press + 1}', color: const Color(0xFFE09A00))
              : null,
        ),
      ],
    );
  }

  Widget _table() {
    final last = g.last;
    final race = g.phase == HoldPhase.race;
    return Stack(
      alignment: Alignment.center,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(width: 132, child: _boxPile()),
            const SizedBox(width: 18),
            SizedBox(
              width: 132,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      last == null
                          ? t('No card yet')
                          : t('{a} called {call}', {
                              'a': g.players[last.seat].name,
                              'call': last.call.label,
                            }),
                      style: font(14, weight: 650, color: Palette.muted),
                    ),
                  ),
                  const SizedBox(height: 8),
                  last == null
                      ? SizedBox(width: 84, height: 84 * cardAspect)
                      : TweenAnimationBuilder<double>(
                          key: ValueKey(table.playId),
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
                            width: 84,
                            face: last.card.light,
                            glow: race ? gold : null,
                          ),
                        ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 22,
                    child: last == null
                        ? null
                        : PartyChip(
                            last.match ? t('MATCH') : t('NO MATCH'),
                            color: last.match
                                ? const Color(0xFFE09A00)
                                : const Color(0xFF3A3F4A),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
        Align(
          alignment: const Alignment(0, -0.98),
          child: TableBannerView(banner: _banner),
        ),
      ],
    );
  }

  Widget _boxPile() {
    final n = g.box.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(t('Box'), style: font(14, weight: 650, color: Palette.muted)),
        const SizedBox(height: 8),
        SizedBox(
          width: 84,
          height: 84 * cardAspect,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (n == 0)
                Container(
                  width: 70,
                  height: 70 * cardAspect,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Palette.text.withValues(alpha: 0.18),
                      width: 2,
                    ),
                  ),
                ),
              for (var i = 0; i < min(n, 5); i++)
                Transform.translate(
                  offset: Offset((i - 2) * 2.5, -i * 2.0),
                  child: Transform.rotate(
                    angle: (i.isEven ? -1 : 1) * 0.06 * i,
                    child: const PlayingCard(width: 64),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '${tn(n, '1 card', '{n} cards')} · '
            '${t('stock {n}', {'n': g.stock.length})}',
            style: font(13, weight: 600, color: Palette.muted),
          ),
        ),
      ],
    );
  }

  Widget _callPanel() {
    Widget chip(String label, Color color, Color fg, HoldCall call) => Padding(
      padding: const EdgeInsets.all(3),
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _chooseCall(call),
          child: SizedBox(
            width: g.guess == HoldGuess.number ? 54 : 76,
            height: 44,
            child: Center(
              child: Text(label, style: font(18, weight: 700, color: fg)),
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Wrap(
        alignment: WrapAlignment.center,
        children: g.guess == HoldGuess.number
            ? [
                for (var v = 0; v <= 9; v++)
                  chip(
                    '$v',
                    Palette.surfaceHigh,
                    Palette.text,
                    HoldCall.number(v),
                  ),
              ]
            : [
                for (final c in CardColor.light)
                  chip(
                    c.label,
                    Palette.of(c),
                    Palette.onColor(c),
                    HoldCall.color(c),
                  ),
              ],
      ),
    );
  }

  Widget _holdButton(bool race) {
    final live = race
        ? !g.presses.contains(me)
        : g.phase == HoldPhase.call && g.box.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: _Pulse(
        active: race && live,
        child: SizedBox(
          width: double.infinity,
          height: 60,
          child: FilledButton(
            onPressed: live ? () => _press(me) : null,
            style: FilledButton.styleFrom(
              backgroundColor: race ? Palette.brand : const Color(0xFF5C2520),
              foregroundColor: Colors.white,
              disabledBackgroundColor: Palette.surfaceHigh,
              disabledForegroundColor: Palette.muted,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.back_hand_rounded),
                const SizedBox(width: 10),
                Text(
                  t('HOLD CARD'),
                  style: font(
                    20,
                    weight: 700,
                    color: live ? Colors.white : Palette.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Your cards, face down: you never see what you are putting in the box.
  Widget _hand() {
    final n = g.players[me].hand.length;
    final canPick = _myTurn && _call != null;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        const cardW = 58.0;
        const pad = 14.0;
        final step = n > 1
            ? max(18.0, min(cardW * 0.75, (w - pad * 2 - cardW) / (n - 1)))
            : 0.0;
        final total = n == 0 ? 0.0 : cardW + step * (n - 1);
        final scroll = total + pad * 2 > w;
        final start = scroll ? pad : (w - total) / 2;
        final stack = SizedBox(
          width: scroll ? total + pad * 2 : w,
          height: cardW * cardAspect + 16,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (var i = 0; i < n; i++)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  left: start + i * step,
                  top: canPick ? 0 : 12,
                  child: GestureDetector(
                    onTap: () => _pickCard(i),
                    child: PlayingCard(
                      width: cardW,
                      glow: canPick
                          ? Colors.white.withValues(alpha: 0.3)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        );
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: scroll
              ? SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: stack,
                )
              : stack,
        );
      },
    );
  }

  Widget _results() {
    final winners = g.winners;
    final won = winners.contains(me);
    final names = winners.map((s) => g.players[s].name).toList();
    final title = won
        ? (winners.length > 1 ? t('You tie for the win!') : t('You win!'))
        : names.length > 1
        ? t('{a} win', {'a': names.join(' & ')})
        : t('{a} wins', {'a': names.first});
    final rows = List.of(g.players)
      ..sort((a, b) => a.hand.length.compareTo(b.hand.length));
    return PartyResults(
      title: title,
      subtitle: t('First to empty their hand'),
      won: won,
      rows: [
        for (final p in rows)
          ResultRow(
            p.seat,
            p.name,
            t('{n} left', {'n': p.hand.length}),
            winner: winners.contains(p.seat),
          ),
      ],
      onAgain: online
          ? null
          : () {
              table.dispose();
              setState(_newGame);
            },
      onRematch: widget.onRematch,
      onMenu: () => Navigator.pop(context),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final hot = count <= 2;
    return Container(
      constraints: const BoxConstraints(minWidth: 24),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: hot ? Palette.brand : Palette.cardWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Palette.ink, width: 2),
      ),
      child: Text(
        '$count',
        textAlign: TextAlign.center,
        style: font(
          12,
          weight: 700,
          color: hot ? Colors.white : Palette.cardInk,
        ),
      ),
    );
  }
}

/// Gently pulses its child while [active].
class _Pulse extends StatefulWidget {
  const _Pulse({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_Pulse old) {
    super.didUpdateWidget(old);
    if (widget.active && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!widget.active && _c.isAnimating) {
      _c
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: Tween(
        begin: 1.0,
        end: 1.05,
      ).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
      child: widget.child,
    );
  }
}
