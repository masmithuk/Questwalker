# Changelog

All notable changes are recorded here. The format follows [Keep a Changelog](https://keepachangelog.com/) and the project uses [Semantic Versioning](https://semver.org/).

## [0.9.30] - 2026-12-10

### Changed
- **Less hopping between zones.** The guide no longer bounces you between zones such as Duskwood, Loch Modan, Redridge and the Wetlands for a quest or two at a time. While the zone you're in still has 3 or more quests for you, a trip to a quest in another zone counts as there and back again, and so does a trip to a zone with fewer than 3 quests waiting. You finish where you are, then move on to a zone with enough to do. Training and other errands aren't held back.

## [0.9.29] - 2026-12-05

### Changed
- **Auto accept takes only the quests your guide uses.** Talking to quest givers in a city such as Stormwind no longer fills your log with quests the guide never sends you to. A quest is accepted if it's anywhere on your guide's list, including ones it will send you to later, so you aren't sent back for a quest you just turned down. Quick low-level quests the guide picks up on the way, and class quests, are taken too; anything below your guide's level window isn't. If you open the text of a quest that isn't on the list, chat says it was left to you. This setting ("Only accept quests my guide uses") is now on for everyone; turn it off in Settings to take every quest again.

### Fixed
- A group (elite) quest your guide offers is no longer turned down for being a few levels above you.

## [0.9.28] - 2026-12-04

### Changed
- **Hand-ins and pick-ups close by come first.** Before the guide sends you off to a class quest or anything else, it has you hand in and pick up quests within about 150 yards of you, whichever way they are. Before, only stops on the way to your next step counted, so a hand-in just behind you could wait until you came back.

## [0.9.27] - 2026-12-04

### Fixed
- **Picking up a quest you skipped brings it back.** If you skipped a "pick up" step and then took the quest anyway, it stayed hidden: no step for its objectives, even standing among its creatures. Accepting a quest now clears its skip.
- **`/qw why` says when a quest in your log is skipped**, instead of claiming it's planned.
- **`/qw why <name>` explains the quest you're on when several share a name**, such as the three parts of The People's Militia, instead of the first one in the list. Quests in your log come first, then ones you haven't done.

## [0.9.26] - 2026-12-03

### Changed
- **Speedrun offers quests down to 5 levels below you, not 2.** Quests pay full XP until they're more than 5 levels below you, so Speedrun was leaving good quests behind: at 17 in Loch Modan it could run out of quests and send you off to grind, with plenty of full-XP quests still around. Quests that pay poorly for their time are still left out by the XP-per-minute check.

- **Quests in the same place are picked up together.** A quest whose objectives are where you're already going, such as the boss of the murloc camp you're clearing, is picked up first and done in the same trip, the way quests sharing enemies already were. Speedrun's detour and XP-per-minute limits don't apply to it, since you're going there anyway. Quests whose creatures are all over the zone don't count.
- **A zone's group quests are done with the same group.** On a group (elite) quest such as A Dark Threat Looms, the zone's other group quests (Mercenaries, WANTED: Chok'sul) are picked up too. Group quests may also be up to 3 more levels above you than solo quests, so a group quest in your log isn't put on hold for being a little high. Turn group quests off in Settings and none of this applies.

### Added
- **`/qw why <quest name or ID>`** says why the guide does or doesn't offer a quest: already done or skipped, too low or too high for your guide, creatures too strong, a group quest with group quests off, an earlier quest needed first, poor XP for the time, a quest giver outside your guide's zones, objectives too far from the giver, or where it is in your plan. Send its output with a report when the guide skips a quest you expected.
- `/qw debug` lists the maps your guide's zones resolve to.

## [0.9.25] - 2026-12-02

### Changed
- **Speedrun's timing knows about flight paths, boats and zeppelins.** Getting to each step is now timed the way the arrow would take you: flight paths you know, boats, zeppelins, the tram, portals and a ready Hearthstone, at your mount or travel form speed. So a far quest a short walk from a flight master can beat a nearer one that's a long run, and quests on another continent are weighed by the real trip there instead of being left out. A quest's own trips (giver to objectives to hand-in) take a flight or boat too when that's quicker than running.
- `/qw debug` shows how long the first step takes to get to.

## [0.9.24] - 2026-12-02

### Changed
- **Speedrun picks the next step by time.** Each step is weighed by how long it takes for its XP: the run there, the work its quests still need (the kills or items left, then the walk to the hand-in) and handing in, set against what that XP is worth at the typical rate on offer. So "finish this kill quest or run that delivery?" is decided by which is quicker for the XP, not just which is nearer. Story still goes nearest first. Guides can turn this on or off with the new `timeOrder` rule; the `rateBonus` nudge isn't used with it, so it isn't counted twice.
- **Your travel speed counts.** The run there and each quest's travel time use your real speed: a mount (60%, or 100% for an epic one) once you can ride, or Ghost Wolf, Travel Form or Aspect of the Cheetah once you know them. Long deliveries get cheaper when you're fast, and the arrow weighs riding against flights at the same speed.
- `/qw debug` shows the speed and typical XP per minute being used, and the first step's XP and time to finish. `/qw arrow` shows the travel speed.

## [0.9.23] - 2026-12-02

### Added
- **Dangerous-zone warning.** When the next step is in a zone that starts 3 or more levels above you, such as a level 16 hand-in at Dun Modr in the Wetlands (20-30), the step says so and tells you to stick to the road. It's also said once in chat per zone each session, for the step you're heading for even when there are stops on the way. Caves and sub-zones use the zone they're in.

## [0.9.22] - 2026-12-01

### Fixed
- **The arrow sent you to the wrong boat.** Every Auberdine boat was placed on the same spot, which was the Menethil pier, so "take the boat to Rut'theran" could put you on the boat to Menethil Harbor, and from there the arrow carried on via Theramore. Each boat now leaves from its own pier: Rut'theran from the north pier, Menethil and Southshore from the south pier, and Stormwind from its own dock. Every dock, the tram stations and the Darnassus portal now use the exact spot you board from, taken from the game's own data (as collected by Shortest Path Forever), so the arrow takes you right to them.
- Crossing times now come from each boat's real timetable, so the arrow weighs boats against flights and walking more accurately.

### Added
- The arrow knows the Feathermoon Stronghold boat, the Steamwheedle Port - Powderfuse Port boat and the Zephras Isle skyships.

## [0.9.21] - 2026-12-01

### Added
- **Portals.** The arrow knows the portal between Rut'theran Village and Darnassus (both ways), and says "Take the portal to Darnassus". Rut'theran is treated as cut off from the rest of Teldrassil, as it is in game, so it's never a walk up the tree.
- **Journeys can chain rides.** The arrow now finds the quickest mix of walking, flights, boats, trams and portals in one go, so a trip like Auberdine to Darnassus is the boat to Rut'theran and then the portal.

### Fixed
- **Quick low-level quests weren't handed in.** A delivery picked up on the way (nothing to do but take it to someone else) could count as unfinished, because the game doesn't always mark those complete, and was then dropped as too low a level. It's now treated as ready to hand in as soon as you have it, so the hand-in is planned like any other.

## [0.9.20] - 2026-12-01

v0.9.18 and v0.9.19 didn't build (their tags didn't match the addon's version), so their changes are released here.

### Changed
- **No swimming to Teldrassil.** The arrow treated Teldrassil and Darnassus as part of Darkshore and planned to walk there from Auberdine across the sea. Islands are now known: getting on or off one takes the Rut'theran boat or a flight path you've learned. So for The Shade of Elura it's Ironforge, tram to Stormwind, boat to Auberdine, then the boat (or flight, once you know both flight paths) to Darnassus.
- **Trams, boats, zeppelins and flights are spelled out.** The guide step now has a "Travel:" line, such as "Travel: Take the tram to Stormwind (from Deeprun Tram), then take the boat to Auberdine docks (from Stormwind Harbor)". While you walk to the dock or flight master, the arrow says what it's taking you there for, not only which way to turn.

### Added
- **`/qw arrow`** prints what the arrow is planning: where you are, where it's heading, the flight paths it knows and each leg of the journey. If the arrow ever sends you somewhere odd, run it and send the output with your report.

### Fixed
- Release builds now stop with a clear message when the tag doesn't match the addon's version.

## [0.9.17] - 2026-12-01

### Changed
- **Travel matches WoW Forever's routes.** The arrow now knows the Deeprun Tram and the new Stormwind Harbor boat to Auberdine (its dock found from the NPC there), and that the Auberdine - Menethil - Southshore boat is a one-way loop. So from Ironforge to Darkshore it takes the tram to Stormwind and the boat from the harbour, instead of a long run to Menethil Harbor. The tram is also used just to get between Ironforge and Stormwind.
- **Class quests say so.** Their steps show "(Class)" after the quest name, so it's clear why the guide goes out of its way for them.

## [0.9.16] - 2026-12-01

### Fixed
- **The arrow pointing at the wrong zone for "go somewhere" quests.** For quests like Resupplying the Excavation (find Huldar on a road in Loch Modan) the guide used the game's quest marker, which for a quest in another zone is the next stop on the game's own route: a city exit, then a harbour. It now uses Questie's record of where the objective is done and lets the arrow plan the way there. The game's marker is still used when it's on the same map as the quest's spot, where it's the most precise.

### Added
- **Players nearby.** A new **Players** button in the guide window (or `/qw players`) runs a /who for players within a few levels of you in your zone and lists them, saying whether the zone is busy (a layer swap could help when mobs are scarce) or quiet (ask in chat for group quests). For each player:
  - **Whisper** opens your chat box with a ready message, either asking to group for the quest you're on or asking for an invite to swap layers. You press Enter; nothing is sent for you.
  - **Invite** invites them to your group.
  - **Ask in General** puts the same message in General chat, ready to send.
- Group quest steps point to the Players button.
- The game only allows a /who search from a click or key press, so it never runs in the background, and /who can't tell which layer anyone is on, so a layer swap means asking a few people.

## [0.9.15] - 2026-12-01

### Added
- **A shopping list at the Auction House.** When you're near an auctioneer, a step lists what your quests need that you could buy there instead of farming: what's left for quests you're on, and the full amount for the next quests the guide has lined up (less what's in your bags). Each item shows which quest it's for and, with Auctionator or TradeSkillMaster, roughly what it costs, with a total. Items sold by vendors and quest-only items are left off. Click Done when you've bought what you want. Turned off along with the other buying tips (Settings > "Suggest buying quest items").
- **Quick low-level quests on the way.** Quests below your level that are just a delivery or a word with someone, and still give some XP or reputation, are picked up when you pass their giver and handed in along the way, as long as both ends are in your guide's zones. They're never a trip of their own. Auto accept takes them even with "skip low-level quests" on, since the guide asked for them.

## [0.9.14] - 2026-11-28

### Fixed
- **Quests that are never offered stop coming back.** A quest whose giver doesn't offer it used to be suggested again after every level up, in case it needed the level, so a quest like An Apple Treat sent you back each level. Now it waits a level after the first miss, two after the second, and after the third the guide stops suggesting it and says so. Pick it on the Steps screen (or `/qw unskip`) to try again.

## [0.9.13] - 2026-11-28

### Fixed
- **"Set your hearthstone" when it's already set there.** The game names your hearthstone's place ("Goldshire"), but inside the inn the place is called something else ("Lion's Pride Inn"), so the guide thought you were bound somewhere else. It now knows you're bound at an inn when you set it there with Questwalker running, or when the bind's name matches any place name seen around that innkeeper.

## [0.9.12] - 2026-11-28

### Changed
- **Target icons.** The long Target buttons are now a row of small icons, one per group of creatures, with similar kinds sharing one (Forest Spiders and Venom Web Spiders on one spider icon; Defias Trappers and Smugglers on one). Each has a short label and, for a group, how many kinds it covers. Click targets the nearest; right-click goes to the next kind in that group. Hover for the kinds and your progress on each.
- **The Target button steps through the creatures around you.** Click to target the nearest creature you need; click again to move to the next one of that kind nearby, and so on. Before, each click jumped to a different kind of creature, so you never got past the first of each. Right-click switches to the next kind of creature in that group.

## [0.9.11] - 2026-11-28

### Fixed
- **Wandering off no longer takes the guide with you.** New quests used to come from your guide's zones *and* wherever you were standing, so a level 2 human in Stormwind was given Stormwind's quests instead of being sent back to Northshire. New quests now come only from the guide's zones for your level. Where you stand still counts for handing in finished quests and for grinding.
- **Quests that can't be picked up aren't suggested.** Questie's own hidden-quest list is now respected, and a short list of quests that can't be picked up on WoW Forever is skipped too (starting with Stormwind Library).

## [0.9.10] - 2026-11-27

### Fixed
- **Error flood in dungeons (could crash the game).** The check for quest givers with nothing to say (added in 0.9.7) read your target, which the game hides from addons inside dungeons. It errored, and because its timer only reset after a successful run, it then failed on every frame: thousands of errors a minute. It now skips dungeons, and reads targets safely everywhere.
- **Nothing can repeat an error every frame any more.** Everything Questwalker runs over and over (the guide's timer, the arrow, the compass, the world map numbers, the quest giver check) now reports its first error once and then pauses for 30 seconds, instead of retrying non-stop.
- The compass leaves out party names and classes when the game hides them.

## [0.9.9] - 2026-11-26

### Changed
- **Quests with the same enemies are taken together.** A quest whose enemies overlap with an unfinished one in your log, or with one you're about to pick up, is now picked up first so you do them in one go. For example, Red Leather Bandanas drop from the Defias that The People's Militia has you kill. These quests:
  - get a strong preference, and are taken even when they're far down your guide's list or not on it
  - jump ahead of the killing when their quest giver is within about 600 yards of you
  - say so on the step: "Same enemies as The People's Militia: take it first and do them together."

## [0.9.8] - 2026-11-26

### Added
- **Buy instead of farm.** Steps where you collect items now suggest buying what you still need when it can be bought:
  - **from a vendor**, when an NPC sells it: "Or buy 6 Linen Cloth from <vendor>, <zone>."
  - **on the Auction House**, when the item can be traded, with the going rate when an auction addon knows it (Auctionator or TradeSkillMaster, and Coin Forge once it shares its prices): "Or buy 6 Chunk of Boar Meat on the Auction House: about 9s (1s 50c each, Auctionator)."
  - Quest-only items can't be bought, so they get no tip. Turn the tips off with Settings > "Suggest buying quest items".

## [0.9.7] - 2026-11-26

### Fixed
- **Quests that need something first aren't a trip any more.** Before you're sent to a quest giver, the guide checks what the quest needs: an earlier quest, a profession level, reputation, a spell, an item in your bags, a quest it can't be taken with, or a holiday event.
  - Missing an earlier quest: the first quest in that chain you can take now is planned instead, weighed like any other quest (so Speedrun drops it if it isn't worth it), with "Leads to: ..." on its step.
  - Missing anything else: the quest waits.
  - Either way, the Steps list shows it as needing something first and says what.
- **Quest givers with nothing to say.** Talking to an NPC who has nothing for you opens no window, so the guide kept sending you back. If you stand next to the step's quest giver with them targeted and nothing opens for 8 seconds, the guide treats the quest as not offered yet and moves on. It checks again when you level up.
- **The "not offered" message says why** when the reason is known, instead of guessing.

## [0.9.6] - 2026-11-25

### Fixed
- **Every quest says what to do.** A quest with no counters to show (go somewhere, find someone, use an item) used to appear as just its name in a step. It now shows what the quest asks, or says to check the quest log if that isn't known.
- **"On your way to" shows what's there.** When a pick-up or hand-in comes first, the guide window now lists what you'll be doing at the step you're heading for, not just its name.

## [0.9.5] - 2026-11-25

### Changed
- **Widespread kill quests are done alongside others.** Quests whose creatures are found all over a zone (like Protect the Frontier) no longer get a trip of their own. When their creatures are found around a quest tied to one place (like A Bundle of Trouble), the two become one step that takes you to the place-tied quest, and the guide window says to kill the others as you go. Once the place-tied quest is done, the widespread one carries on by itself if it's still unfinished.

## [0.9.4] - 2026-11-25

### Changed
- **Hunting areas on the world map.** Where you need to kill creatures, the map now shades the area they spawn in (red for the step you're on, blue for later ones) with the step's number in the middle of each patch, instead of a pin at a single spawn. Quest givers, hand-ins and things you loot once (like the rifles in Treacherous Cold) keep their numbered pins.

## [0.9.3] - 2026-11-25

### Changed
- **Quests are picked up and handed in on the way.** If a quest giver or hand-in is no more than about 80 yards out of your way to the current step, you stop there first, nearest first, and the guide window says "On your way to: ...". This includes quests from much later in your guide's list, so you don't walk past a quest giver now and come back for them later. It doesn't happen for a step you've chosen yourself on the Steps screen, or for side quests the Story guide skips. Guides can change the distance with the new `onTheWay` rule (0 turns it off).

## [0.9.2] - 2026-11-21

### Fixed
- **Objectives in several places.** Quests like Treacherous Cold (three rifles on three bodies) showed only one spot. Every place you still need to go is now shown on the world map and the compass, all with the step's number, and the arrow takes you to the nearest:
  - objectives you've finished are left out (a rifle you've got isn't shown again)
  - objects you loot once (bodies, crates) with only a few spawns show every spawn, and drop off once you've been there
  - creatures show their nearest spawn and stay on the list until that objective is done

## [0.9.1] - 2026-11-20

### Fixed
- **Escort quests.** While an escort (like Missing In Action) is under way it's the step, called "Escort <name>", and the guide waits there: no arrow sends you off until the quest completes. If the escort fails, the step says to abandon the quest and pick it up again from its quest giver. The same goes for any other failed quest.
- **Flight paths weren't being learned.** Opening a flight map only taught the arrow about the flight master you were talking to. It now learns every flight path you've discovered from the map, matching each place to its flight master by position, or by name when the game doesn't give positions ("Lakeshire, Redridge" is Redridge Mountains). Open any flight map once to update it.

## [0.9.0] - 2026-11-19

### Added
- **Questwalker's own sat-nav arrow.** You no longer need another addon for directions. A small panel under the compass shows:
  - an arrow that turns as you do, green when you're facing the right way and red when it's behind you
  - the instruction: Go straight, Bear left/right, Turn left/right, Turn around, Arriving, You've arrived (with a ping)
  - the distance and roughly how long it'll take
- **Journey planning.** For long trips the arrow works out the quickest way and guides you one part at a time:
  - **flights** between flight masters you've found (it remembers each one when you open its flight map)
  - your **Hearthstone**, when it's ready and you've set it since installing this version
  - **boats and zeppelins** to other continents
  - the current part of the route is drawn as yellow dots on the world map **and the minimap**. The minimap dots follow its zoom, indoors and "Rotate Minimap", and stop at its edge. Turn them off with Settings > "Route line on the minimap".
- It's the automatic choice when Shortest Path Forever and TomTom aren't installed, and you can pick it in Settings > Waypoint arrow. Shift-drag to move it. The game's map pin is still placed on the step too.

### Changed
- No more "install Shortest Path Forever or TomTom" messages.

## [0.8.9] - 2026-11-18

### Fixed
- **Quests wrongly shown as ready to hand in.** The quest log is read more carefully: a quest only counts as ready when the game clearly says so, and never while it still has an unfinished objective. Some setups had every quest listed as "Turn in".
- **`/qw debug` shows your quest log:** for each quest, whether it counts as ready, what the game says, how many objectives are open, who takes it in and whether the game has a marker for it, plus the current step.
- **Hand-ins without Questie.** When the hand-in NPC isn't known (Questie missing or still loading), the step is now called "Turn in <quest>", the arrow uses the game's own quest marker, and it says to install Questie, instead of a bare "Turn in" with no map location.

## [0.8.8] - 2026-11-18

### Added
- **Compass bar** at the top of the screen, like ESO's. N, NE, E ... slide past as you turn, and it shows:
  - your next steps, numbered as in the guide window. 1 (gold) is the step you're on, and when it's behind you it waits at the edge of the bar with an arrow showing which way to turn. Hover a number for what to do and how far away it is.
  - your party members by name, in class colours. Hover for how far away they are.
  - Shift-drag the bar's left end to move it, or turn it off with Settings > "Compass at the top of the screen". It's empty inside instances, where the game doesn't give positions.
- **Step numbers on the world map.** Each of the guide's next steps gets a numbered marker where it happens: 1 (gold) is the step you're on, then 2, 3 and so on, matching the numbers in the guide window. Steps at the same spot share a marker ("1, 3"). Hover a marker to see its step. Steps in other zones show up when you look at the continent map. You can turn this off with Settings > "Number the steps on the world map".

### Changed
- **Class quests are never skipped.** They're offered at any level below you (they're never "too low"), even when your guide's quest list or zones don't include them, its skip list names them, or the giver is out of the way. Hiding group quests and the Speedrun XP-per-minute filter leave them alone too.
- **Class quests come first.** Picking them up, doing them and handing them in go ahead of other quests, unless a step from your guide's list is due.
- **Never suggested for abandoning.** Class quests in your log aren't listed as "too low to be worth it", and Abandon unrelated quests keeps them.
- **Auto accept** takes class quests even when they're grey or still too hard.

## [0.8.7] - 2026-11-18

### Added
- **Grind step:** when there are no quests left for your level, the guide says "Grind to level N", where N is the level at which its next quests open (or the next level band). It points at normal mobs around your level in your guide's zones, the Target button cycles through them, and it estimates the kills needed from your actual XP bar and rested XP. That includes "You have rested XP: kills give double until it runs out". The count updates as you gain XP, and the step goes as soon as quests are available again.

## [0.8.6] - 2026-11-18

### Added
- **Include group (elite) quests** setting (on by default). Turned off, group quests aren't picked up or sent your way; the guide window lists any in your log as "Group quests left out", and the Steps tab marks them. Group quests come from Questie's quest tags, or - before Questie has started - from elite creatures in the objectives.
- **Dungeons for your level** in the guide window, with a setting to turn it off.

### Changed
- **Class trainers** are suggested when one is in the zone you're in or within about 1,200 yards (it was 400, which you rarely got that close to). Trainer titles are matched loosely, so slightly different spellings still count.

## [0.8.5] - 2026-11-18

### Added
- `/qw debug` now says why the Target button is showing or hidden (e.g. "the current step is TURNIN, not a Complete step") and which creatures it found.

## [0.8.4] - 2026-11-17

### Changed
- **Speedrun weighs XP against time.** Each quest's XP per minute is estimated from the XP it gives you now (Questie's XP table, adjusted for your level the way the game does) and the time it takes: walking from the quest giver to the objectives and on to the hand-in, plus kills or items the quest text asks for (elites count as several kills). Speedrun skips quests paying less than half the typical rate on offer (new `minRate` rule, 50) and prefers the best ones (new `rateBonus` rule, 250 yards). Story is unchanged.

### Added
- **Elite tips:** when an objective is an elite, its step names it with its level and says how to solo it: pull it to the nearest friendly guards if they're within about 300 yards, or find a group.

## [0.8.3] - 2026-11-17

### Fixed
- **The Steps tab looked like the guide stopped in the 20s.** For the built-in guides it only listed your zones for this level band and the next. It now lists the whole guide, 1 to 60. The full list is worked out once per guide and character, only the rows in view are drawn, and opening the tab scrolls to where you are (or to the first quest you haven't done).

## [0.8.2] - 2026-11-17

### Fixed
- **Old low-level quests in your log** were still suggested (e.g. a level 8 quest at level 22). Unfinished quests more than the guide's grey limit below you (2 levels on Speedrun, 3 on Story) are no longer steps, and finished ones are only handed in when the quest giver is on your way. The guide window lists them as "Too low to be worth it", the Steps tab marks them, and **Abandon unrelated quests** now clears them too. Picking one with Go to this step still works.

## [0.8.1] - 2026-11-17

### Fixed
- **Quests too hard for your level** were still sent your way once they were in your log (e.g. "The Totem of Infliction", level 25, at level 22). A quest whose level, or whose creatures' level, is too far above yours now waits "on hold" until you're close enough: the guide window lists what's on hold and from which level, and the Steps tab marks it. Picking one with Go to this step overrides the hold.
- New quests are checked against their creatures' levels too, not just the quest's own level.

### Added
- Auto accept setting **Skip quests that are too hard for my level** (on by default).

## [0.8.0] - 2026-11-16

### Renamed
- **ForeverPath is now Questwalker** (the old name is taken on CurseForge). The addon folder is `Questwalker`, the slash commands are `/qw` and `/questwalker`, and the windows, key bindings and saved settings use the new name. Settings and your own guides saved under ForeverPath don't carry over automatically: export your guides from ForeverPath first, then import them into Questwalker. Guides exported from ForeverPath import fine.
- Releases are built and uploaded to CurseForge from GitHub when a version tag is pushed.

### Fixed
- **Hearthstone:** the guide suggested setting it at whatever inn you were near, even far from your quests. It now picks the inn nearest the middle of your current quest steps, and only suggests it while you're there.
- **Quests the NPC doesn't actually offer** (e.g. "Friend of the Library", which needs books first): when you talk to the quest giver and a quest the guide expected isn't in its list, the guide says so in chat, marks it "Not offered" in the Steps tab and moves on. It's checked again when you level up, or when you pick it with Go to this step.
- **Auto accept** could silently turn quests down: "only quests my guide would pick" was on by default and Speedrun's filters rejected many quests. It's now off by default (and turned off once on upgrade), so every offered quest is taken unless it's grey, repeatable or skipped.
- Auto accept no longer relies on Blizzard's gossip and quest windows to tell when a conversation ends, so dialog replacements such as DialogueUI don't stop it.
- `/qw debug` reports the auto accept settings and whether Questie's own automation is in charge.

### Removed
- **Hold to pause** for quest automation.

### Added
- **A Target button per creature:** when the current step needs several creatures, one extra button for each appears under the main Target button (up to 6 creatures in all), each with its own optional key binding. The main button still cycles through all of them.
- **Abandon unrelated quests** in Settings > Tools: abandons log quests that aren't on your guide's list or in its zones for your level and the next. Hand-ins, class quests and quests QuestieDB doesn't know are kept. Two clicks: the first lists them in chat.

### Changed (getting you from quest to quest)
- **Every class starts on Speedrun** for its race (Rogues used to start on Story).
- **Out-levelled your zone?** The step that takes you on says "You've out-levelled Durotar - head to The Barrens", and chat announces the move once.
- **No arrow addon?** The guide window, Home, Settings and a login tip tell you to install Shortest Path Forever or TomTom; a map pin marks the next stop until then.
- The Steps tab for the built-in guides lists the quests of your zones for this level and the next, so it stays short and quick.

### Changed (interface overhaul)
- **Home tab**, the new first tab: your character and guide, where you're levelling now and next, your current step, rested XP, class tips, dungeons for your level, and what every part of Questwalker does.
- **Guides per race:** a Speedrun and a Story guide, levels 1-60, for each starting area (Orc & Troll, Tauren, Undead, Human, Dwarf & Gnome, Night Elf, Skyborne). The Guides tab shows yours plus your own guides. Choices saved as "Efficient" or "Story" now mean your race's version.
- **Speedrun** is the quickest quest path to 60 for your race. **Story** now covers the important quests of each zone: quest chains first, no grey quests, and stand-alone side quests only when they're on the way (new `sidePenalty` rule).
- Main window tabs are now Home · Steps · Guides · Settings. The **Zones** and **Plan** tabs, following a single zone, and the **Change guide** button are gone.
- The guide window's buttons are Steps · Skip · Done. **Best step** lives on the Steps tab.
- **Settings:** the waypoint arrow and the pause key are dropdowns (they no longer overlap), the redundant "guide me step by step" switch is gone, and the columns stack when the window is narrow.
- **Resizable windows:** the main window, guide window and guide editor can be resized from the corner, everything inside adjusts, and the sizes are remembered.

### Fixed
- A brand-new character could see "No steps right now" instead of its first quest. Questie finishes starting up a few seconds after login, and until then its quest-availability and zone answers are empty. Questwalker used those answers and remembered them. Now it uses its own checks until Questie has started, doesn't remember failed zone lookups made in the meantime, and plans again the moment Questie is ready.
- Quest givers listed under a starting sub-zone (Valley of Trials, Echo Isles, Northshire, ...) are placed on their zone's map.
- `/qw debug` prints what the guide sees (guide, QuestieDB state, your map, quests available) for bug reports.

### Added
- **Steps that aren't quests in your own guides**: note, buy, train, set hearth and go to a spot, placed anywhere in the quest list. Add them in the editor's Quests tab (with **Use my location**) or in JSON as `{ "step": "goto", "text": "...", "zone": "Durotar", "x": 52.0, "y": 41.5 }`. They come up in order once the quests before them are dealt with. Train and hearth clear themselves at the trainer or innkeeper, go to clears when you arrive, and the rest are ticked off with Done. They're listed in the Steps tab too.
- **Best step** button in the guide window and the Steps tab (and `/qw best` or `/qw lost`): if you're lost, it drops any chosen or held step and picks the best one from where you're standing.
- **Steps tab**, the first tab of the main window: every quest in your guide in order, with where you are, what's done, skipped and missed (available quests you've moved past). Filter by All, To do, Skipped & missed or Done.
- **Go to this step** (or double-click) makes any quest in the list the current step until it's done, and says why if you can't do it yet. Skip, Unskip and Undo last skip work from the list.
- **Service steps** in the route, only when they're due and you're within about 400 yards:
  - Train at your class trainer.
  - Set your hearthstone at a nearby innkeeper when it's bound elsewhere.
  - Train a profession you've learned when you're near its skill cap and old enough for the next rank.

### Changed
- Quests whose objectives are in the **same area** are now one step ("Complete: Cutting Teeth & Wayward Weapons"), listing every quest's objectives. The arrow points at the nearest part, and the Target button cycles through all of their creatures.
- The **Target button** only shows the current step's creatures and hides on steps without any.
- The guide window's Back button is now **Steps**, which opens the list. Undo last skip lives in the Steps tab.
- A guide's `note`, `buy` and `hearth` steps are now steps in the route that you tick off with Done. Its `train` steps make class training due from that level.

### Removed
- The reminders list and the built-in reminders (bags, talents, First Aid, Riding, dual spec). Level milestones are still announced in chat.

## [0.7.0] - 2026-11-15

### Added
- **Back** button in the step guide window, plus `/qw back`. It undoes the most recent skip, or a hand-ticked reminder, and makes that step current again. Press it repeatedly to keep going back. Undoing a skipped training step restores your training level. The last 50 actions are kept per character.

### Added
- Guides can have their own **quest list**. The step guide follows it in order: the next three listed quests get a strong head start, and hand-ins and objectives still fit in by distance. When nothing on the list is available, the guide's zones take over.
- New guide editor:
  - **Quests** tab: the guide's quests with level and zone, Top/Up/Down/Bottom/Remove, and QuestieDB search by partial name or quest ID with "Add after selected".
  - **Details** tab: name, author, description, and Story or Efficient.
  - **JSON** tab: everything else, including zones, rules, skipped quests and steps.
- Viewing a built-in guide shows the full quest list it picks for your character. Copying one turns that list into your own editable list.
- Quest search across all of QuestieDB, so you can write guides for other races and factions too.

### Changed
- Guides are now **JSON** (format version 2) for export and import, and are saved as plain data. JSON has line and column errors, path-based messages (for example `quests[2].id must be a whole number`), and allows trailing commas and `//` comments.
- 0.6 text guides are converted automatically when they load or are imported. Their "priority quests" become the start of the quest list.

### Removed
- "Priority quests". Put those quests at the top of the quest list instead.

## [0.6.0] - 2026-11-15

### Added
- Your own guides. Every guide, built-in or yours, is plain text in a documented format: header, rules, level bands per faction, notes, skip and priority quest lists, and custom reminder steps.
- **Guides** tab, the guide library: use, edit, view, copy, create, delete (with confirmation), export and import.
- Guide editor window. It has Check and Save with line-numbered errors, export (text pre-selected for Ctrl+C), import and read-only view with "Copy & edit".
- Guides' skip lists, priority quests and custom steps drive the step guide and auto-accept.
- Player guides are saved account-wide. The parser never runs code and strips `|` escape codes.

### Changed
- The old zone browser is now the **Zones** tab, with "Follow this zone". The main window shows the current guide with a "Change guide" button.
- `/qw route` accepts any guide's id or name.

### Removed
- Dungeon mode. Characters using it move to Efficient. The "Run (dungeon)" step for dungeon quests already in your log is kept.

## [0.5.0] - 2026-11-15

### Changed
- The Target button now cycles. Each press targets the next quest creature, from nearest to furthest, then starts again. It works in combat through a secure pre-click snippet and moves one step per press in either key-down mode. The label shows the next target and its position, such as "(2/3)".
- Shift + left-drag moves the Target button, and Shift-clicks no longer target anything.

### Added
- Auto accept and auto turn-in when talking to quest givers. Finished quests are handed in first. Handles the gossip list, the older quest greeting, quest text, the progress check and the reward window.
- Safeguards:
  - Hold Shift (configurable) to pause for a conversation.
  - Never picks between several rewards or pays gold.
  - Ignores quests shared by players.
  - Tries each quest once per conversation, so a full log can't loop.
  - Stands aside when Questie's own automation is on.
- Accept filters: skipped quests, grey quests, repeatable quests, and "only quests my mode would pick", which uses the mode's level window, Efficient's detour limit and Dungeon mode's dungeon quests.
- Quest automation column in the Settings tab.

## [0.4.0] - 2026-11-13

### Changed
- The three routes are now three modes with their own rules, all in `Data/Routes.lua`:
  - **Story (Completionist):** every zone and every quest in a wide level range, with chain follow-ups first.
  - **Efficient (Speedrun):** dense zones, worthwhile quests only, no objectives more than 350 yards from their giver, and hand-ins first.
  - **Dungeon:** every quest for dungeons in your range from anywhere, filler quests only near entrances, and dungeon pickups first.
- Saved route choices carry over (Classic becomes Story, Frontier becomes Efficient). Switching mode clears the chosen guide.
- Planner bonuses come from the mode's rules instead of being hard-coded.

### Added
- Dungeon mode's guide browser lists dungeons, each with its entrance zone and quests.
- **Run (dungeon)** steps merge your log's quests for the same dungeon.
- Shortest Path Forever waypoint provider. It's used first when installed and takes the next steps as one held, multi-stop journey, sent again after combat. TomTom, then the map pin, are the fallbacks.
- Target button with a keybinding. It's a secure macro button that targets the nearest creature you still need for an objective, including droppers of quest items. It updates only out of combat.

## [0.3.0] - 2026-11-13

### Added
- Minimap button: left-click toggles the step guide, right-click opens the main window, and you can drag it around the minimap edge.
- Guide browser (Guides tab): every zone guide on your route, with level range and progress. Selecting a guide lists its quests with level, quest giver and your status. **Follow this guide** or **Automatic** picks what the step guide follows.
- Settings tab with checkboxes and buttons for every option: guide on or off, guide window, minimap button, announcements, waypoint arrow, bring back skipped quests, and reset positions.
- **Guides** button and an active-guide header in the step guide window.

### Changed
- The main window is now tabbed (Guides, Plan, Settings). Slash commands still work but aren't needed.
- XP updates only redraw the Plan tab. The guide browser redraws when quest state changes.

## [0.2.0] - 2026-11-13

### Added
- Step-by-step guide window that takes you from quest giver to quest giver: accept, complete and turn in, with live objective progress.
- QuestieDB integration through the documented `LibQuestieDB` API (contract 4). It finds quest givers, quest enders and objective locations, and checks race, class, faction, level and prerequisites. Questie's own availability check is used when the full Questie addon is loaded.
- Walking-route ordering: nearest step next, a small preference for hand-ins, a current step that stays put, and re-sorting after you've walked about 150 yards.
- New quests are limited to your current route band's zones plus the zone you're in.
- Class training steps every two levels, pointing to your nearest class trainer. Opening the trainer completes the step.
- Reminders for hearthstone, bags, talents, First Aid, Riding, dual spec and some class-specific steps.
- Waypoints through TomTom (which also drives TomTom-based path addons) or the built-in map pin: `/qw waypoints`.
- `/qw guide`, `/qw skip`, `/qw done` and `/qw unskip` commands.
- Tests for the planner, the QuestieDB adapter and the engine, using fake QuestieDB and TomTom.

### Changed
- Saved variables schema 2 adds guide settings. Existing settings are kept.
- Eligibility checks are cached between quest-state changes, so kills and loot don't trigger a full rescan.

## [0.1.0] - 2026-11-13

### Added
- Detects race, class, faction and level, including the Skyborne and the new Forever race/class combinations.
- Three leveling routes: Forever Frontier, Classic Questing and Dungeon Runner.
- Leveling spec, alternative spec, tier and tips for each class.
- Dungeon suggestions for your level, with the new Forever dungeons tagged.
- Rested XP and XP-to-level display.
- Chat announcements when you enter a new band or reach a milestone.
- `/qw` slash commands and an addon compartment entry.
- Unit tests with a mocked WoW API, luacheck configuration and GitHub Actions CI.
