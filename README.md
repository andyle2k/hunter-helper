# Hunter Helper

A World of Warcraft (Forever) addon for hunters:

- **Reminders** for Trueshot Aura, Aspect of the Hawk, creature-type tracking (Improved Tracking) and ammo, each with a one-key fix button.
- **Bars:** an aspects bar, a tracking bar, a raid consumables bar (picks up whatever flasks, elixirs, potions, buff food, weapon oils and similar are in your bags) and a custom action bar you fill yourself.
- **Instance counter:** the dungeons you entered in the last hour against the limit of 5, with the time spent in each and a reset button. See [Instance counter](#instance-counter) below.
- **Dire Maul tribute assist** for soloing King Gordok and Cho'Rush with a pet: a drink key, Feign Death safety cues, a big HUD, a raid-marker bar, and a run timer that logs your runs. See [Dire Maul tribute assist](#dire-maul-tribute-assist) below.

## Install

1. Download the latest `HunterHelper-vX.Y.Z.zip` from [Releases](https://github.com/andyle2k/hunter-helper/releases).
2. Extract it into `World of Warcraft\_forever_\Interface\AddOns\`, so that you have `AddOns\HunterHelper\HunterHelper.toc`. If an older `HunterHelper` folder is already there, delete it first.
3. Restart the game fully (`/reload` doesn't load a newly installed addon), then type `/hh` to open the settings.

## Commands

| Command | What it does |
| --- | --- |
| `/hh` | Open the settings |
| `/hh help` | List every command |
| `/hh unlock` / `/hh lock` | Move (drag) and resize (mouse wheel) everything, then lock it again |
| `/hh reset` | Reset positions and sizes |
| `/hh status` | Detection report |
| `/hh drink <item>` | What the tribute drink key drinks (`/hh drink reset` for Morning Glory Dew) |
| `/hh keytest` | Check the tribute drink key's binding (in Dire Maul) |
| `/hh markers` | Toggle the Dire Maul marker bar |
| `/hh runs` | Open the Dire Maul run log |
| `/hh run start \| end \| king \| dogs \| new` | Drive the run panel from macros |
| `/hh instances` | Toggle the instance counter |
| `/hh instances reset` | Reset all instances (works in a macro) |
| `/hh cons` / `/hh trackbar` / `/hh aspectbar` / `/hh custom` | Toggle the consumables, tracking, aspects and custom bars |
| `/hh grid <rows> <cols>` | Size of the custom bar |
| `/hh export` / `/hh export all` / `/hh import` | Share your layout, or every setting, as a string |
| `/hh minimap` | Toggle the minimap button |

Left-click the minimap button to open the settings. Right-click it for the lock/unlock menu.

---

## Instance counter

The game lets your account into 5 new dungeon instances an hour. A small panel shows how many you have used (`Instances 3/5`), and for each one the time you spent inside and how long until it stops counting. At 5 it shows when the next place frees up. Move it with `/hh unlock`; turn it off with `/hh instances` or in `/hh`.

- **Reset** resets all your instances with one click, without a confirmation. It works outside instances, solo or as group leader. A reset doesn't free a place: the next instance you enter counts as a new one.
- An instance's hour starts when you **leave** it. Going back into the same one doesn't use another place, but its hour starts again when you leave.
- All your characters count together, on any class, as long as the addon is enabled on them. Raids are listed but don't count.
- Going back in counts as a new instance after a reset, a change of group leader, or 30 minutes outside. The addon then checks this against the instance id in creature GUIDs, where the game shows them, and corrects the count. When it can't tell, it counts a new one.
- Instances you entered before installing this (or with the addon off) aren't known. If the game refuses you with "too many instances", the panel shows that instead.

The rules follow ForeverSimpleInstanceTracker by Adrian (MIT).

---

## Dire Maul tribute assist

### The fight in WoW Forever

The solo hunter tribute is the classic trick: your pet holds King Gordok and Cho'Rush on a spirit while you shoot them, and you Feign Death to drop off the King and drink. WoW Forever changed a few things that make it much less forgiving:

- **A reset costs loot.** Each time the bosses reset, the tribute chest loses one blue item.
- **The bosses must always have the pet on their threat table.** A pet that was dismissed or died and is called back starts with an empty threat table. It has to land a hit on the King or Cho'Rush before your next Feign Death, or they despawn.
- **Feign Death doesn't drop combat while the pet is on the King's table.** To drink, the pet has to go passive first, so that combat really drops.
- **You only have about 0.4–1.5 seconds.** Once you are out of combat, the encounter ends unless something puts you back in combat almost at once. The fix is to send the pet back onto a spirit straight away: the pet's attack must go out within about 0.4s of combat dropping.
- **The pet can no longer hide behind the last pillar.** It has to walk round the corner to reach the spirit, which takes too long, so it stands near the spirit instead.
- **The game hides most information inside Dire Maul.** Names, GUIDs, health and your mana are hidden, and macro conditions like `[combat]` read "in combat" for the whole encounter. Your own casts, combat start/end, feign state, levels and pet threat are still readable, which is what the addon builds on.

### The loop

Before the pull, **focus a spirit** near where your pet stands. The pet always attacks your focus.

1. Shoot the King and Cho'Rush while the pet tanks them on the spirit.
2. When you need to drink (or the King turns to you), press **FD - drink**: you feign, the pet goes passive, and combat drops about a second later.
3. **Mash the drink key** from the moment you feign. The key does nothing until combat really drops. On the first press after the drop it drinks and sends the pet back onto the focused spirit in the same press, which puts you back in combat before the bosses reset.
4. Watch the pet go back in, then carry on shooting. Feign Death's cooldown is 30s, so a loop takes about 35–42s.

Where the pet can't get back to the spirit fast enough (for example, on the ramp below the lower platform), use **FD - stay** instead: you drop off the King, the pet keeps fighting, and you don't drink.

### Setup

1. Open `/hh` > **Dire Maul tribute assist**.
2. **Set the drink key.** This is a key the addon takes over only while you are a hunter inside Dire Maul on a tribute run (answer **Yes** to *Tribute run?* on the run panel; if you don't answer, it counts as a tribute run when you're not in a group). Everywhere else, your normal binding for that key works. Use `/hh keytest` in Dire Maul to check it's bound.
3. **Pick the drink.** Drag a drink from your bags onto the drink slot, or use `/hh drink <item name>`. The default is Morning Glory Dew. Right-click the slot to reset it. The slot warns you when you have none in your bags. The key and drink are saved per character.
4. **Make the two Feign Death macros** below and put them on your bars.
5. The **marker bar** and **big FD / combat indicators** are on by default. Place them with `/hh unlock`.

### Feign Death macros

Both macros share Feign Death's 30-second cooldown.

#### FD - drink

Your pet goes passive, combat drops, and then you mash the drink key. Use this only where the pet can get back to the focused spirit within about 1.5 seconds.

```
#showtooltip Feign Death
/stopcasting
/stopattack
/cast !Feign Death
/petpassive
/click HHTributeFD
```

`/click HHTributeFD` tells the addon that this Feign Death has started. It resets the drink key's press count, which the reset guard uses (see [Drink key](#drink-key)). Without this line the reset guard never triggers.

**Don't press this macro while Feign Death is on cooldown.** Macros can't check cooldowns, so `/petpassive` still runs and parks your pet with nothing to bring it back. The FD cooldown on the HUD is there to stop you doing this.

#### FD - stay

Only you drop off the King. Your pet keeps fighting, so the bosses never lose it. **Don't press the drink key after this one.**

```
#showtooltip Feign Death
/stopcasting
/stopattack
/cast !Feign Death
/petattack [@focus,exists]
```

The `/petattack` line is a safety net: if the pet was passive or parked, it goes onto the focused spirit. If it's already attacking, nothing changes. There's no `/click HHTributeFD`, so the drink key's press count doesn't start.

### Drink key

The drink key is safe to mash from the moment you feign. It moves through these states by itself:

| State | When | A press does |
| --- | --- | --- |
| **Wait** | In combat, waiting for combat to drop | Nothing. Sending the pet now would keep you in combat, and the drop would never come. |
| **Drink** | The instant combat really drops | Drinks and sends the pet to your focus (`/use <drink>` + `/petattack [@focus]`), then moves to **Sent** |
| **Sent** | After that press | Sends the pet to your focus again, but never a second drink |
| **Fallback** | No combat drop after N presses since **FD - drink** | Tries the drink (it fails harmlessly in combat) and sends the pet, so the pet isn't left passive long enough for the bosses to reset |

Details:

- **Reset guard.** Set N with **No drop after N presses: send pet** (6–30). You mash about 7 presses a second, and combat has dropped as late as the 11th press (1.6s), so the default of 14 leaves some room. Only presses after `/click HHTributeFD` count.
- **Swallowed drinks.** Sometimes the server swallows the drink silently. If no drink lands within 0.5s of the armed press and you're still out of combat, the key arms once more, so your next press drinks.
- **No modifiers.** Alt, Shift and Ctrl + key don't work here because Forever reads modifiers as "not held" on this kind of key press. FD - stay takes the place of a "don't drink" key.
- **No mana check.** Your mana is hidden all through Dire Maul, so the key always drinks.
- **Key-down or key-up.** The key follows your "cast on key down" setting (`ActionButtonUseKeyDown`), so each press runs exactly once.

### On-screen cues

These show at the King: when his level-62 nameplate is visible or the King Gordok encounter is running. They show even if you haven't set a drink key (for example, if you use your own drink macro).

**Centre cue**
- **DRINK + PET**: combat has dropped, so press the drink key now.
- **PET -> SPIRIT …**: the pet has been sent. This clears on the pet's first hit.

**Warnings above the cue (red)**
- **KING TURNING TO YOU - stop hitting him**: you are close to pulling his aggro.
- **KING IS ON YOU - you have his aggro**: you are at the top of his threat table.
- **FD RESISTED - King still on you**: Feign Death was resisted, and FD - drink parked your pet anyway.
- **FD BROKE - you stood up, not feigned**: you feigned but stood up again almost at once.

**Is it safe to Feign Death? (below the cue)**
- **FD OK - Pet On Threat Table King / Cho / King + Cho** (green): the pet is on a boss's table *and* attacking. Safe to FD.
- **Pet attacking focused spirit - not on King/Cho table yet** (yellow): wait for the bosses to come to it.
- **Pet attacking (not your focus) - not on King/Cho table** (yellow): check your focus.
- **DON'T FD - Pet On Threat Table … but passive/hiding** (red): being on the table isn't enough. A passive pet still lets them despawn.
- **DON'T FD - Pet passive/hiding**, **No pet - DON'T FD**, **Pet dead - DON'T FD** (red).

Bosses are told apart by level, because names are hidden: the King is the only level-62 mob, and any level-60 elite that isn't your focus counts as Cho'Rush.

Under these, the Feign Death cooldown and a short note on what your last key press did are shown.

### Big HUD

**Show them in Dire Maul (tribute runs)** under **Big FD / combat indicators** is on by default. A row of large icons appears below your character, anywhere in Dire Maul, so you don't have to watch your bars:

**[Aspect] [Tracking] [Feign Death] [IN COMBAT / OUT OF COMBAT]**

- **Aspect / tracking**: your active aspect and tracking. A red **!** means none is on. A grey **?** means the game is hiding it and the addon hasn't seen you cast one yet. While buffs are hidden, it remembers your last aspect or tracking cast.
- **Feign Death**: a cooldown spiral and seconds left, with a flash when it's ready. The cooldown is hidden in combat, so the addon times it from your own casts. It learns the real "cast to ready" time, which is 6–7s longer than 30s here, so the countdown doesn't jump.
- **Combat badge**: shows whether you are in combat right now, so you can see the drop the moment it happens.

Change its size with **Indicator size**, or move and resize it with `/hh unlock`.

### Marker bar

The marker bar has eight raid-marker icons and a clear button, shown inside Dire Maul. Target a mob and click an icon to mark it. Right-click any icon, or click the X, to clear your target's marker. The buttons work in combat. The icon on your current target has a gold frame, and markers already on living mobs are bright. The client doesn't let addons place markers by themselves, so it never marks automatically. Toggle the bar with `/hh markers`.

### Run timer and log

A small panel shows inside Dire Maul (and anywhere while a run's clock is running). Move it with `/hh unlock`; turn it off under **Run timer and log** on the Dire Maul tribute options page.

- **Tribute run? Yes / No** for this instance. It switches the tribute assist (drink key, cues, HUD) on or off. Right-click either button to go back to auto (on when you're not in a group).
- **Solo, a run starts by itself** when you zone into Dire Maul. The exception is going back into the same instance after a King kill (to loot).
- **A run ends by itself** when the King dies, when you die, or when Dire Maul is reset. A death only counts once you are a ghost outside the instance, so Feign Death never counts as one. A King despawn doesn't end the run; it's counted.
- In a group, **Start run** starts the clock. **End run** (click twice) stops it by hand. After a run, the button becomes **New run**.
- **At King** and **Dogs dead** are checkpoints you click. Right-click one to clear it. *At King* also starts the King fight timer shown under the main timer.
- Logged by themselves: **King engaged** (each pull, numbered), **King despawned** (each reset), **King dead**, and your death. Pulling the King with no run going starts one, marked as auto-started.
- **New instance:** the addon reads the instance id from creature GUIDs on the way in. When it differs from last time, an unfinished run is closed as "new instance" and the *Tribute run?* answer resets. The "Dire Maul has been reset." message ends the run at once, and the answer resets on your next zone-in. GUIDs are hidden in the King's courtyard, so this works from the trash on the way. All Dire Maul wings share one map, so going into East or West counts as a different instance too.
- **Cho'Rush: Priest / Shaman / Mage**: pick his type on the panel (it turns red and asks when the King is pulled). Click it again or right-click to clear; you can still set it after the kill. The addon can't detect it by itself: enemy spells are hidden from addons in Dire Maul. The log shows kills, average King fight and despawns per type.
- **King fight log** (on by default, option *King fight log*): while the King is pulled, each run records a timeline of what addons can see: your casts (Feign Death, drinks, potions, everything else; Auto Shot only counted), FD resisted or broke early, drinks lost, combat drops, the King turning to you or on you (and for how long), your pet's boss tables, attack/passive state and death, and when the King starts a cast. HP, mana and which spell an enemy casts are hidden from addons in Dire Maul, so they're not in it. In the log, type a run number and press **Details** for its timeline.
- **The game's combat log** (option *Turn on the game's combat log during runs*, off by default): runs `/combatlog` from the start of a run to its end. That file (`Logs\WoWCombatLog*.txt`) has everything: every spell with names, damage, healing and HP. It's what Warcraft Logs uploads. This option hasn't been tested on Forever yet. If the game shows a "blocked" popup, turn it off and type `/combatlog` yourself.
- **Log** (or `/hh runs`) lists every run with date, tribute or not, result, total time, King fight time, engages, despawns, deaths and the checkpoint splits, plus your best and average tribute kills. Runs are saved per character in `WTF\Account\<account>\<realm>\<character>\SavedVariables\HunterHelper.lua` when you log out or `/reload`. `/hh export all` doesn't include them.

### Recording a run (HunterHelperDump)

`HunterHelperDump` is a separate debugging addon (in this repository, not in the release zip). It records a timeline of the fight, which was used to measure the timings above. In Dire Maul its **Tribute recorder** panel appears by itself (`/hhrec ui` toggles it anywhere): start recording at the King, click the event buttons as things happen, then stop and `/reload`. The timeline is saved in `WTF\Account\<account>\SavedVariables\HunterHelperDump.lua`. Full notes and findings are in [notes/DM-North-Tribute.md](notes/DM-North-Tribute.md).
