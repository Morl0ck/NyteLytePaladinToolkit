# Changelog

## Unreleased

- **New Echo look, the holy crest (Ret):** the first Echo stack lights a
  shield in the color of its Seal, the second its wings, the third a hammer,
  battle axe or sword in rays of light. Pick "Holy crest" under Echo look in
  the settings (Seals), your weapon below it, turn it upside down if you
  like, or put the Seal's own spell icon in the middle. Five other
  emblems work the same way: Seal of Judgement, Avenging Wrath, Libram of
  Vengeance, Scales of Justice and Crusader's Helm. In combat the shield stamps in, the wings come in from the sides and
  the weapon drops into place, moved by the game itself by your real stacks
  (can be turned off, the stamp also on its own with /ptk stamp).
- **Backup Blessing:** when another paladin already gave someone the Blessing
  you're assigned, the buff button gives the next best one for their class
  instead of overwriting it, or leaves them alone if there is none. Set your
  own order per class with "Backup order" in the settings (Blessings), or turn
  it off there.
- Your Echo stacks are now followed by the game's own swing event in combat, so
  faster swings, swings that hit as Holy damage and the opening swing of a
  fight are no longer missed. Each hit renews all stacks, as in the game.
- The big Righteous Fury warning has its own frame now: move and resize it
  without the Tank Kit (`/ptk scale fury 150`).
- Fixed: Echoes of Seal of Light and Seal of Wisdom weren't shown.
- Fixed: a Seal cast right as a fight started could be missed. The addon then
  thought the old Seal was still up, and the Echo text said "Attack" after the
  Echo was already used.

## 0.16.0

- **Attack swing bar:** a thin bar under the Seal timer fills up until your
  next auto-attack, from the game's own swing event. Can be turned off in the
  settings (Seals).
- **Echo text (Ret):** "Switch" above the suns at three Echo stacks, then
  "Attack" once you've cast another Seal, until your next hit uses the Echo.
  Can be turned off in the settings (Seals).
- **New settings page:** the Paladin tab is split into sections (General,
  Buffs, Seals, Cooldowns, Blessings, Tank). Each has everything about that
  feature together: the specs it's on for, its options, its warning sounds
  and its frame size. A dimmed section is off for your current spec.
  Prefer the old way? Tick "Everything on one page" at the top.
- **Works alongside PallyPower:** paladins running PallyPower Forever, PP
  Forever or Hand of Light now show up in the Blessing grid with their real
  assignments, marked "(PallyPower)", and count for group coverage and the
  duplicate-Aura check.
- **PallyPower users see you too:** your Blessings, Aura and exceptions are
  sent in PallyPower's format, so in their window you look like any other
  PallyPower user.
- **Change their assignments from our grid:** when you lead or assist, or
  they turned on free-assign in PallyPower, editing their row sends the
  change to their PallyPower. Only when you click; never on its own.
  `/ptk sync` lists who was heard.
- **Overlap warning:** when another paladin (Toolkit or PallyPower) gives a
  class in your group the same Blessing as you, you get one warning in chat
  and in the middle of the screen, and the overlapping cells get red edges in
  `/ptk bless`. Only one of the two Blessings counts. Can be turned off in
  the settings.
- Fixed: on non-English clients, Blessings from other paladins were reported
  as missing.
- Fixed: in a busy raid the group scan could be put off again and again, so
  the buff button showed old targets.
- Fixed: changing a PallyPower user's Blessing back and forth in combat could
  send them the wrong one.
- Fixed: Blessing sync messages the game refused for being sent too fast were
  lost; now they are sent again.
- Fixed: Blessing sync resent assignments of paladins from old groups every
  time someone asked.
- Fixed: a PallyPower user could end up with two sets of assignments when
  messages used only their first name.
- Fixed: player exceptions for people with long names never reached PallyPower
  users.
- Fixed: after a /reload in a battleground, Tank Kit warned about Righteous
  Fury even when it was up.
- Fixed: the Seal and Tank Kit warnings still made a sound with "Sound alerts"
  off.
- Fixed: someone in the group could pose as the raid leader in Blessing sync
  and change your assignments.
- Fixed: with the Blessing Manager turned off, your Blessings were still sent
  to PallyPower users.
- Fixed: a long row of cooldowns overlapped the proc timers and the Echo suns
  in their default spots. Frames you moved stay where they are.

## 0.15.0

