import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:last_card_core/hold_card.dart';
import 'package:last_card_core/i18n.dart';
import 'package:last_card_core/modes.dart';
import 'package:last_card_core/protocol.dart';
import 'package:last_card_core/rules.dart';
import 'package:last_card_core/table.dart' show TableNote;

import '../ui/exact_score_screen.dart';
import '../ui/game_controller.dart';
import '../ui/game_screen.dart';
import '../ui/guide_screen.dart';
import '../ui/hold_card_screen.dart';
import '../ui/mode_screen.dart' show customRuleRows;
import '../ui/party_widgets.dart';
import '../ui/theme.dart';
import 'browser.dart';
import 'online_tables.dart';
import 'reactions.dart';
import 'watch_screen.dart';
import 'session.dart';

OnlineSession get _session => OnlineSession.instance;

/// Modes available online: all of them.
List<GameMode> get onlineModes => gameModes;

GameMode modeById(String? id) =>
    gameModes.firstWhere((m) => m.id == id, orElse: () => gameModes.first);

/// Create or join a room.
class OnlineHomeScreen extends StatefulWidget {
  const OnlineHomeScreen({super.key, this.joinCode});

  /// "ROOMID-PASSWORD" from an invite link, joined right away.
  final String? joinCode;

  @override
  State<OnlineHomeScreen> createState() => _OnlineHomeScreenState();
}

class _OnlineHomeScreenState extends State<OnlineHomeScreen> {
  final _room = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  String _quickMode = 'classic';
  String? _error;

  @override
  void initState() {
    super.initState();
    final code = widget.joinCode;
    if (code != null && code.contains('-')) {
      final i = code.indexOf('-');
      _room.text = code.substring(0, i);
      _pass.text = code.substring(i + 1);
      WidgetsBinding.instance.addPostFrameCallback((_) => _join());
    }
  }

  @override
  void dispose() {
    _room.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final problem = await action();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = problem;
    });
    if (problem == null) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const LobbyScreen()),
      );
    }
  }

  void _create() => _run(_session.create);
  void _quick() => _run(() => _session.quick(_quickMode));

  Future<void> _pickQuickMode() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _ModePicker(current: _quickMode, custom: false),
    );
    if (picked != null) setState(() => _quickMode = picked);
  }

  void _join() => _run(() async {
    final problem = await _session.join(_room.text, _pass.text);
    // A saved room that is gone (expired): do not offer it again.
    if (problem != null &&
        _session.errorKey == 'Wrong room ID or password' &&
        _session.saved?.$1 == _room.text.trim().toUpperCase()) {
      _session.forgetSaved();
    }
    return problem;
  });

  @override
  Widget build(BuildContext context) {
    final saved = _session.saved;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Palette.ink,
        surfaceTintColor: Colors.transparent,
        title: Text(t('Play online'), style: font(19, weight: 650)),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Text(
            t(
              'No account needed. Create a room, share the link, and play with friends.',
            ),
            style: font(15, color: Palette.muted, height: 1.4),
          ),
          const SizedBox(height: 20),
          if (saved != null && widget.joinCode == null) ...[
            _Card(
              child: Row(
                children: [
                  Icon(Icons.history_rounded, color: Palette.muted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      t('Back to room {room}', {'room': saved.$1}),
                      style: font(16, weight: 600),
                    ),
                  ),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() => _session.join(saved.$1, saved.$2)),
                    child: Text(t('Rejoin')),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t('Quick Match'), style: font(18, weight: 650)),
                const SizedBox(height: 4),
                Text(
                  t(
                    'Play with anyone who is looking. Bots fill the empty seats after 20 seconds.',
                  ),
                  style: font(14, color: Palette.muted),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickQuickMode,
                  icon: Icon(modeIcon(_quickMode)),
                  label: Text(
                    t('Mode: {mode}', {'mode': modeById(_quickMode).name}),
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _busy ? null : _quick,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2EA358),
                  ),
                  icon: const Icon(Icons.bolt_rounded),
                  label: Text(t('Find a match')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t('Create a room'), style: font(18, weight: 650)),
                const SizedBox(height: 4),
                Text(
                  t('You get a room ID, a password and a link to share.'),
                  style: font(14, color: Palette.muted),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _busy ? null : _create,
                  icon: const Icon(Icons.add_rounded),
                  label: Text(t('Create room')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t('Join a room'), style: font(18, weight: 650)),
                const SizedBox(height: 12),
                TextField(
                  controller: _room,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: t('Room ID'),
                    border: const OutlineInputBorder(),
                  ),
                  inputFormatters: [LengthLimitingTextInputFormatter(6)],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _pass,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: t('Password'),
                    border: const OutlineInputBorder(),
                  ),
                  inputFormatters: [LengthLimitingTextInputFormatter(4)],
                  onSubmitted: (_) => _join(),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _join,
                  icon: const Icon(Icons.login_rounded),
                  label: Text(t('Join room')),
                ),
                const SizedBox(height: 6),
                // This screen as the TV: watch without playing.
                TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => WatchScreen(
                              code: '${_room.text.trim()}-${_pass.text.trim()}',
                            ),
                          ),
                        ),
                  icon: const Icon(Icons.tv_rounded),
                  label: Text(t('Watch on this screen')),
                ),
              ],
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: 20),
            const Center(child: CircularProgressIndicator()),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: font(15, weight: 600, color: Palette.warn),
            ),
          ],
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Palette.surface,
        borderRadius: BorderRadius.circular(22),
      ),
      child: child,
    );
  }
}

