# Nyte Lyte's Paladin Toolkit

<img src="docs/logo.png" alt="logo" width="120" align="right">

An all-in-one Paladin addon for **World of Warcraft: Forever**. It replaces a
stack of WeakAuras and PallyPower with one addon, tuned for **Holy,
Protection or Retribution**, with every part switchable per spec.

![Settings](docs/screenshots/settings.webp)

## What it does

- **Spec choice:** Auto (from where your talent points are spent), Holy,
  Protection or Retribution. Each spec has its
  own modules, cooldown bar and frame positions. Switch with `/ptk holy`
  and so on, from the settings panel, or with a keybind. No reload needed.
- **Buff Sentinel:** icons pop up when your Aura or Blessing is missing, or
  about to run out (they pulse with the time left). Also covers Righteous
  Fury as Protection, and your Seal while you're in combat. `/ptk check` and
  ready checks report everything in chat.
- **Seal Tracker:** your active Seal with a draining time bar, which turns red
  in the last 5 seconds in combat. A thin bar under it fills up until your
  next auto-attack. For
  Retribution it also shows your **Echo** stacks as three suns that
  light up (or the plain icon, or a holy crest or one of five other emblems with your choice of weapon), in a frame you can move on its own. Text
  above them says **Switch** at three stacks and **Attack** once you've cast
  another Seal.
- **Cooldown HUD:** a row of your spec's cooldowns with swipes that work in
  combat. It ignores the global cooldown, and dispels only show while you're
  in a group. Edit it with `/ptk cd`.
- **Tank Kit** (Protection): a big Righteous Fury warning, large icons for
  the tanking core, **TAUNT** on Judgement under Seal of Fury, and an Iron
  Creed timer.
- **Blessing Manager**, PallyPower-style:
  - An assignment grid for every paladin in the group, with per-player
    exceptions (right-click a class cell), e.g. Kings instead of Salvation
    on the tank.
  - Auto-suggest (tank-aware when the game reports roles), and syncing
    between paladins who run the addon.
  - Group coverage: who is missing a Blessing from any paladin, and which
    classes nobody covers. Two paladins on the same Aura get flagged.
  - A buff button: **one press casts your assigned Blessing on the next
    person who needs it**: missing first, then about to expire, then (by
    default) the lowest timer, so repeated presses refresh the oldest
    Blessings. It shows the target's class icon and name, and it never
    casts on its own. If another paladin already gave someone your Blessing,
    it gives the next best one instead of overwriting it.
  - After a fight it pulses and lists anyone who now needs a rebuff (they
    died or lost it mid-fight); `/ptk buffs` and ready checks report who's
    missing a Blessing or about to lose it.
- **Profile export/import** as one text string. It's the workaround for the
  beta's settings-reset bug, and a way to share setups.

![Blessing assignments](docs/screenshots/blessing-grid.png)

### How it deals with Forever's combat restrictions

Forever hides most combat information from addons ("secret values"). This
addon follows Blizzard's rules:

- **It never reads what it's not allowed to.** It has no combat log, threat
  meter or enemy tracking, and no rotation advice beyond the Echo text.
- **It never automates chat, whispers or raid marks.** "Announce" in the
  Blessing grid only posts when you click it.
- **Your buffs are hidden in combat,** so the addon keeps what it saw
  before the pull, keeps counting timers down, and follows your own casts,
  which stay visible. Anything worked out this way is marked with `*`.
- **Cooldown swipes are drawn by the game itself**, so they keep working
  in combat.
- **Blessing sync pauses in combat and during boss fights,** and catches
  up afterwards.

## Install

1. Download the latest `NyteLytePaladinToolkit-<version>.zip` from
   [Releases](https://github.com/Nyte-fyre/NyteLytePaladinToolkit/releases).
2. Unzip it into your AddOns folder, so the result is
   `...\Interface\AddOns\NyteLytePaladinToolkit\NyteLytePaladinToolkit.toc`.
   - Beta: `World of Warcraft\_classic_beta_\Interface\AddOns\`
   - Launch: the Forever client's `Interface\AddOns\` folder. The final
     folder name wasn't known yet at the time of writing.
3. Log in on a Paladin and type `/ptk`. On other classes the addon stays
   dormant (no frames, no settings page), so it's safe to leave enabled
   account-wide.

## Commands

| Command | What it does |
|---|---|
| `/ptk` | Open settings (the Paladin tab of the Nyte window; `/nyte` opens it too) |
| `/ptk auto` / `holy` / `prot` / `ret` | Choose the spec mode |
| `/ptk spec` | Show the active spec and what Auto detected |
| `/ptk unlock` / `lock` / `reset` | Move frames, lock them, reset positions for this spec |
| `/ptk check` | Check your Seal, Aura, Blessing and Righteous Fury now |
| `/ptk cd` | List this spec's cooldowns; `add <spell>`, `remove <spell>`, `group <spell>` (show only in a group), `reset` |
| `/ptk bless` | Open the Blessing assignment grid |
| `/ptk buffs` | Who is missing your Blessing, and whose runs out within 10 minutes (also on ready checks) |
| `/ptk sync` | Blessing sync status (what was sent and received, who was heard from), and re-announce yourself |
| `/ptk export` / `import` | Copy your profile as text / paste one in |
| `/ptk stamp` | Switches the stamp of the first Echo stack on or off, also in combat |
| `/ptk echo` | How your Echo stacks were followed in the last fights, to copy into a bug report |
| `/ptk errors` | Show Lua errors the addon caught this session |
| `/ptk probe`, `/ptk probe combat`, `/ptk show`, `/ptk debug` | Diagnostics (see below) |

**Keybindings** (Key Bindings > AddOns): Buff next missing Blessing, Cycle
spec mode, Lock/unlock frames, Open Blessing grid.

![Moving frames](docs/screenshots/move-frames.webp)

## Known limitations (beta)

- Forever's beta has a confirmed bug: after a full client restart, saved
  settings often don't load (`/reload` is fine). The addon says so in chat
  when it happens. Keep a `/ptk export` string somewhere safe and restore
  it with `/ptk import`.
- Beta characters are capped at level 20. Some later spells and talents
  (Seal of Fury, and the buffs from Twist of Light and Iron Creed) couldn't be
  verified yet. Their names and durations are best guesses that correct
  themselves once the addon sees the real buffs.

## Diagnostics and bug reports

Report bugs and ideas at
[github.com/Nyte-fyre/NyteLytePaladinToolkit/issues](https://github.com/Nyte-fyre/NyteLytePaladinToolkit/issues).

`/console scriptErrors 1` shows Lua errors. `/ptk probe` records what your
client supports, and `/ptk probe combat` does the same during your next fight.
Both are saved to
`WTF\Account\<account>\SavedVariables\NyteLytePaladinToolkit.lua` on
`/reload`. Attaching that file to a bug report helps a lot.

## Development

- `python tests/run_tests.py` runs the whole addon against a mocked WoW API
  under Lua 5.1: three client variants, every module's flows, the pure-logic
  unit tests, a check that no secret value ever gets saved, and a
  global-variable leak check. It needs `pip install lupa`.
- `python tools/package.py` builds `dist/NyteLytePaladinToolkit-<version>.zip`.
- `tools/install.ps1` links a clone into the AddOns folder for live
  `/reload` testing.
- `docs/PROBE_LOG.md` records what has been verified on the real client.

## License

MIT, free and open source, as Blizzard's addon policy requires.
