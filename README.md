# Last Card (uno-mobile)

A fast shedding card game for Flutter, played offline against bots.
Original name and artwork; classic "match the color or symbol" mechanics.

## Game modes

| Mode | Summary |
| --- | --- |
| Classic | Standard 108-card deck, one round. |
| Point Race | Round winners score leftover card points; first to 250/500/1000. |
| Stacking | +2 on +2, +4 on +4; the first who can't stack draws the total. |
| Seven-O | 7 swaps hands with a chosen player, 0 rotates every hand. |
| Jump-In | Play an identical card out of turn. |
| Doubles | Play several cards with the same number or symbol in one turn; action effects add up. |
| Draw Until Playable | Keep drawing until a card fits. |
| Merciless | 164-card deck (+6, +10, Skip All, Discard All, Wild Draw Color), escalating stacks, 25-card knockout. |
| Flipside | Two-sided deck; Flip turns every card to its light/dark side. |
| Team 2v2 | You and the bot opposite you share the win. |
| Elimination | Each round the biggest hand is knocked out. |
| Speed | 8-second turn clock; time out = draw 2. |
| Challenge +4 | Bluff a Wild +4 or challenge it (4 for the bluffer, 6 for a wrong challenge). |
| Exact Score (party) | Draw cards to fill your track to a target of 20-50 exactly; a card that goes past it busts; Wild, Skip, Reverse and +2 have special uses. |
| Hold Card (party) | Everyone secretly plays a number card; on a match, race to press HOLD — the slowest takes the box. |
| Custom | Any deck, format and combination of the rules above. |

## Web app (PWA)

The game ships as an installable Progressive Web App, so one web build runs on
Android, iOS and desktop browsers:

- Installable: "Install app" in Chrome/Edge, or Share → "Add to Home Screen" on iOS Safari.
- Works offline after the first visit (`web/sw.js` caches the app shell and the renderer).
- Updates are downloaded in the background and applied the next time the app is opened.
- Portrait, phone-shaped layout; centered on tablets and desktop.

```bash
tool/build_web.sh              # build into build/web for a site served at /
tool/build_web.sh /uno-mobile/ # build for a sub-path, e.g. GitHub Pages
```

Serve `build/web` over HTTPS (service workers need a secure context; `localhost`
is fine for testing). `index.html`, `flutter_bootstrap.js` and `sw.js` should be
served with `Cache-Control: no-cache`.

### Deploying

Production runs on Coolify at https://uno.refandi.my.id; see
[docs/deploy-coolify.md](docs/deploy-coolify.md). CI (`.github/workflows/ci.yml`)
tests every push and deploys green pushes to `main`. To run the production
image locally: `docker build -t uno-mobile . && docker run --rm -p 8080:8080 uno-mobile`,
then open http://localhost:8080.

App icons are rendered from `tool/icon.svg` with `node tool/render_icons.js`
(requires Playwright).

Every mode has an in-app guide (mode page and the `?` button during a game),
plus a shared "How to play" basics page.

## Online play

"Play online with friends" needs no account:

1. One player creates a room and gets a random nickname, a 6-character room
   ID, a 4-digit password and an invite link (`https://<host>/join/ID-PASS`,
   which opens the Android app when it is installed) to share through
   WhatsApp etc.
2. Friends open the link (or type the ID and password). Everyone can pick any
   nickname that nobody else in the room is using.
3. The host picks the mode (any of them, Custom rules included) and optional bots, then
   starts. Every match awards placement points — 1st 10, 2nd 6, 3rd 3,
   others 1 — and the lobby shows each match's winner, the running totals and
   a final score.

The server is authoritative: it runs the same rules code as the app, deals
and keeps every hidden card, and sends each player only what they may see
(seats rotated so everyone sits at the bottom of their own screen). Players
who drop out are reconnected automatically with a saved token; a player who
stays idle on their turn is played for after 25 seconds, and someone who
leaves is replaced by a bot. Rooms are saved to disk, so they survive a
server restart or redeploy, and a running match carries on where it was.

Without friends at hand, **Quick Match** seats you with whoever else is
looking for the same mode; after 20 seconds bots take the empty seats, and the
host can start a rematch when the match is over. During online matches
players can send quick reactions (a fixed set of emoji and phrases, no free
text chat), and the host can start a rematch from the results.

**Watching on a TV**: open `https://<host>/watch/ID-PASS` (or "Show on a
TV" in the lobby) on a TV or computer everyone can see. It follows the room
as a spectator: the top card, whose turn it is, how many cards everyone
holds, what just happened, reactions and the scoreboard — never anyone's
hand. Up to four screens can watch a room.

## More to play

- **Bahasa Indonesia and English**: follows the device, or pick one on the
  home screen. Table messages are sent as keys, so every player reads them in
  their own language.
- **Guided first game**: offered on the first visit and from How to play;
  tips explain what to do at every moment.
- **Daily challenge**: the same seeded Classic deal for everyone each day,
  one try per device, scored by the points left in the opponents' hands, with
  a daily leaderboard (kept for seven days). The game runs on the server like
  an online match, so the server computes every score itself.
- **Stats and achievements**: games, wins, streaks, results per mode and
  twelve achievements, kept on the device.
- **Light and dark** looks, and a [privacy policy](web/privacy.html)
  (served at `/privacy`).

## Project layout

```
packages/last_card_core/  Pure Dart rules shared by app and server
  cards.dart, rules.dart, game.dart, bot.dart, modes.dart
  exact_score.dart, hold_card.dart   Party games
  table.dart, shed_table.dart, party_tables.dart  Runtimes pacing a match
                                                  (bots, races, timeouts)
  protocol.dart            Per-viewer JSON views of every game
server/                    WebSocket room server (shelf); `dart test`
lib/ui/                    Flutter screens (offline play runs locally)
lib/online/                Online session, lobby and match screens
test/                      Engine, protocol, runtime and widget tests
```

## Development

```bash
flutter pub get
flutter analyze
flutter test
flutter run            # device or emulator
(cd server && dart test)   # server tests
(cd server && dart run bin/server.dart)   # local game server on :8081
flutter build apk      # requires the Android SDK
```

Font: Fredoka (SIL Open Font License, `assets/fonts/OFL.txt`).