- New setting: "Buff button: Greater Blessings on yourself when solo too"
  (off by default; each cast uses a Symbol of Kings).
- Battlegrounds: the buff button now shows the real Blessing on the next
  person, with its real time left, drawn by the game. Before, it said "not
  blessed yet" about people another Paladin had already blessed.
- Battlegrounds: the count now says "not blessed by you". The game hides
  everyone's buffs there, so your own casts are all the addon can count.
- Battlegrounds: a /reload no longer forgets who you blessed this match.
- Blessings (normal and Greater) use their real length once it has been seen,
  instead of always 60 minutes (Greater Kings lasts 2 hours, for example).
- Infusion of Light is drawn by the game from your first fight on. Before,
  the addon first had to see the buff once outside combat and showed its
  estimate until then.

## 0.14.0

- **Exact in combat:** your Seal, Echo, Vengeance, Infusion of Light and Holy
  Shield are now drawn by the game itself, so their stacks and timers are the
  real ones, even in the middle of a fight. No more `*` guesses. The old way
  stays as a backup, for example after a `/reload` in a battleground.
- **New Echo look:** three suns in rising steps light up with each Echo
  stack and glow together at three, with the Seal the Echo holds and the time
  left below. Prefer the plain icon? Pick "Icon with glow" under Echo look in
  `/ptk`.
- The Echo stacks are a frame of their own: move and resize them with
  `/ptk unlock`, like the others.
- Vengeance gets a thick gold frame at 5 stacks and Infusion of Light while
  it's up, instead of the rotating glow. A single stack shows no number.
- Fixed: between fights in a battleground the addon could say "No Seal" and
  show your Blessing as missing while you had both. The game hides your buffs
  there the whole match; now the addon only warns about what it can know.
- Fixed: 0.13.1 could take away real Echo stacks when your swing counted as
  Holy damage.
- Color themes: pick one of ten in the new Themes tab of the Nyte window
  (`/nyte`). It applies to every Nyte addon after a `/reload`, and the
  Toolkit's chat lines follow it too. The default look is unchanged.
- The Nyte settings window and the copy/paste window can be resized: drag
  the bottom-right corner, right-click it for the default size.
- Both come with NyteCore 0.10.0, which is bundled.

## 0.13.1

- Fixed: the buff button did nothing in battlegrounds ("All blessed"). The
  game hides everyone's buffs there, so the button now goes by your own
  casts: it blesses each person in range once, skips to the next one if a
  cast doesn't go off, and comes back to anyone who died.
- Fixed: Blessing sync used the wrong chat channel in battleground and
  group-finder groups.
- Fixed: the Seal bar could refill in combat and stop matching your Seal.
  Two causes: Seal of Command's damage on a hit (a spell with the same
  name) was taken as a new Seal cast, and a Seal whose timer the game hid
  was read as "never runs out". Thanks to the player who reported it.
- Fixed: as Ret, the Echo (Seal of Command) timer could refill when a mob
  hit you. In combat the addon can't see the Echo buff, and other buffs
  changing (a shield soaking the hit, procs from being hit) looked like a
  new Echo. Now only your own melee hit on your target counts.

## 0.13.0

The Toolkit now runs on **NyteCore**, the shared library of the Nyte addons
(bundled, nothing extra to install). Your settings, profiles and frame
positions carry over as they are.

- New look: flat dark windows, one font, the same buttons and icon trim as
  the other Nyte addons. Gold stays as the Paladin touch (glows, full
  stacks, the Seal bar).
- Settings are the **Paladin** tab of the Nyte window. `/ptk` (or `/nyte`)
  opens it. Frame sizes are sliders and warning sounds are dropdowns. The
  page is no longer under Options > AddOns.
- Profiles are shared by every Nyte addon: switch, copy, create or delete
  them in the **Profiles** tab.
- Moving frames: `/ptk unlock` (or `/nyte unlock`) unlocks every Nyte
  frame at once, with a grid, snapping, arrow keys to nudge and right-click
  to reset. Positions and sizes are still saved per spec, the mouse wheel
  over a box still resizes it, and clicking two cooldown icons still swaps
  them.
- Sharing: `/ptk export` and `/ptk import` use the new Nyte strings, which
  include frame positions. Import has a **Check** button that says how many
  settings would change. Strings from older versions still import.
- Your old settings are copied once to a backup inside the settings file
  before anything moves, and nothing old is deleted.