// ---------------------------------------------------------------- lobby

class LobbyScreen extends StatefulWidget {
  const LobbyScreen({super.key});

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> with WidgetsBindingObserver {
  int _seenError = _session.errorId;
  int? _shownMatch;
  bool _inMatch = false;
  bool _hadRoom = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session.addListener(_onSession);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onSession());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session.removeListener(_onSession);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _session.wake();
  }

  void _onSession() {
    if (!mounted) return;
    if (_session.errorId != _seenError) {
      _seenError = _session.errorId;
      final text = _session.error;
      if (text != null && !_inMatch) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(text)));
      }
    }
    if (_session.room == null) {
      // Left the room (or it was closed): back to the online menu.
      if (_hadRoom && Navigator.of(context).canPop()) {
        _hadRoom = false; // Pop once, even if more updates arrive.
        Navigator.of(context).pop();
      }
      return;
    }
    _hadRoom = true;
    final room = _session.room!;
    final match = _session.match;
    final playing = room['playing'] == true;
    final mine = (room['members'] as List).any(
      (m) => m['id'] == _session.myId && m['playing'] == true,
    );
    // Watchers follow each new match on the TV view.
    if (playing &&
        !mine &&
        _session.watchOnly &&
        room['matchId'] != _shownMatch &&
        !_inMatch) {
      _shownMatch = room['matchId'] as int?;
      _openWatch();
    }
    if (playing &&
        mine &&
        match != null &&
        match['id'] == room['matchId'] &&
        match['id'] != _shownMatch &&
        !_inMatch) {
      _shownMatch = match['id'] as int;
      _inMatch = true;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const OnlineMatchScreen()),
      ).then((_) {
        _inMatch = false;
        // A next match may have started while that screen was closing.
        if (mounted) _onSession();
      });
    }
    setState(() {});
  }

  Future<void> _share() async {
    final link = _session.inviteLink;
    final shared = await shareLink(
      title: t('Last Card'),
      text: t('Join my Last Card room {room} (password {pass}):', {
        'room': _session.roomId,
        'pass': _session.password,
      }),
      url: link,
    );
    if (shared || !mounted) return;
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t('Invite link copied — paste it in WhatsApp'))),
    );
  }

  Future<void> _rename(String current) async {
    final controller = TextEditingController(text: current);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('Your nickname'), style: font(20, weight: 650)),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 16,
          decoration: const InputDecoration(border: OutlineInputBorder()),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(t('Save')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name != null && name.trim() != current) _session.setNick(name.trim());
  }

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('Leave the room?'), style: font(20, weight: 650)),
        content: Text(
          t(
            t(
              'Your points stay with the room. A bot takes your seat if a match is running.',
            ),
          ),
          style: font(15, color: Palette.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t('Stay')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t('Leave')),
          ),
        ],
      ),
    );
    if (ok == true) _session.leave();
  }

  /// The running match on the TV view, without leaving the room.
  void _openWatch() {
    if (_inMatch) return;
    _inMatch = true;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const WatchScreen.fromLobby()),
    ).then((_) {
      _inMatch = false;
      if (mounted) _onSession();
    });
  }

  @override
  Widget build(BuildContext context) {
    final room = _session.room;
    if (room == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final members = (room['members'] as List).cast<Map<String, dynamic>>();
    final host = _session.isHost;
    final playing = room['playing'] == true;
    final finished = room['finished'] == true;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Palette.ink,
          surfaceTintColor: Colors.transparent,
          automaticallyImplyLeading: false,
          title: Text(
            t('Room {room}', {'room': room['id']}),
            style: font(19, weight: 650),
          ),
          actions: [
            if (!_session.connected)
              Padding(
                padding: EdgeInsets.only(right: 8),
                child: PartyChip(
                  t('RECONNECTING'),
                  color: const Color(0xFF9B2A21),
                ),
              ),
            IconButton(
              tooltip: t('Leave room'),
              onPressed: _leave,
              icon: const Icon(Icons.logout_rounded),
            ),
          ],
        ),
        body: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            if (finished) ...[
              _FinalScore(members: members),
              const SizedBox(height: 14),
            ],
            if (room['interrupted'] case final String mode) ...[
              _Card(
                child: Row(
                  children: [
                    const Icon(Icons.restart_alt_rounded),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        t(
                          'The game server restarted, so the {mode} match was stopped and not scored. Start it again when ready.',
                          {'mode': mode},
                        ),
                        style: font(15, weight: 600),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            _InviteCard(room: room, onShare: _share),
            const SizedBox(height: 14),
            _Players(
              members: members,
              me: _session.myId,
              host: room['host'] as String?,
              onRename: _rename,
            ),
            const SizedBox(height: 14),
            if (room['quickInMs'] != null)
              _QuickWait(
                ms: room['quickInMs'] as int,
                people: members.where((m) => m['online'] == true).length,
                host: host,
                mode: modeById((room['setup'] as Map)['mode'] as String?).name,
              )
            else if (playing && !_inMatch)
              _Card(
                child: Row(
                  children: [
                    const Icon(Icons.sports_esports_rounded),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        members.any(
                              (m) =>
                                  m['id'] == _session.myId &&
                                  m['playing'] == true,
                            )
                            ? t('Your match is running')
                            : _session.watchOnly
                            ? t('A match is running')
                            : t('A match is running — you join the next one'),
                        style: font(15, weight: 600),
                      ),
                    ),
                    if (members.any(
                      (m) => m['id'] == _session.myId && m['playing'] == true,
                    ))
                      FilledButton(
                        onPressed: () {
                          _shownMatch = null;
                          _onSession();
                        },
                        child: Text(t('Open')),
                      )
                    else
                      FilledButton.icon(
                        onPressed: _openWatch,
                        icon: const Icon(Icons.tv_rounded, size: 18),
                        label: Text(t('Watch')),
                      ),
                    if (host && !_session.isDaily) ...[
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: t('Stop match for everyone'),
                        color: Palette.warn,
                        onPressed: () => confirmOnlineQuit(context, 'stop'),
                        icon: const Icon(Icons.stop_circle_outlined),
                      ),
                    ],
                  ],
                ),
              )
            else
              _SetupCard(
                room: room,
                host: host,
                players: members
                    .where((m) => m['online'] == true && m['watchOnly'] != true)
                    .length,
              ),
            const SizedBox(height: 14),
            _Card(
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.tv_rounded),
                title: Text(t('Watch only'), style: font(16, weight: 650)),
                subtitle: Text(
                  t('Sit out the matches and follow them like on a TV.'),
                  style: font(13, color: Palette.muted),
                ),
                value: _session.watchOnly,
                onChanged: _session.setWatchOnly,
              ),
            ),
            const SizedBox(height: 14),
            _Scoreboard(room: room, members: members),
            if (host && (room['history'] as List).isNotEmpty && !finished) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _session.endSession,
                icon: const Icon(Icons.flag_rounded),
                label: Text(t('Show final score')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InviteCard extends StatelessWidget {
  const _InviteCard({required this.room, required this.onShare});

  final Map<String, dynamic> room;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    Widget code(String label, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: font(12, weight: 600, color: Palette.muted)),
          SelectableText(
            value,
            style: font(24, weight: 700).copyWith(letterSpacing: 2),
          ),
        ],
      ),
    );
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              code(t('ROOM ID'), room['id'] as String),
              code(t('PASSWORD'), room['pass'] as String),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: onShare,
            icon: const Icon(Icons.share_rounded),
            label: Text(t('Invite friends')),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _showTv(context),
            icon: const Icon(Icons.tv_rounded),
            label: Text(
              (room['watching'] as int? ?? 0) > 0
                  ? t('Show on a TV · {n} watching', {'n': room['watching']})
                  : t('Show on a TV'),
            ),
          ),
        ],
      ),
    );
  }

  /// How to put the game on a TV: open the watch link in its browser.
  Future<void> _showTv(BuildContext context) => showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(t('Show on a TV'), style: font(20, weight: 650)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t(
              "Open this address in the TV's or computer's browser. Everyone sees the table and the scores; nobody's cards are shown.",
            ),
            style: font(15, color: Palette.muted, height: 1.4),
          ),
          const SizedBox(height: 14),
          SelectableText(_session.watchAddress, style: font(18, weight: 700)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: Text(t('Close')),
        ),
        TextButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: _session.watchLink));
            if (!dialog.mounted || !context.mounted) return;
            Navigator.pop(dialog);
            _copied(context);
          },
          icon: const Icon(Icons.copy_rounded, size: 18),
          label: Text(t('Copy link')),
        ),
        FilledButton.icon(
          onPressed: () async {
            final link = _session.watchLink;
            final shared = await shareLink(
              title: t('Last Card'),
              text: t('Watch our Last Card game live:'),
              url: link,
            );
            if (!shared) await Clipboard.setData(ClipboardData(text: link));
            if (!dialog.mounted || !context.mounted) return;
            Navigator.pop(dialog);
            if (!shared) _copied(context);
          },
          icon: const Icon(Icons.share_rounded, size: 18),
          label: Text(t('Share')),
        ),
      ],
    ),
  );

  void _copied(BuildContext context) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t('Watch link copied'))));
}

