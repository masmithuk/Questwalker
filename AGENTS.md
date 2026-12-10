# Questwalker: notes for agents

Questwalker is a World of Warcraft addon for **WoW Forever** (a Classic-era client, `## Interface: 16001`). It is a 1-60 leveling guide that plans the next quest step from live game state and QuestieDB, then points an arrow at it. Lua 5.1, no embedded libraries. Optional dependencies: QuestieDB (quest data, needed for planning), Questie, Shortest Path Forever and TomTom.

The owner develops the addon and plays it, so bug reports arrive as in-game symptoms plus pasted chat output.

**Who does what:** Claude does all the development, commits, and pushes to `main`. The owner makes the release on GitHub's web page and does the UAT in game. A change isn't handed over until it's pushed. If a session can't push, say so straight away and why, rather than leaving commits only on the owner's machine.

## Checks

CI runs both of these. Run them before calling work done:

```sh
luacheck .            # 140-column limit, std lua51
lua5.1 tests/run.lua  # prints "N passed, M failed"
```

- **New test file:** add a `run("tests/test_x.lua")` line to `tests/run.lua`. Test files are not picked up by glob.
- **New source file:** add it to `Questwalker.toc`. Load order is namespace, locale, data, logic, UI, bootstrap.

## How a plan is made

Each module's header comment is the authoritative description. Read the header before editing a module. The planning pipeline, in order:

1. `Core/Character.lua` → `Core/Advisor.lua`: profile and guide band. The band's zones become the **allowed maps**.
2. `Guide/Engine.lua` `BuildContext` / `Replan`: drives everything else and caches the doable list between quest-state changes.
3. `Guide/Sources.lua` `DoableQuests` filters quests in this order:
   - level window (`greyGap` / `levelsAbove`) and `TooHard` (creature level), both through `levelOK`: group quests get `GROUP_LEVELS_EXTRA` more levels (`Sources.LevelRules`)
   - group-quest setting
   - QuestieDB `IsDoable`, then prerequisites (`ResolveNeeds`)
   - XP-per-minute floor (`FilterByRate`, `minRate`)
   - **Done together** (`Sources.DoneTogether`): a quest that shares enemies, a place (`SameArea`) or a zone's group run (`SameGroupRun`) with one you're on skips the rate floor and `maxDetour` (`GoesWithLog`), and is moved up among the pick-ups
4. `Sources.Collect` turns quests into steps. Pick-ups (`availableSteps`) apply these limits:
   - quest giver must be on an allowed map
   - `maxDetour`: yards from the giver to the nearest objective
   - `maxAccept`: nearest givers taken per pass
   - givers beyond those are offered "pass by" only
   - **grind step:** appears only when no quest steps exist at all
5. `Guide/Planner.lua`: merges steps at the same NPC, groups nearby objectives and orders them. Ordering is by distance, or by time for XP with `timeOrder`, using `Guide/QuestValue.lua`.

The pure modules (Planner, Advisor, QuestValue, GuideFormat) make no game API calls. Keep it that way, because the tests depend on it.

**`Sources.Explain` (`/qw why`) mirrors this pipeline check for check.** If you add, remove or reorder a filter, update Explain and `tests/test_why.lua` with it.

## Guides and rules

- **Built-in guides:** `Data/Routes.lua`. There is a Speedrun (base `efficient`) and a Story (base `story`) guide per starting area.
- **Rule defaults:** `GuideFormat.BASES`.
- **When a rule default changes, update every copy of it:**
  - `Guide/GuideFormat.lua` (header JSON example + `BASES`)
  - the README "Quests offered" table and `rules` row
  - `docs/CURSEFORGE.md`, including its rules table
  - tests that assumed the old window (`test_modes`, `test_autoquest`)
- **Quest XP rule:** a quest pays full XP down to 5 levels below you (`QuestValue.AdjustXP`). A `greyGap` above 5 adds only reduced-XP quests, and one below 5 drops full-XP quests.

## Diagnosing "why does / doesn't the guide suggest X"

Ask the owner for:

- `/qw debug`: character, guide, the maps the guide allows, doable count, quest log, step 1
- `/qw why <quest name or ID>`: the first check that excludes a quest, or where it sits in the plan
- `/qw arrow`: the travel plan, for arrow or route bugs

Positions come in three systems:

- QuestieDB: area IDs with 0-100 coordinates
- the game: uiMapIDs with 0-1 coordinates
- planning: world yards (`GameApi.GetWorldPosition`)

`Core/ZoneMap.lua` converts between them. It maps names to map IDs through `GameApi.GetZoneMaps()`, so a duplicate zone name can resolve to the wrong map.

Map IDs that come up often: Durotar 1411, The Barrens 1413, Loch Modan 1432, Redridge 1433, Westfall 1436.

## Tests

- **`tests/wow_mock.lua`** fakes the client and LibQuestieDB.
- **`T.fresh()`** starts a new client and addon for each test.
- **`tests/fixtures.lua`** `durotar(mock, opts)` builds a small world. By default it follows a test guide that keeps every quest in range. Pass `mode = "efficient"` or `"story"` to test the built-in guides; the character then becomes an Orc in Durotar.
- **`fixtures.login(ns)`** plans and returns `ns.Engine.state`.
- **`mock.printed`** captures chat output.
- **Gotcha:** the mock swallows `print`, so a debug script in the shell must write to `io.stderr`.

## Conventions

- Every file starts with `local _, ns = ...` and hangs its module on `ns`.
- Player-facing text lives in `Locales/enUS.lua` as `L.*`, with a `_FMT` suffix for format strings. Slash commands are listed in `L.HELP`.
- Comments, chat text and `CHANGELOG.md` entries are plain British English, written for players: say what changed for them, not how the code changed. The changelog follows Keep a Changelog. Unreleased work goes under `## [Unreleased]` at the top.
- Work on `main`: commit and push straight to `main`, with no feature branches or pull requests.
- Commit subjects are short and imperative, describing the behaviour (see `git log`). Commit or release only when asked. To release, follow `docs/RELEASING.md`; the `.toc` version must match the tag.
- **Releasing: run `scripts/release-check.sh` every time.** It fails if the commit isn't on GitHub's `main`, so never hand the owner a bare `gh release create` (a tag made before the push lands on the old commit; 0.9.29 and 0.9.30 both broke this way). If the check passes and you can release, run `scripts/release-check.sh --release`. If this session can't push (Cowork and cloud sessions often can't), say so plainly: the commit is only on the owner's machine and nothing is released. The owner releases from GitHub's "Draft a new release" page, not the CLI, so don't hand them release commands: report briefly what changed, the version set, and whether `main` is pushed. Only call a version released once the GitHub release has actually succeeded.
- WoW Forever can return "secret" values that error when compared. Read numbers from the client through `Util.SafeNumber`.
