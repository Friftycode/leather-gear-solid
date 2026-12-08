# Leather Gear Solid

A guild addon for World of Warcraft: Forever. It keeps the practical side of a raiding guild in one window: the raid team, raid nights with signups, and a loot system built on wishlists with priorities. It opens from the minimap button or `/lgs`. Guild chat and the guild key (J) stay with the game's own guild window.

Everything is shared only inside your own guild, over the guild's hidden addon channel. A player in another guild who runs the addon sees their own guild's data, never yours.

## The loot system

Every member keeps a wishlist. Number 1 is what you want most; higher numbers matter less.

1. Among the players in the raid, the lowest wishlist number wins the item.
2. On the same number, the player who has received less loot wins.
3. If that is the same too, they roll for it.
4. An item you receive leaves your wishlist, and the rest move up.

Nobody sees another member's wishlist until the lists are locked, officers neither: until then each list travels as a salted SHA-256 fingerprint, and at the lock the owner's addon shows the list that gives the sealed fingerprint. Officers can lock the wishlists before a raid, by hand or at a time they set, change a member's wishlist while they are locked, hand out loot from the drop list and undo an award. A lock seals every list as it stood: the officers hold the sealed copy and it is the one that counts until they unlock, which they cannot do from inside a raid. What an officer did is only believed when an officer's own addon says it.

## What is in it

**Guild**
- Home: what you still have to do, the next raid night, notices from the officers and guild news.
- Info: the message of the day, the guild information and everything that happened in the guild.
- Members: zone, rank and whether each member has the addon, with a card for the member you click: professions, raid place, wishlist and addon version.
- Groups: say what you are forming and which roles are missing; guildmates answer with one click.
- Polls: the officers ask, every member has one vote.

**Raids**, under the headings Raid and Loot
- Raid team: who has which place, and how well each role is covered, with one team per raid size (ten, twenty, forty), each ten under its own heading and the raid leads in their own column; two teams of twenty can be looked at as one forty. It opens on the team your own place is in.
- Raid nights: answer Coming, Maybe or Can't, and see who else is coming.
- Gear check: item level, empty slots and missing enchants for each raider, found by name or role (neck, chest, legs, feet, wrist, hands, back, main hand and what is held in the off hand), and what each item is enchanted with: an enchant, an armor kit or the like.
- My wishlist: add items, then drag them into order or move them with Up and Down.
- Guild wishlists, Raid drops and the loot history.

**Professions**
- Crafters: who in the guild has which profession. Click a crafter for all their recipes, a tab a profession; right-click to whisper.
- Recipes: shared by every member who runs the addon. One line an item with a count and who can make it, online first in their class colour; search by recipe or member, Known or Missing, one profession or All. Right-click a line to whisper an online crafter.
- Cooldowns: Mooncloth, Arcanite and the other transmutes, and the camp crafts like the Loom, show when each crafter is ready again.
- Bank: the guild bank as a member last saw it, searchable anywhere, with the gold in coin icons and when and by whom it was seen.

**Officers**
- Raid team setup: places grouped per ten, dragged between tens and teams, raid leads, a forty from two teams of twenty, and an Offspec Tank spec for warriors and paladins. A raider's class and spec are the raider's own: they go along when two raiders swap places, are kept when a place is emptied, and come back with the next place. A raider who leaves the guild is taken off the team by an officer's addon, and the place stays open with what it wants.
- Raid night planning with attendance, notices, polls and the loot rules.
- Secret notes: a private note on any player that only officers and the guild master see, the addon's own and apart from the game's officer note. It goes only over the officer channel, so members never receive it, and shows on the member card, the raid place card and when hovering a player's line. The Recruiter addon uses the same notes if officers have it.
- Wishlists: any member's wishlist, to add to, take from and put in order.

Guildmates who share their position show on the world map with their class icon.

WoW: Forever lets only its own guild window change a rank, a note, the message of the day or who is in the guild. Where your rank may do that, a button takes you there. What an addon may and may not do on Forever is written down in `docs/forever-api.md`.

## Commands

- `/lgs` opens the window.
- The minimap button opens it too.

## Install

Install it from [CurseForge](https://www.curseforge.com/wow/addons/leather-gear-solid), or copy the `LeatherGearSolid` folder into `World of Warcraft/_forever_/Interface/AddOns`.

What the addon shows comes from the guildmates who are online with it. While that comes in, after logging in, with the addon new or after joining the guild, the window says Receiving guild data ..., and so does a list that is still empty.

## Tests

```
lua test/run.lua
```

The tests run several simulated clients in three guilds against each other: sync, permissions, late joiners, forged and stale messages, and every button on every page.

## License

MIT
