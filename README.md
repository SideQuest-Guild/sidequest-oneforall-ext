# OneForAll Extensions

[CurseForge](https://www.curseforge.com/projects/1892640) · [Download the latest ZIP](https://github.com/SideQuest-Guild/sidequest-oneforall-ext/releases/latest) · [Features and commands](curseforge/description.md)

Install OneForAll separately for the gear lists and Plugins tab. Extract `SideQuestClasses`, `SideQuestCosts` and `SideQuestRuns` directly into `_forever_/Interface/AddOns/` and restart WoW. If you used the earlier SideQuest plugins, replace those folders and keep your `WTF` folder. Run Stats uses the same per-character history.

- `/sqloot brd` shows loot for Blackrock Depths. Pick another class with `/sqclasses mage`.
- You get a big warning and sound when the top pre-raid item for your spec drops. Turn it off in Class Browser or with `/sqbis off`.
- Class Browser shows where each item comes from. Click a source to open the quest or vendor in Questie, or the boss or recipe in OneForAll.
- `/sqruns` opens this character's run history, even without OneForAll. Run Stats needs an installed run logger such as OneForAll or ForeverDungeonJournal to import visits.
- `/sqruns charts jumps` compares Scholomance jump runs.
- Upgrade Costs adds prices to OneForAll's Gear Planner. An addon with prices of its own can supply them with `SideQuestCosts.SetSource`; see the end of `SideQuestCosts/Costs.lua`.

## Development

Run `for test in tests/*_test.lua; do luajit "$test" || exit 1; done` in the repository root. Pushing a tag such as `v1.1.0` publishes the tested ZIP to CurseForge and GitHub Releases. Start the Release workflow with no input for a test archive. If a tag push never triggered a run, enter that tag to publish it. If only GitHub publication failed, rerun the failed job instead of uploading to CurseForge again.