class _Players extends StatelessWidget {
  const _Players({
    required this.members,
    required this.me,
    required this.host,
    required this.onRename,
  });

  final List<Map<String, dynamic>> members;
  final String? me;
  final String? host;
  final void Function(String current) onRename;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t('Players · {n}/6', {'n': members.length}),
            style: font(18, weight: 650),
          ),
          const SizedBox(height: 8),
          for (final (i, m) in members.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Opacity(
                    opacity: m['online'] == true ? 1 : 0.4,
                    child: SeatAvatar(
                      seat: i,
                      color: m['color'] as int?,
                      name: m['name'] as String,
                      size: 34,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            m['name'] as String,
                            overflow: TextOverflow.ellipsis,
                            style: font(
                              16,
                              weight: m['id'] == me ? 700 : 550,
                              color: m['online'] == true
                                  ? Palette.text
                                  : Palette.muted,
                            ),
                          ),
                        ),
                        if (m['id'] == host) ...[
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.workspace_premium_rounded,
                            size: 18,
                            color: Color(0xFFF4B620),
                          ),
                        ],
                        if (m['id'] == me) ...[
                          const SizedBox(width: 6),
                          PartyChip(t('YOU'), color: const Color(0xFF2475D6)),
                        ],
                        if (m['watchOnly'] == true) ...[
                          const SizedBox(width: 6),
                          Tooltip(
                            message: t('Watching only'),
                            child: Icon(
                              Icons.tv_rounded,
                              size: 18,
                              color: Palette.muted,
                            ),
                          ),
                        ],
                        if (m['online'] != true) ...[
                          const SizedBox(width: 6),
                          Text(
                            t('offline'),
                            style: font(12, color: Palette.muted),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Text('${m['points']} pts', style: font(14, weight: 650)),
                  if (m['id'] == me)
                    IconButton(
                      tooltip: t('Change nickname'),
                      onPressed: () => onRename(m['name'] as String),
                      icon: const Icon(Icons.edit_rounded, size: 20),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Quick Match: waiting for more people, with the countdown to bots.
class _QuickWait extends StatefulWidget {
  const _QuickWait({
    required this.ms,
    required this.people,
    required this.host,
    required this.mode,
  });

  /// Time left when the room was last updated.
  final int ms;
  final String mode;
  final int people;
  final bool host;

  @override
  State<_QuickWait> createState() => _QuickWaitState();
}

class _QuickWaitState extends State<_QuickWait> {
  late DateTime _end = DateTime.now().add(Duration(milliseconds: widget.ms));
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => setState(() {}),
    );
  }

  @override
  void didUpdateWidget(_QuickWait old) {
    super.didUpdateWidget(old);
    if (old.ms != widget.ms) {
      _end = DateTime.now().add(Duration(milliseconds: widget.ms));
    }
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = max(
      0,
      (_end.difference(DateTime.now()).inMilliseconds / 1000).ceil(),
    );
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  t('Finding players… {n}/{max}', {
                    'n': widget.people,
                    'max': quickSeats,
                  }),
                  style: font(18, weight: 650),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            t('{mode} starts in {s}s. Bots take the empty seats.', {
              'mode': widget.mode,
              's': left,
            }),
            style: font(14, color: Palette.muted),
          ),
          if (widget.host) ...[
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _session.start,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(t('Start now')),
            ),
          ],
        ],
      ),
    );
  }
}

