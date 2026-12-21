# OneForAll Extensions

[CurseForge](https://www.curseforge.com/projects/1892640) · [Download the latest ZIP](https://github.com/SideQuest-Guild/sidequest-oneforall-ext/releases/latest) · [Features and commands](curseforge/description.md)

Install OneForAll separately for the gear lists and Plugins tab. Extract `SideQuestClasses` and `SideQuestRuns` directly into `_forever_/Interface/AddOns/` and restart WoW. If you used the earlier SideQuest plugins, replace those folders and keep your `WTF` folder. Run Stats uses the same per-character history.

- `/sqloot brd` shows loot for Blackrock Depths. Pick another class with `/sqclasses mage`.
- `/sqruns` opens this character's run history, even without OneForAll. Run Stats needs an installed run logger such as OneForAll or ForeverDungeonJournal to import visits.
- `/sqruns charts jumps` compares Scholomance jump runs.

## Development

Run `for test in tests/*_test.lua; do luajit "$test" || exit 1; done` in the repository root. The Release workflow builds a test archive when started manually. Pushing a `v` version tag publishes the tested ZIP to CurseForge and GitHub Releases.
