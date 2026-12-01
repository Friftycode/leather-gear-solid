# Leather Gear Solid

A guild addon for World of Warcraft: Forever. It opens on the guild key (J) in place of the game's guild window and keeps everything a raiding guild needs in one place: guild chat with the member list beside it, the raid team, raid nights with signups, and a loot system built on wishlists with priorities.

Everything is shared only inside your own guild, over the guild's hidden addon channel. A player in another guild who runs the addon sees their own guild's data, never yours.

## The loot system

Every member keeps a wishlist. Number 1 is what you want most; higher numbers matter less.

1. Among the players in the raid, the lowest wishlist number wins the item.
2. On the same number, the player who has received less loot wins.
3. If that is the same too, they roll for it.
4. An item you receive leaves your wishlist, and the rest move up.

Officers can lock the wishlists before a raid, hand out loot from the drop list and undo an award.

## What is in it

**Guild**
- Chat: guild chat with the server's own history and the member list on the right, as in the game's guild window. Click a member and their card opens beside the window.
- Home: what you still have to do, the next raid night, notices from the officers and guild news.
- Info: the message of the day, the guild information and everything that happened in the guild.
- Members: zone, rank and professions, with a card for the member you click.
- Groups: say what you are forming and which roles are missing; guildmates answer with one click.
- Polls: the officers ask, every member has one vote.

**Raids**
- Raid team: who has which place, and how well each role is covered.
- Raid nights: answer Coming, Maybe or Can't, and see who else is coming.
- Gear check: item level, empty slots and missing enchants for each raider.

**Loot**
- My wishlist, Guild wishlists, Raid drops and the loot history.

**Workshop**
- Professions: who in the guild can make what.
- Bank: the guild bank as a member last saw it, searchable anywhere.

**Officers**
- Raid team setup, raid night planning with attendance, notices, polls and the loot rules.

Guildmates who share their position show on the world map with their class icon.

WoW: Forever lets only its own guild window change a rank, a note, the message of the day or who is in the guild. Where your rank may do that, a button takes you there. What an addon may and may not do on Forever is written down in `docs/forever-api.md`.

## Commands

- `/lgs` opens the window.
- The guild key (J) opens it on the chat page. This can be turned off under Settings.

## Install

Install it from [CurseForge](https://www.curseforge.com/wow/addons/leather-gear-solid), or copy the `LeatherGearSolid` folder into `World of Warcraft/_forever_/Interface/AddOns`.

## Tests

```
lua test/run.lua
```

The tests run several simulated clients in two guilds against each other: sync, permissions, late joiners, and every button on every page.

## License

MIT