/// Seats at a Quick Match table (matches the server's quickSize).
const quickSeats = 4;

class _SetupCard extends StatelessWidget {
  const _SetupCard({
    required this.room,
    required this.host,
    required this.players,
  });

  final Map<String, dynamic> room;
  final bool host;
  final int players;

  @override
  Widget build(BuildContext context) {
    final setup = room['setup'] as Map<String, dynamic>;
    final mode = modeById(setup['mode'] as String?);
    final bots = setup['bots'] as int;
    final difficulty = Difficulty.values[setup['difficulty'] as int];
    final custom = mode.isCustom
        ? rulesFromJson(setup['custom'] as Map<String, dynamic>)
        : null;
    void set(Map<String, Object?> change) => _session.setup(change);

    Widget row(String label, Widget child) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(width: 78, child: Text(label, style: font(15, weight: 600))),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(fit: BoxFit.scaleDown, child: child),
            ),
          ),
        ],
      ),
    );

    Widget segments<T>(
      List<T> values,
      T selected,
      String Function(T) label,
      void Function(T) onTap,
    ) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final v in values)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: ChoiceChip(
              label: Text(label(v)),
              selected: v == selected,
              onSelected: host ? (_) => onTap(v) : null,
            ),
          ),
      ],
    );

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            host ? t('Next match') : t('Next match (host decides)'),
            style: font(18, weight: 650),
          ),
          const SizedBox(height: 8),
          Material(
            color: Palette.surfaceHigh,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: host
                  ? () async {
                      final picked = await showModalBottomSheet<String>(
                        context: context,
                        isScrollControlled: true,
                        builder: (context) => _ModePicker(current: mode.id),
                      );
                      if (picked != null) set({'mode': picked});
                    }
                  : null,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Palette.of(mode.accent),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(modeIcon(mode.id), color: Colors.white),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(mode.name, style: font(16, weight: 650)),
                          Text(
                            t(mode.tagline),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: font(13, color: Palette.muted),
                          ),
                        ],
                      ),
                    ),
                    if (host) const Icon(Icons.expand_more_rounded),
                  ],
                ),
              ),
            ),
          ),
          row(
            t('Bots'),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: host && bots > 0
                      ? () => set({'bots': bots - 1})
                      : null,
                  icon: const Icon(Icons.remove_rounded),
                ),
                Text('$bots', style: font(18, weight: 700)),
                IconButton(
                  onPressed: host && bots < 5
                      ? () => set({'bots': bots + 1})
                      : null,
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
          ),
          if (bots > 0)
            row(
              t('Bot level'),
              segments(
                Difficulty.values,
                difficulty,
                (d) => d.label,
                (d) => set({'difficulty': d.index}),
              ),
            ),
          if (mode.kind == GameKind.exactScore)
            row(
              t('Target'),
              segments(
                const [0, 20, 30, 40, 50],
                setup['target'] as int,
                (v) => v == 0 ? t('Random') : '$v',
                (v) => set({'target': v}),
              ),
            ),
          if (mode.isCustom) ...[
            if (custom!.format == MatchFormat.points)
              row(
                t('Target'),
                segments(
                  const [250, 500, 1000],
                  custom.targetScore,
                  (v) => '$v',
                  (v) => set({
                    'custom': rulesToJson(custom.copyWith(targetScore: v)),
                  }),
                ),
              ),
            ..._customRules(custom, host),
          ],
          if (mode.kind == GameKind.holdCard)
            row(
              t('Guess'),
              segments(
                HoldGuess.values,
                HoldGuess.values[setup['guess'] as int],
                (g) => g.label,
                (g) => set({'guess': g.index}),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            tn(
              players + bots,
              '1 player at the table',
              '{n} players at the table',
            ),
            textAlign: TextAlign.center,
            style: font(13, color: Palette.muted),
          ),
          const SizedBox(height: 10),
          if (host)
            FilledButton.icon(
              onPressed: _session.start,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(t('Start {mode}', {'mode': mode.name})),
            )
          else
            Text(
              t('Waiting for the host to start…'),
              textAlign: TextAlign.center,
              style: font(15, weight: 600, color: Palette.muted),
            ),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => GuideScreen(mode: mode)),
            ),
            icon: const Icon(Icons.menu_book_rounded, size: 18),
            label: Text(t('How to play {mode}', {'mode': mode.name})),
          ),
        ],
      ),
    );
  }
}