- Fixed: on non-English clients most spells weren't recognised, so the
  Blessing grid only offered Might. Thanks to the Spanish player who
  reported it.
- Fixed: two-part names ("Luss Labal") were cut to the first part in the
  probe's addon-message test.
- The Blessing grid tooltip now says when a cell has only one choice (a
  click can't change it until that paladin learns more Blessings).

## 0.12.0

- Proc tracking next to the Seal Tracker, with the stack count big in the
  middle and the seconds left underneath:
  - Ret: Unsealed Wrath's Echo (thin gold border at 2 stacks, the rotating
    gold glow at 3) and Vengeance (glow at 5).
  - Holy: Infusion of Light (glows while it's up).
  - Prot: Holy Shield charges.
  Forever hides your buffs from addons in combat, so during a fight these
  are worked out from what the game still shows (marked `*`): Echo from
  your Seal casts, your swings and your buffs changing; Vengeance from your
  crits on your target; Infusion from crit heals right after your own
  Flash of Light or Holy Shock (your next Holy Light uses it). Everything is
  exact again as soon as combat ends. In a group other players' hits on
  your target can make Echo and Vengeance run a little high.
  Option: Settings > "Seal Tracker: proc stacks".
- Warning sounds: pick the sound for each warning (missing buff, ready check
  problem, Seal running out, Righteous Fury missing, after-combat rebuff) in
  Settings > Sounds. Click a sound to change it (right-click goes back),
  "Test" plays it. Choose a game sound, "None", or your own files: put
  custom1 ... custom5 (.ogg or .mp3) in
  `Interface/AddOns/NyteLytePaladinToolkit_Sounds` (a separate folder, so
  addon updates never delete them) and restart the game.
- Greater Blessings toggle: a "Greater: on/off" button in the Blessing grid
  (also Settings > "Buff button: Greater Blessings in a party or raid"). In
  a group the buff button then casts the Greater version, covering the
  whole class, whenever you know it. Off by default.
- The Seal Tracker recognises the real Echo buffs ("Echo of Command",
  "Echo of Righteousness", ...) out of combat.
- Fixed a symbol that didn't show in the Blessing grid tooltips.
- Translations for all the new text.

## 0.11.0

- Buff button in combat: before the pull it lines up everyone who needs
  your Blessing (missing first, then the lowest timers), and each press in
  combat casts on the next person in that line. It can't tell whether a
  cast went off, so a press that fails (out of range, moving, cooldown)
  still moves on; that person shows up again after combat. Option:
  Settings > "Buff button: move on to the next person in combat".
- Translations: German, French, Spanish (Spain and Latin America),
  Brazilian Portuguese and Russian. Every message, label and tooltip is
  translated; spell and class names come from your game. Corrections are
  welcome (tools/translations.tsv on GitHub).
- Non-English clients: spells are now also found by spell ID, so the addon
  recognises them on German, French, Spanish, ... clients (IDs confirmed so
  far; the rest still need the English name until they're added).
- Blessings you cast in combat (Kings, Might, Wisdom, Salvation, Light)
  count as 60 minutes on that person (the
  "need it" count drops right away). The first check after combat reads
  everyone's real buffs and corrects anything that didn't land.

## 0.10.1

- Cooldown HUD: with 8 or more spells it now splits into two even rows
  (4+4, 5+4, 5+5, 6+5...) instead of one long bar. Option: Settings >
  "Cooldown HUD: two rows at 8+ spells".

## 0.10.0

- Oath of Light tracking (Holy talent), in Buff Sentinel while you're in a group:
  - red when none of your Oaths is active,
  - yellow when it's on someone other than the tank (when the game
    reports group roles),
  - a timer in its last minute.
- Follows your casts in combat (marked `*`), and checks the real buff on
  your group out of combat.
- New `/ptk oath`: who has your Oath, how long is left, and who the tank is.
- Option: Settings > "Buff Sentinel: Oath of Light on the tank (Holy)".
- Holy Seal reminders, next to the Seal Tracker bar (replace the "No
  Seal" warning for Holy):
  - **Light**: you're targeting an enemy during a boss fight in a dungeon
    or raid (Forever's dungeon bosses look like normal elites, so the
    boss encounter is what counts), your
    Judgement of Light isn't on it, and Seal of Light isn't up. Followed
    from your own Judgements (other paladins' can't be seen in combat).
  - **Mana**: your mana is at or under 35% and Seal of Wisdom isn't up.
    Forever hides your mana from addons, so the game itself decides when
    this shows; the addon never reads the number.
  - **Off by default.** Turn it on in Settings: "Holy: Seal reminders (Light
    on bosses, Wisdom at low mana)".
- Light's Vigil timer (Holy capstone talent), in Buff Sentinel. **Off by
  default.** Turn it on in Settings: "Buff Sentinel: Light's Vigil timer
  (Holy)".
  - While yours is up: who it's on and the seconds left, pulsing in the
    last 5.
  - In combat, red when none is up.
  - Followed from your own casts (marked `*`); it lasts 30 seconds.
- Blessing grid: in a party, any paladin can now change anyone's
  Blessings (and Auto-suggest covers everyone). In a raid it's still only
  your own row, unless you're the raid leader or an assistant.
- Fixed the small class icons next to the buff button and in the Blessing
  grid header, which showed the wrong slice of an old texture.
- Fixed thin gold borders (like the one around the Blessing grid
  button) losing some of their sides at smaller UI scales.
- Buff Sentinel's default spot is a little higher so its icons no longer
  touch the Seal Tracker (frames you've moved stay where they are).

## 0.9.0

- Rearrange the cooldown bar to match your action bars (saved per spec):
  - `/ptk unlock`, click an icon to pick it up (it glows), then click the
    spot it should go. Right-click cancels. Dragging still moves the bar.
  - Or `/ptk cd move Judgement first` (also `last` or a number, e.g.
    `/ptk cd move Exorcism 3`). `/ptk cd` now lists the bar with numbers.

## 0.8.0

- Resizable frames: every bar and the Blessing buff button can be sized
  from 50% to 200%, saved per spec like positions. Three ways:
  - Settings (`/ptk`) > Frame size: - / + buttons (5% per click, 25% with Shift).
  - `/ptk unlock`, then scroll the mouse wheel over a gold box.
  - `/ptk scale button 150`, `/ptk scale all 90`, `/ptk scale reset`
    (names: sentinel, seal, cd, button, tank, all).
- Frames resize around their center, so they stay where you put them.
- "Reset layout" (and `/ptk reset`) now resets sizes along with positions.

## 0.7.0

- Per-player exceptions (PallyPower style): right-click a class cell in the
  Blessing grid to give individual players a different Blessing than
  their class (e.g. Kings instead of Salvation on the tank), or None. Cells
  with exceptions show a gold mark; exceptions sync, and the buff button
  follows them. Up to 8 per paladin.
- Tank-aware Auto-suggest: when the game reports group roles, tanks never
  keep Salvation; they get an exception with the next best Blessing.
- Group coverage: the grid, the buff button's tooltip and `/ptk buffs` show
  who is missing a Blessing from any paladin, and which classes nobody is
  assigned to.
- Duplicate Aura warning: Buff Sentinel warns when another paladin is
  running the same Aura as you (they don't stack), and the grid highlights
  two paladins assigned the same Aura.
- Grid clicks: click = next, Ctrl-click = previous, Shift-click = clear,
  right-click = exceptions.
- Buff Sentinel checks you against your own row in the Blessing grid, with
  a new yellow border for "there, but not as assigned": running a
  different Aura than assigned (it shows the one to switch to), or your
  assigned Blessing on you coming from another paladin. Missing stays red.
  Without a grid row, nothing changes.
- Fixed: the duplicate Aura warning never fired (Forever hides who cast
  other players' buffs); it now uses whether you cast it.

## 0.6.1

- After a fight, the buff button pulses and chat lists anyone who now needs
  your Blessing (they died, were dispelled, or it ran out mid-fight). It
  only speaks up when more people need it than before the pull.
- New `/ptk buffs` (also on every ready check): who is missing your
  Blessing, and whose runs out in the next 10 minutes.
- Seal Tracker: in combat, the last 5 seconds of your Seal turn the bar red
  and pulse the icon (optional sound).
- Settings panel scrolls, with room for the new options.
- New `/ptk sync`: shows whether Blessing sync can send, what it sent and
  received, and which paladins it has heard from; also re-announces you.
- Blessing grid: names with a space no longer wrap onto two lines.
- Fixed: Blessing sync didn't work with Forever's two-part names ("Nyte
  Fyre"). The game's name functions return different parts of the name, so
  paladins are now identified by their character GUID, and the full name is
  shown everywhere. Paladins on older versions are listed by `/ptk sync` as
  needing an update (the sync format changed).
- Blessing grid: for a paladin whose spells the addon doesn't know yet, you
  can pick any Blessing or Aura (it used to offer only Might and Wisdom).
- Your profile is now tied to your character's GUID, so a name change or a
  name that isn't ready at login can't split your settings.

## 0.5.7

- Paladins only: on any other class the addon stays dormant. It shows no
  frames or settings page, and your Paladin settings are left untouched.
  `/ptk` just says it only runs on Paladins.

## 0.5.6

- Fixed: casting a Seal in combat didn't update the Seal Tracker once you
  had learned a higher rank (rank 2 of Seal of Righteousness has a
  different spell ID). The addon now knows every rank you've learned and
  uses the highest one for cooldowns.
- Seal of Fury confirmed as a trained spell.

## 0.5.5

- Diagnostics: the combat probe also records group events (party
  deaths and reconnects, your casts' targets, and which group members'
  buffs changed), to plan in-combat rebuff tracking.
- Project logo (Nyte Lyte: a paladin's light in the night).

## 0.5.4

- Fixed: Blessing sync never sent anything. The game's blanket "addon chat
  restricted" check says yes even out of combat, while messages go
  through fine. Sending now uses the specific restriction checks (still
  never in combat or during boss fights).
- Verified in a party: group members' buffs are readable out of combat, so
  the buff button works on your group.

## 0.5.3

- Buff button shows who's next: class icon, class-colored name, and
  "missing", time left, or "refresh (52m)". The icon is the Blessing you're
  about to cast (it changes as you learn more Blessings).
- New (on by default): when nobody is missing your Blessing, the button
  targets the lowest timer, so every press refreshes the oldest Blessing.
  Missing ones still come first, then ones under 5 minutes. Toggle it in
  settings ("Buff button: refresh the lowest timer...").
- Tooltip spells out the next press.

## 0.5.2

- Works around Forever's beta settings bug: your profile is also saved to a
  per-character file. If the main file doesn't load, the addon restores
  your profile from the character copy and says so in chat.

## 0.5.1

- When no saved settings were loaded (confirmed Forever beta bug after a
  full client restart), a chat notice explains it and points to
  `/ptk import`.
- Auto spec detection now uses your talent points. Forever has one talent
  tree with Holy, Protection and Retribution side by side, and the addon
  counts the points spent in each column.
- Tank Kit adds Holy Shield (a Forever Protection talent). Unedited Tank Kit
  lists upgrade automatically.
- Spell list updated from the real talent tree: Blessed Life removed (not
  in Forever); talents confirmed by name.

## 0.5.0 - M5: polish and packaging (first beta release candidate)

- Fixed: a gold box inside the buff button icon (a glow texture squeezed
  onto a small icon). Icon borders are now crisp thin edges; "missing" is a
  2px red edge.
- The Blessing grid button next to the buff button has a clearer icon and a
  tooltip; the grid window sizes itself to the paladins present.
- Settings: the selected spec mode is highlighted; the cooldown hint no
  longer overlaps the Options window's Close button.
- Blessing sync no longer queues messages while you're solo.
- Localization scaffold (`Locales/enUS.lua`).
- `tools/package.py` builds the release zip; README rewritten with
  install steps, features, the combat-restriction approach and known limits.
- `docs/PROBE_LOG.md`: verified-API summary and a launch-day checklist.
- Tests fail if the addon leaks a global variable.

## 0.4.0-dev - M4: Blessing Manager, Holy theme

- Blessing Manager (PallyPower-style):
  - Assignment grid (`/ptk bless`): one row per paladin, one column per
    class plus Aura. Click to cycle Blessings, right-click back, Shift-click
    to clear. You edit your row; the group leader and assistants can edit any.
  - Auto-suggest fills a sensible layout (Kings/Might for melee,
    Kings/Wisdom for casters, no Salvation on warriors, no Might on
    casters, distinct Auras). "Announce" posts it to party/raid, only when
    you click it.
  - Syncs with other paladins running the addon, only out of combat and
    outside boss encounters, in party/raid.
  - Buff button: one press casts your assigned Blessing on the next group
    member missing it (or with under 5 minutes left). Keybind under Key
    Bindings > AddOns. Target and spell are chosen out of combat only.
- Holy theme: gold-bordered windows, gold headers, holy icons, gold drag
  boxes and chat prefix.
- A missing Seal is only flagged in combat (grey "No Seal" out of combat).

## 0.3.0-dev - M3: Protection and Retribution

- Tank Kit (on for Protection by default): a big flashing "Righteous Fury
  missing" warning plus a sound on zone-in and ready checks; large cooldown
  icons for Judgement, Consecration, Holy Strike, Hammer of Justice and
  Templar's Bulwark, with Judgement labelled TAUNT while Seal of Fury is up;
  an Iron Creed indicator with time left. No threat display (restricted).
- Seal Tracker: Twist of Light's Echo shown next to the Seal (Ret), with
  the replaced Seal's icon and time left. State only, never advice.
- In combat, your own casts keep these current while buffs are hidden:
  Righteous Fury refreshes, Echo from swapping away from Command /
  Righteousness / Fury / Justice, Iron Creed from Holy Strike with
  Righteous Fury (all marked * when predicted).
- Default bars: Prot's defensives only (the rotation lives in the Tank
  Kit); Ret adds Crusade, Cleanse/Purify (group only). Unedited lists
  upgrade automatically.
- Settings: Echo, Righteous Fury warning and sound options.

## 0.2.0-dev - M2: Holy MVP

- Buff Sentinel: icons for a missing Seal, Aura, Blessing or (Prot)
  Righteous Fury; long buffs pulse with time left when about to expire
  (2 min by default). Sound when something newly goes missing (out of
  combat). `/ptk check` prints every check, and a ready check does too.
- Seal Tracker: active Seal with a draining time bar; smaller for Holy.
- Cooldown HUD: your spec's cooldown row with swipes that keep working in
  combat, greyed when unusable; unlearned spells hidden. Edit with
  `/ptk cd list|add|remove|reset`.
- Combat blindness handled: Forever hides your buffs in combat, so the
  addon keeps the last known state, keeps counting timers down, reads your
  Paladin aura from the stance bar, and predicts a Seal you cast in combat
  (shown with *). A Seal it truly can't see shows grey instead of a false
  "missing" alarm.
- Holy cooldown bar: Hammer of Justice added; Cleanse and Purify show only
  while you're in a party or raid (`/ptk cd group <spell>` toggles that for
  any spell). Unedited Holy lists are upgraded automatically.
- Cooldown bar ignores the global cooldown, in and out of combat.
- Settings: Options column (sound, show all buffs, Righteous Fury warnings,
  Seal bar, unlearned spells, vertical cooldown bar).

## 0.1.0-dev - M1: core

- Settings saved per character profile, with defaults that never overwrite
  your choices, a migration hook, and profile export/import as one pasteable
  string (checksummed; a damaged or edited string is rejected, and unknown
  settings are dropped).
- Spec choice: Auto / Holy / Protection / Retribution via `/ptk auto|holy|prot|ret`,
  the settings panel, or a keybind that cycles modes. Switching is instant.
  Auto currently detects your spec from tree-specific spells you know;
  talent-point detection comes once the level 10 probe shows how Forever's
  trees are stored.
- Per-spec module on/off matrix (modules themselves arrive in M2/M3).
- Movable frames: `/ptk unlock` shows a green box per enabled module and
  an alignment grid; positions are saved per spec; `/ptk lock`, `/ptk reset`.
- Settings panel in Options > AddOns (`/ptk` opens it): spec mode, detection
  status, module matrix, lock/reset, export/import/reset profile.
- Secret-value-safe reads (`Core/Secrets.lua`), a combat queue for anything
  that must wait until combat ends, and a spell registry that tracks what
  you know as you learn spells.

## 0.0.1 (unreleased) - M0: scaffold and diagnostics

- Core: namespace, event bus, internal messages, module registry, slash
  commands, Lua error capture saved to `NyteLytePaladinToolkitDB.errors`, and a record
  of whether saved variables loaded (for the beta reset bug).
- Compat layer for version-sensitive APIs (spells, spellbook, cooldowns,
  auras, secret-value checks).
- Spell and aura registry by name (`Data/Spells.lua`).
- `/ptk probe`, `/ptk probe combat`, `/ptk show`, `/ptk debug`, `/ptk errors`, and a
  copyable text window.
- Mocked-API test harness (`tests/run_tests.py`).
- Probe v2, after the first real run: spellbook flyouts (Blessings/Auras),
  every aura read path in combat, `C_Secrets` queries, restriction state,
  C_Traits talent-tree dump, duration-object methods found by name. Mocks now
  match the real client's secret-value behavior.
