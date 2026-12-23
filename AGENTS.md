# Leather Gear Solid

WoW: Forever guild addon, written in Lua 5.1. It keeps the raid team, raid nights, loot, and the guild bank in one window, shared only inside the guild.

## Tests

```
lua test/run.lua
```

Needs Lua 5.1 or LuaJIT.

## Delivery and release

- Bump `## Version:` in `LeatherGearSolid/LeatherGearSolid.toc` for every code change.
- Commit and push directly to `main`. Do not open a pull request unless asked.
- A push to `main` whose `.toc` version has no `v<version>` tag yet is tagged and published to CurseForge by `.github/workflows/release.yml`.
- The scheduled keep-alive in that workflow runs on the 1st of each month and publishes to CurseForge only after the repo has been idle for 28+ days, so automatic CurseForge releases happen at most once a month. A manual `workflow_dispatch` still always releases.
- Update notices stay on the addon's first page and are not shown as a center-screen popup.