/// Custom mode: the host edits the rules; everyone else sees them.
List<Widget> _customRules(RuleSet rules, bool host) {
  void set(RuleSet r) => _session.setup({'custom': rulesToJson(r)});
  return [
    const SizedBox(height: 4),
    IgnorePointer(
      ignoring: !host,
      child: Column(children: [...customRuleRows(rules, host ? set : null)]),
    ),
  ];
}

class _ModePicker extends StatelessWidget {
  const _ModePicker({required this.current, this.custom = true});

  final String current;

  /// Whether Custom is offered (not for Quick Match).
  final bool custom;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text(t('Choose a mode'), style: font(22, weight: 700)),
          const SizedBox(height: 10),
          for (final m in onlineModes)
            if (custom || !m.isCustom)
              ListTile(
                selected: m.id == current,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: Palette.of(m.accent),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(modeIcon(m.id), color: Colors.white, size: 20),
                ),
                title: Text(m.name, style: font(16, weight: 650)),
                subtitle: Text(
                  t(m.tagline),
                  style: font(13, color: Palette.muted),
                ),
                onTap: () => Navigator.pop(context, m.id),
              ),
        ],
      ),
    );
  }
}

class _Scoreboard extends StatelessWidget {
  const _Scoreboard({required this.room, required this.members});

