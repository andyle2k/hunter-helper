# Dire Maul North solo tribute — King Gordok + Cho'Rush (hunter)

Fill in what you can. Rough numbers and "I think" are fine. Leave the
questions in place; answer under each one. Claude will ask follow-ups.

---

## 1. What changed in WoW Forever (vs Classic)

Already known (from chat, 2026-12-10):

- **Resetting the encounter costs loot.** Each reset removes one blue item
  from the tribute chest, so a reset is expensive.
- **A re-summoned pet has an empty aggro table.** After the pet despawns and
  you call it again, it must land a hit on the King or Cho'Rush when they come
  up the platform. Otherwise they despawn after the first Feign Death, because
  they have no record of the pet.
- **Feign Death doesn't drop combat while the pet is on the boss's aggro
  table.** So you can't drink. Is that because of the spirits keeping the pet in
  combat, or because it's a boss encounter? Unknown.
- **So you use a full-drop macro, then a drink macro that sends the pet back
  in** (it attacks a focused spirit to get the pet back on the boss's table).
  That has to happen fast: if the pet sits on passive too long, the bosses
  reset.
- **The pet can't be parked behind the last pillar any more.** After the FD
  macro it has to walk around the corner to reach the spirit, which takes too
  long. So it now stands near the spirit, exposed to charges and ranged hits.

Anything else that changed?

>

## 2. Layout

Describe the positions (screenshots welcome, drop them in this folder):

- Where you stand while ping-ponging:
  >
- Where the pet stands now (and where it used to stand, behind the pillar):
  >
- Which spirit you focus for the pet, and how far it is from the pet:
  >
- Where the King and Cho'Rush path between (upper platform -> lower platform):
  >
- The "corner" where you have to shoot them before they turn:
  >

## 3. The fight, step by step

Write each phase as: **what you do -> what you watch for -> what can go wrong**.

### 3.1 Setup (pet in the corner, Eye of the Beast, pulling the King + Cho'Rush)
>

### 3.2 Pet despawn and re-summon
>

### 3.3 Getting the pet back on the aggro table
>

### 3.4 The ping-pong loop
>

### 3.5 Drinking (FD macro -> drink macro)
>

### 3.6 The kill
>

## 4. Your macros

Two Feign Death macros (2026-12-12, after recording 13: a drink FD on the ramp below the
lower platform reset the bosses before the sent pet could get back on them). They share
FD's 30s cooldown.

**FD - drink** (pet parks, combat drops, then mash the drink key: drink + pet straight back
in). Only where the pet can get back to the focused spirit within ~1.5s of the FD:

```
#showtooltip Feign Death
/stopcasting
/stopattack
/cast !Feign Death
/petpassive
/click HHTributeFD
```

**FD - stay** (just you drop off the King; the pet keeps fighting, so the bosses never
lose it). Use anywhere the pet couldn't make it back in time, and whenever you don't need
the drink. Don't press the drink key after it:

```
#showtooltip Feign Death
/stopcasting
/stopattack
/cast !Feign Death
/petattack [@focus,exists]
```

The /petattack line is the safety: if the pet was passive or parked, it goes onto the
focused spirit; if it's already attacking it, nothing changes. No /click HHTributeFD, so
the drink key's press count isn't started.

The no-drink modifier (Alt/Shift/Ctrl + key) was removed: the stay FD replaces it, and
Forever reads modifiers as "not held" in the key's click anyway.

Old single macro (the drink FD without the /click line), confirmed 2026-12-12: Compatible with the drink key (checked against
recording 7): /petpassive only sets the stance, the pet walks back to its Move To spot
(pet bar: PET_ACTION_MOVE_TO + PET_MODE_PASSIVE), and the drink key's /petattack still
sends it in while passive (149.52s). Combat dropped ~1.0s after the cast both times.
Known catch: a press while FD is on cooldown still runs /petpassive ("Spell is not
ready yet" at 135.22s -> pet parked 135.66s, red safety line until re-sent at 140.53s).
Macros have no cooldown condition, so the fix is: don't press it early.

Drink + pet back in: the HunterHelper drink key (Tribute.lua), not a macro. Its macro text:

```
armed (first press after your combat drops) and fallback (no drop after N presses):
/use Morning Glory Dew
/petattack [@focus]

sent (after the armed press):
/petattack [@focus]

waiting for the drop: (nothing)
```

Any others (pet stay/follow, misdirect, etc.):

```
(paste here)
```

## 5. Timings (best guesses until the recorder measures them)

- How long can the pet stay passive before the bosses reset?
  >
- How long after Feign Death does combat drop (when it does)?
  >
- How long does the pet take to reach the focused spirit from where it stands?
  >
- How long is a full drink, and how much mana do you need per loop?
  >
- How long does one ping-pong cycle take?
  >

## 6. Failure modes

For each one: what happened, what you saw just before, and whether you
recovered.

- Bosses reset while drinking:
  >
- Pet died / got charged:
  >
- Feign Death resisted:
  >
- Bosses turned the corner before you shot them:
  >
- Other:
  >

## 7. What would help most

What do you wish you could see or press during the fight? (e.g. "a big
DRINK NOW the instant combat drops", "a countdown until the bosses reset",
"a warning when the pet loses aggro on the King")

>

---

## Recording a run (HunterHelperDump)

The **Tribute recorder** panel appears by itself in Dire Maul (`/hhrec ui`
toggles it anywhere; drag its title to move it).

1. Before pulling, **target a few spirits one at a time** (and any patrols or
   bosses you care about). Start recording, then press **Log my target** for
   each one. This tells us whether every spirit has its own ID.
2. Click **At the King: start recording** (click twice: the second click
   confirms).
3. Click the event buttons as things happen. Each click shows "Logged: …" on
   the panel. A misclick? **Undo last** cancels it (within 30 seconds).
   A second click on the same button within 0.75s is ignored.
4. After the fight (win or lose): **Stop** (click twice), then `/reload`.
5. Tell Claude. The timeline is saved in
   `WTF\Account\<account>\SavedVariables\HunterHelperDump.lua` under
   `recordings`.

Slash versions also work: `/hhrec start [label]`, `/hhrec mark <text>`,
`/hhrec stop`, `/hhrec status`. The last 5 recordings are kept;
`/hhrec clear` deletes them.

Spirit / marking questions to answer from the recording:
- Do all spirits share one NPC ID (expected) with a different spawn ID each?
- Are GUIDs readable in combat, or "<secret>"?

---

## Findings: recording 1 (2026-12-10, cut short by a server restart)

- In the King's room you are in combat the whole time (the spirits). The client
  hides names, GUIDs, health and nameplate threat throughout, even in the
  seconds after Feign Death. Spirits can't be told apart by ID there: focus stays.
- Readable during the fight: your and the pet's casts, the pet's command and stance,
  **your and your pet's threat on your current target**, Auto/Arcane Shot range,
  combat start/end, feign state, encounter start/end, error messages, unit level
  (King 62, Cho'Rush and spirits 60).
- Re-summoned pet: **off the King's threat table until its first hit.** Attack
  command to first hit took 2.8s (with Dash).
- Feign Death drops combat **0.93s** after the cast (both times).
- FD #1: combat dropped, came back 0.4s later, dropped, came back 1.2s later.
  No reset.
- FD #2: combat dropped and stayed dropped; drank 0.6s later; the encounter
  ended (bosses reset) **1.6s after combat dropped**.
- Working theory: once you're out of combat ~1.5s, the encounter ends. The pet
  has to put you back in combat inside that window. One sample: to confirm.

## Findings: recording 2 (2026-12-10, ~8 min fight, 11 good loops)

- GUIDs are secret even OUT of combat inside the instance: spirits can never be
  told apart by ID. Focus is the way.
- Readable: simple threat (UnitThreatSituation) and "is this my focus" on target
  and focus; hits on the focus (so we can see the pet's attack land).
- FD cast -> combat drops: 0.54-1.54s (median ~0.9s).
- Every good loop: drink 0.1-0.3s after the drop, pet attack command
  **0.23-0.44s after the drop**. Back in combat 0.03-1.31s after the drop.
- Loop length ~35-42s (FD cooldown is 30s).
- The reset: the spam macro kept trying Feign Death (on cooldown, "Spell is not
  ready yet") for 2s AFTER combat dropped. No drink, no pet attack, still feigned.
  The encounter ended **0.4s** after the drop.
- Rule so far: the pet's attack must go out within ~0.4s of combat dropping.
  Without it the encounter ends 0.4-1.6s later (server check, varies).

## Findings: recording 3 (2026-12-10, macro tests)

- The `[combat]` macro check read "in" for the ENTIRE recording, including every
  out-of-combat window (feigned or standing). `[combat]/[nocombat]` macros can't
  work in this fight; that's why the one-key macro (asda) reset the bosses
  (test B: encounter ended 0.37s after the drop, while it kept trying FD).
- Tribute key loop 1 worked: drop -> drink 0.09s -> pet attack 0.21s.
- But it never switched back to Feign Death (that relied on `[combat]`), so the
  next loops it was stuck on drink. Redesigned: FD stays on the FD macro, the
  addon key only does "drink once + pet", re-armed by the real combat drop.
- Two-macro loop: drink 0.33s, pet 0.50s after the drop, no reset.

## Findings: recording 4 (2026-12-10, drink key, 8 FDs)

- `[combat]` macro check is "in" for the whole encounter and only reads "out"
  after ENCOUNTER_END: it tracks the encounter, not you.
- Drink key: 5 of 8 drops perfect (drink 0.1-0.3s, pet 0.2-0.4s after the drop).
- FD #3 (138.5s): combat never dropped at all; nothing to drink into.
- FD #4 (180.5s): combat dropped for 0.03s then came straight back; drink
  failed "You are in combat" (the "pressed too fast" moments). No reset.
- FD #8 (319.8s), the reset: the pet had dropped out of combat and off every
  threat table at 313.0s (King, Cho'Rush, the spirit) while parked. FD then ended
  the encounter at once (0.9s after the cast, before any window).
- While parked and fine, the pet stays in combat and on the spirit's table
  (UnitThreatSituation pet->focus = 0) for 30s+. Readable, so the addon can
  warn "pet off table - don't FD".
- Addons can't give pet orders or block a key, so recall and FD timing are
  cues; the drink key's Shift version does /petpassive.

## Findings: recording 5 (2026-12-10)

- The reset (FD at 294.6s): pet on table, FD dropped combat at 295.37, and the
  encounter ended at 295.74: **0.37s** later. No drink-key press in that window.
  The good loops pressed 0.01s and 0.27s after the drop. Reaction time alone
  can miss it.
- Fix: the drink key is now spammable from the FD onwards. It does nothing until
  combat really drops, drinks + sends the pet on the first press after, then
  goes back to doing nothing (a secure snippet flips it, also in combat).

## Findings: recording 6 (2026-12-10, drink key bound to C)

- Bug: the drink key never switched back to "wait" (every press logged
  after = "drink"). The secure post-click part only runs when the pre-click part
  returns a message, and it didn't. So mashing after FD sent the pet BEFORE the
  drop (FD at 125.2s, pet sent 125.6s; FD at 163.2s, pet sent 163.8s), and
  combat never dropped: "stuck in FD". Fixed.
- The reset (FD at 387.1s): combat dropped at 388.24, the encounter ended at
  389.04 (0.8s), and the drink key was not pressed at all in that window. The
  pet-table line had been green since 68.8s. Every good loop this run also had
  the pet parked at FD time and sent it after the drop, so the parked pet isn't
  the cause; the missing press is.

## From play (2026-12-12)

- **Being on the King's/Cho's threat table isn't enough.** The bosses still
  despawn after FD unless the pet is actively attacking (at least hitting the
  spirit). The safety line now only goes green when the pet is on a boss
  table AND its Attack command is active (pet action bar, readable in combat).

## Findings: recording 7 (2026-12-12, drink key logging, ~210ms latency, reset)

- Arming is instant: every drop armed the key in 0ms (no lockdown delay).
- The reset (FD at 193.28): drop at 194.32, armed; the next input 20ms later was
  the KEY-UP of a press started before the drop. The key was registered for down
  AND up, the secure snippet flipped to "wait" on the up, but the template only
  runs the macro on key-down (ActionButtonUseKeyDown = 1): no drink, no pet.
  Every later press was "wait"; encounter ended 1.59s after the drop. Same loss
  at 147.96 and 196.42. Fix: register only the click the macro runs on.
- FD at 99.11: the key was still armed from before the pull. The first press after
  FD (in combat) failed the drink and sent the pet (attack 0.35s later), so combat
  never dropped. Fix: disarm on PLAYER_REGEN_DISABLED.
- The one clean drop (149.14): drink 0.24s after the drop, pet attack 0.38s. Held.
- You mash at ~12 inputs/s (a down every ~0.16s).

## Findings: recording 8 (2026-12-12, KILL, 12 FD loops, ~210ms latency)

- 12/12 loops clean. FD -> drop 0.66-1.19s; drop -> drink sent 0.24-0.38s;
  pet attack 0.06-0.24s after the drink. 3-8 presses before each drop; one key-down
  every 0.15s (p10 0.13, p90 0.17).
- Mana (UnitPower) is secret the WHOLE time in Dire Maul, even out of combat. The FD
  cooldown API is hidden in combat (readable out of combat). FD casts
  (UNIT_SPELLCAST_SUCCEEDED) stay readable, so the cooldown line now times your own cast.
- Changes after this run: reset guard (fallback: after N presses since
  "/click HHTributeFD" with no drop, every press = try drink + pet attacks focus), "sent"
  state (presses after the drop's drink keep sending the pet), drink threshold option
  (drinks anyway while mana is unreadable).

## Findings: recording 9 (2026-12-12, death, ~235ms latency)

- Mana: UnitPower (current) is SECRET in Dire Maul, UnitPowerMax readable (2895),
  UnitPowerPercent secret. The threshold can't work there; retired. Alt+key = same
  press without the drink.
- The death: you targeted the King and shot him at 233-235s (Serpent Sting, Auto
  Shot). From then on UnitThreatSituation(player, King) = 3 (you held his aggro) until
  you died; the pet was on his table at status 0 (it hits the spirit, not him). You
  switched to Cho at 251.7s, the King came up and meleed you (crushing, 254.8s). FD at
  255.65s was RESISTED; the FD macro's /petpassive parked the pet anyway; dead 258.4s.
- Your threat on the King is readable in combat (plates and target), so the addon now
  warns "KING IS ON YOU" (status 3) / "KING TURNING TO YOU" (2), and "FD RESISTED" when
  an FD cast leaves you not feigned 0.4s later.
- "/click HHTributeFD" wasn't in the FD macro this run (no fd-click entries), so the
  reset-guard fallback never armed.

## Findings: recording 10 (2026-12-12, KILL, 13 FDs, ~235ms latency, fallback = 8)

- No resets. "/click HHTributeFD" worked (13 fd-click entries, count reset each FD).
- No "KING IS ON YOU" or "FD RESISTED" warnings fired (none needed this run).
- Drop 0.45-1.20s after FD; 2-9 presses before each drop; a press every 0.14s.
- Fallback at 8 presses fired BEFORE the drop in 4 of 13 loops (+0.96-1.05s):
  186.6 drop came 50ms later but the fallback's pet put you back in combat before
  the drink landed; 460.3 combat never dropped at all; 506.0 drop came, combat back
  0.13s later from the pet, no drink; 224.3 drop came and the armed press still drank.
  So 3 drinks lost, 0 resets. Recommended: 12-13 presses.

## Findings: recording 11 (2026-12-12, KILL, 12 FDs, ~234ms latency, fallback = 12)

- No resets; 8 drinks in 12 loops. FD cooldown timer correct every loop. Alt never used.
- Drop came at press 4-11 (0.70-1.63s). Press 11 at 329.4 is within 1 of the limit: 13 is safer.
- 293.7: combat never dropped (King status 3 on player 1.1s after FD); fallback fired at
  press 12 (+1.61s), pet attacked +1.88s. Boss kept. Guard works.
- 3 silent drink losses (88.6, 126.2, 210.3): armed press 60-100ms after the drop with the
  right macro, pet attack went out, but no Drink cast/FAILED/error at all. A client-side
  refusal logs FAILED instantly, so the server swallowed it. 126.2 lost the race (combat
  back 0.27s after press); 210.3 had 0.94s to spare (FD broke a First Aid channel that
  same moment). Possible fix: re-arm the key once if no Drink success ~0.45s after the
  armed press while still out of combat.
- "KING IS ON YOU" fired 23 times, each time real (status 3), usually just before an FD.
- Added after this run: one-time drink retry (re-arms 0.5s after the armed press if no
  Drink cast landed and you're still out of combat; logs drink-landed / drink-retry /
  drink-lost / drink-no-retry), and a choosable no-drink modifier (Alt/Shift/Ctrl, options
  page). With Shift picked: Shift+key = no drink, Ctrl+key = pet attacks focus, no Shift
  pet-passive, Alt+key not bound.

## Findings: recording 12 (2026-12-12, RESET, 1 FD, no-drink modifier = Shift)

- FD 96.57, presses every 0.15s (state wait) up to 97.32, then NO press logged for 1.17s.
  Combat dropped 97.60 (key armed at once). Bosses reset 98.39 (ENCOUNTER_END 0) = 1.82s
  after FD / 0.79s after the drop with the pet still passive. First plain C press 98.49.
- No press with shift/ctrl/alt = true has ever reached the key in any recording (1-12),
  and the account/character bindings have nothing on SHIFT-C. So the Shift+C presses in the
  gap never reached the button: the SHIFT-C override binding isn't routing (cause unknown).
- Reset clock: with pet passive after the drop, ~0.8s out of combat / ~1.8s after FD.
- Added: bind read-back after every BindKeys (chat warning "drink key binding not taking"),
  snapshot binds table, a propagating key sniffer logging trib-keydown (combo + resolved
  binding), and /hh keytest (prints bindings, echoes presses for 20s).

## /hh keytest result (2026-12-12)

- Sniffer: game saw SHIFT-C -> CLICK HHTributeKey:LeftButton (binding fine, and
  IsShiftKeyDown() is TRUE in a keyboard OnKeyDown handler).
- But the click itself read shift false / ctrl false / alt false: on Forever modifier state
  is "not held" inside a binding-driven secure click, so [mod]/[nomod] and IsShiftKeyDown()
  are useless there. "/use [nomod]" drank on Shift+C.
- Fix: no modifier reads at click time. Each combo binds with its own button name
  (SetOverrideBindingClick 5th arg): plain = LeftButton, no-drink combo = NoDrink,
  Shift = PetPassive, Ctrl = PetAttack. The secure pre-body acts on `button`
  (NoDrink swaps in senttext for this press; PetPassive/PetAttack swap in their text and
  the post-body restores the state's text).
- Still unexplained: in recording 12 the fight's Shift+C presses didn't log at all (1.17s
  gap). The sniffer now logs trib-keydown during recordings.

## Findings: recording 13 (2026-12-12, RESET, 5 FDs, on the ramp below the lower platform)

- Last FD 234.98: drop late (+1.11s), armed press 0.16s after it (236.25), bosses reset
  236.46 (+1.48s after FD, 0.37s after the drop), before the pet's attack registered
  (236.72). Earlier platform loops survived until pet attack at +2.08s, so the ramp
  shortens the window. Fix: the "FD - stay" macro (section 4) for spots like that.
- Drink retry check: both drinks logged drink-landed (250-255ms), no false retries, so the
  drink is recognised. (Alt+C re-arm in the keytest was presumably a real non-landing.)
- Removed: no-drink modifier and Shift/Ctrl/Alt combo bindings; the key is just <KEY>.

## Findings: recording 14 (2026-12-12, RESET, 7 FDs, lowest platform)

- Last FD 336.23: the FD macro was mashed 12 times afterwards, <KEY> never pressed. Drop
  at +0.60 lasted 0.03s; second drop at +1.83 was the 0.8s window; reset at +2.62.
- Game was still running the pre-reload code (snapshot still had the combo bindings).

## Findings: recording 15 (2026-12-12, DIED, 4 FDs)

- Last FD 213.98 RESISTED (UI error in the same frame as the cast). King (62) had been on
  the player since 199.7; with FD on cooldown nothing could peel him. Fallback sent the pet
  at 215.75 (press 12), onto the spirit; Shadowmeld at 217.62 didn't drop aggro; dead 222.61.
- Resist warning was 0.5s late (feign check at +0.4s) and said "send the pet in". Now shown
  the moment "Resisted" arrives with the FD cast, text "FD RESISTED - King still on you";
  the 0.4s feign check stays as backup and clears a false alarm if you did go feigned.

## Findings: recording 16 (2026-12-12, KILL, 15 FDs, 675.5s encounter)

- 7 drink FDs, all 7 drinks landed first time (225-236ms after the press), no retries.
  Drop came +0.78 to +1.65s after FD; pet attack registered +1.24 to +2.09s; no resets.
- 7 plain FDs (no HHTributeFD click): C pressed after them anyway. With the count not
  reset by that macro, C went straight to fallback (drink fails "in combat" + pet attacks
  focus). Harmless, the pet was fighting.
- 468.48 flagged "FD RESISTED" but wasn't: feigned at 468.64, standing at 468.75, no
  "Resisted" message. FD broke early (movement likely; moving is secret). Now its own
  warning: "FD BROKE - you stood up, not feigned". Pet sat passive until 482.69 (14s) with
  no despawn, because you were still in combat.

FD macro with the reset-guard line (its position doesn't matter; it only restarts the
drink key's press count):

```
#showtooltip Feign Death
/stopcasting
/stopattack
/cast !Feign Death
/petpassive
/click HHTributeFD
```

## Data-capture run (loot forfeited, resets allowed)

### Before you go
- [ ] Both addons enabled; `/reload` once at the instance entrance.
- [ ] **Enemy nameplates on (V)**, and nameplate distance as high as it goes
      (Options > Interface > Nameplates). The recorder follows the King,
      Cho'Rush and the spirits through their nameplates, without targeting.
- [ ] Plenty of drinks, and a spare of anything you use per reset.
- [ ] Both macros on your bars (FD full-drop + drink/pet).
- [ ] A spirit set as focus, as you normally do.

### At the King
1. The **Tribute recorder** panel shows the current scenario: what to do and
   what it measures. Use **< >** to move between scenarios.
2. Click **At the King: start recording** (twice). Keep recording for the
   whole session: resets and all. One long recording is best.
3. For each scenario: **Begin** -> do it -> **Worked** or **Failed**.
   Use the event buttons in between. Wrong click: **Undo last**.
4. Skip any scenario that doesn't fit the moment; order doesn't matter much.
5. Finished (or about to die / leave): **Stop** (twice), then `/reload`.

If you die or disconnect mid-way: the recording so far is kept (marked
"interrupted"). Start a new one when you're back.

### The scenarios (also on the panel)
1. **Before the pull: IDs.** Log 3-4 spirits + bosses with "Log my target";
   try "Test marker" (raid marker while solo?).
2. **Normal pull.** Your usual Eye of the Beast pull, marking the events.
3. **Re-summoned pet on the table?** Does a fresh pet appear on the bosses'
   threat tables before it lands a hit?
4. **Baseline loop.** 2-3 normal ping-pong cycles, marked.
5. **Plain Feign Death.** Without the macro, pet on the table: does combat
   drop?
6. **FD macro: drop time.** How long until combat drops after the macro.
7. **Passive timeout: maximum.** Macro, then wait until they reset.
8. **Passive timeout ladder.** Macro, wait 2s / 4s / 6s / 8s, then send the
   pet. Finds the safe window.
9. **Pet behind the corner.** Does it get there in time from the pillar?
10. **Pet near the spirit.** The same, compared.
11. **Drink with pet in combat.** Captures the exact error.
12. **Shooting range.** How late you can shoot before the corner.
13. **Pet death reset.** The classic reset path still works?
14. **The kill.** If there's time.

### What the recorder captures by itself
Combat start/end, feign death, mana, Eye of the Beast (possess), your map
position (if the game allows it in the instance), pet stance/command, every
cast by you / the pet / the bosses, damage taken, and for the King, Cho'Rush
and every logged spirit: health, casting, **your and your pet's threat**
(including "off table"), and **Auto Shot / Arcane Shot range**. Plus boss
yells, encounter start/end, nameplates appearing/disappearing (despawns),
and UI errors like "can't drink in combat".
