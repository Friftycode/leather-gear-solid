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
- A push to `main` whose `.toc` version has no `v<version>` tag yet is tagged by `.github/workflows/release.yml`, and that tag is what gets published to CurseForge.