  final Map<String, dynamic> room;
  final List<Map<String, dynamic>> members;

  @override
  Widget build(BuildContext context) {
    final history = (room['history'] as List).cast<Map<String, dynamic>>();
    final ranked = List.of(members)
      ..sort((a, b) => (b['points'] as int).compareTo(a['points'] as int));
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t('Scoreboard'), style: font(18, weight: 650)),
          const SizedBox(height: 4),
          Text(
            t('1st 10 · 2nd 6 · 3rd 3 · others 1 point per match'),
            style: font(12.5, color: Palette.muted),
          ),
          const SizedBox(height: 10),
          if (history.isEmpty)
            Text(
              t('No matches yet. Points add up over every mode you play.'),
              style: font(14, color: Palette.muted),
            )
          else ...[
            for (final (i, m) in ranked.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    SizedBox(
                      width: 26,
                      child: Text('${i + 1}.', style: font(15, weight: 700)),
                    ),
                    Expanded(
                      child: Text(
                        m['name'] as String,
                        style: font(15, weight: 600),
                      ),
                    ),
                    Text('${m['points']} pts', style: font(15, weight: 700)),
                  ],
                ),
              ),
            Divider(height: 24, color: Palette.line),
            for (final (i, h) in history.reversed.indexed)
              _MatchRow(number: history.length - i, record: h),
          ],
        ],
      ),
    );
  }
}

class _MatchRow extends StatelessWidget {
  const _MatchRow({required this.number, required this.record});

  final int number;
  final Map<String, dynamic> record;

  @override
  Widget build(BuildContext context) {
    final ranks = (record['ranks'] as List).cast<Map<String, dynamic>>();
    final winners = ranks
        .where((r) => r['place'] == 1)
        .map((r) => r['name'])
        .join(' & ');
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text('#$number ${record['mode']}', style: font(15, weight: 650)),
        subtitle: Text(
          '🏆 $winners · +${ranks.first['points']}',
          style: font(13, color: Palette.muted),
        ),
        children: [
          for (final r in ranks)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  SizedBox(
                    width: 30,
                    child: Text('${r['place']}', style: font(14, weight: 650)),
                  ),
                  Expanded(
                    child: Text(
                      r['name'] as String,
                      style: font(
                        14,
                        color: r['bot'] == true ? Palette.muted : Palette.text,
                      ),
                    ),
                  ),
                  Text('+${r['points']}', style: font(14, weight: 650)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _FinalScore extends StatelessWidget {
  const _FinalScore({required this.members});

  final List<Map<String, dynamic>> members;

  @override
  Widget build(BuildContext context) {
    final ranked = List.of(members)
      ..sort((a, b) => (b['points'] as int).compareTo(a['points'] as int));
    const medals = [Color(0xFFF4B620), Color(0xFFB8C0CC), Color(0xFFCD7F4A)];
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Palette.dark ? const Color(0xFF3A2A10) : const Color(0xFFFFF0CC),
            Palette.surface,
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFF6B5420)),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.emoji_events_rounded,
            size: 44,
            color: Color(0xFFF4B620),
          ),
          const SizedBox(height: 6),
          Text(t('Final score'), style: font(24, weight: 700)),
          const SizedBox(height: 12),
          for (final (i, m) in ranked.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(
                    i < 3 ? Icons.military_tech_rounded : Icons.circle,
                    size: i < 3 ? 24 : 8,
                    color: i < 3 ? medals[i] : Palette.muted,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      m['name'] as String,
                      style: font(i == 0 ? 18 : 16, weight: i == 0 ? 700 : 600),
                    ),
                  ),
                  Text('${m['points']} pts', style: font(16, weight: 700)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- match

/// Shows the running online match with the right game screen and feeds it
/// every update from the server.
class OnlineMatchScreen extends StatefulWidget {
  const OnlineMatchScreen({super.key});

  @override
  State<OnlineMatchScreen> createState() => _OnlineMatchScreenState();
}

class _OnlineMatchScreenState extends State<OnlineMatchScreen> {
  GameController? _shed;
  OnlineExactTable? _exact;
  OnlineHoldTable? _hold;
  late final int _matchId;
  late final GameMode _mode;
  int _seenError = _session.errorId;

  /// Last table note already shown (the first update only sets it).
  int _heardNote = -1;

  /// Set once this screen asked to close; later updates must not pop again
  /// (that would close the lobby under it).
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    final m = _session.match!;
    _matchId = m['id'] as int;
    _mode = modeById(m['mode'] as String?);
    seatColorMap = (m['colors'] as List?)?.cast<int>();
    switch (m['kind']) {
      case 'shed':
        _shed = GameController.online(
          mode: _mode,
          match: m,
          send: _session.act,
        );
        final notes = (m['notes'] as List?) ?? const [];
        if (notes.isNotEmpty) _heardNote = (notes.last as Map)['id'] as int;
      case 'exact':
        _exact = OnlineExactTable(m, _session);
      case 'hold':
        _hold = OnlineHoldTable(m, _session);
    }
    _session.addListener(_onSession);
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    seatColorMap = null;
    _shed?.dispose();
    _exact?.dispose();
    _hold?.dispose();
    super.dispose();
  }

  void _onSession() {
    if (!mounted || _closing) return;
    if (_session.errorId != _seenError) {
      _seenError = _session.errorId;
      final text = _session.error;
      if (text != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(text)));
      }
    }
    final m = _session.match;
    if (m != null && m['id'] == _matchId && m['t'] == 'match') {
      if (_shed != null) _announceLeavers(m);
      _shed?.applyRemote(m);
      _exact?.apply(m);
      _hold?.apply(m);
    }
    final room = _session.room;
    // Left the room, or the match is gone (the server restarted mid-match).
    if (room == null || room['matchId'] != _matchId) {
      _closing = true;
      Navigator.of(context).pop();
      return;
    }
    setState(() {});
  }

  /// The shedding table has no note banner: say who left as a snackbar
  /// (party tables show their notes themselves).
  void _announceLeavers(Map<String, dynamic> m) {
    final notes = (m['notes'] as List?) ?? const [];
    final names = [for (final p in _shed!.game.players) p.name];
    for (final raw in notes) {
      final note = TableNote.fromJson(raw as Map<String, dynamic>);
      if (note.id <= _heardNote) continue;
      _heardNote = note.id;
      if (note.title.key != 'leftMatch') continue;
      final text = render(
        note.title,
        Seating(
          name: (s) => s < names.length ? names[s] : '',
          you: (s) => s == 0,
        ),
      );
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
    }
  }

  @override
  Widget build(BuildContext context) {
    // The host can start the same mode again from the results.
    final daily = _session.room?['daily'] == true;
    final rematch = _session.isHost && !daily ? _session.start : null;
    final screen = _shed != null
        ? GameScreen(mode: _mode, controller: _shed, onRematch: rematch)
        : _exact != null
        ? ExactScoreScreen(mode: _mode, table: _exact, onRematch: rematch)
        : HoldCardScreen(mode: _mode, table: _hold, onRematch: rematch);
    // The header says "Reconnecting…" while the connection is down.
    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        screen,
        if (!daily)
          Positioned(
            top: top + 4,
            right: 52,
            child: IconButton(
              tooltip: t('React'),
              onPressed: _pickReaction,
              icon: const Icon(Icons.add_reaction_outlined),
            ),
          ),
        Positioned(
          top: top + 150,
          left: 12,
          right: 12,
          child: IgnorePointer(child: _ReactionBubbles(names: _names)),
        ),
      ],
    );
  }

  /// Member id → nickname, "You" for this player.
  String _names(String id) {
    if (id == _session.myId) return t('You');
    final members = (_session.room?['members'] as List?) ?? const [];
    for (final m in members) {
      if (m['id'] == id) return m['name'] as String;
    }
    return '';
  }

  Future<void> _pickReaction() async {
    final pick = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (var r = 0; r < reactionCount; r++)
                ActionChip(
                  label: Text(
                    reactionText(r),
                    style: font(r < 6 ? 24 : 15, weight: 600),
                  ),
                  onPressed: () => Navigator.pop(context, r),
                ),
            ],
          ),
        ),
      ),
    );
    if (pick != null) _session.react(pick);
  }
}

/// Reactions that just arrived, as short-lived pills.
class _ReactionBubbles extends StatelessWidget {
  const _ReactionBubbles({required this.names});

  final String Function(String id) names;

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
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutBack,
              builder: (context, v, child) => Opacity(
                opacity: v.clamp(0, 1),
                child: Transform.scale(
                  scale: 0.8 + 0.2 * v,
                  alignment: Alignment.centerLeft,
                  child: child,
                ),
              ),
              child: Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Palette.surface,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.25),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${names(r.from)}  ',
                        style: font(13, weight: 650, color: Palette.muted),
                      ),
                      TextSpan(
                        text: reactionText(r.pick),
                        style: font(r.pick < 6 ? 20 : 15, weight: 650),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
