# Leather Gear Solid

A guild addon for World of Warcraft: Forever. It keeps the practical side of a raiding guild in one window: the raid team, raid nights with signups, and a loot system built on wishlists with priorities. It opens from the minimap button or `/lgs`. Guild chat and the guild key (J) stay with the game's own guild window.

Everything is shared only inside your own guild, over the guild's hidden addon channel. A player in another guild who runs the addon sees their own guild's data, never yours.

## The loot system

Every member keeps a wishlist. Number 1 is what you want most; higher numbers matter less.

1. Among the players in the raid, the lowest wishlist number wins the item.
2. On the same number, those players /roll 100 and the highest roll wins.
3. An item you receive leaves its number empty. The rest keep their numbers: nothing moves up.
4. A number is won once. Empty numbers are filled again when the officers unlock the lists for a new wishlist.

Rule 2 is the officers' to change, on their Wishlists page: the same number can go to whoever has received the fewest items instead. A change reaches every member's addon as it is made, and nobody has to update for it.

A member only ever sees their own wishlist, and no other is ever on a member's computer. The guild is told only a salted SHA-256 fingerprint of each list. Nobody sees another member's wishlist until the lists are locked, officers neither. At the lock the fingerprints are sealed, and each owner's addon whispers the list that gives the sealed fingerprint to the officers who ask for it. Officers pass the lists on among themselves: on the officers' channel where the guild's ranks keep officer chat to the officers, by whisper where they do not. The guild's wishlists, who wants a drop and the rolls for it are on the officers' pages alone.

Officers can lock the wishlists before a raid, by hand or at a time they set, change a member's wishlist while they are locked, hand out loot from the drop list and undo an award. A lock seals every list as it stood: the officers hold the sealed copy and it is the one that counts until they unlock, which they cannot do from inside a raid. What an officer did is only believed when an officer's own addon says it.

Nothing is lost on the way without someone being told:

- A member's own page says where their list stands under the lock: with the officers, not sent yet, or waiting for an officer.
- A list that is not the sealed one, because its owner changed it at a time the officer who locked had not heard of, is handed to the officers as that. It counts for nothing until an officer takes it into the lock, or leaves it.
- A member whose saved data are gone, or who plays on another computer, is handed their own locked list back by an officer's addon.
- An officer who was away when the lists were locked does not lock them again: the lists lock by themselves only once the guild has answered that officer's addon, and one officer at a time. Two seals made apart end up as one, with what was shown under either kept.
- The addon whispers itself once after logging in. Where the game does not carry whispers between addons, members and officers are told that no list can arrive.

## What is in it

**Guild**
- Home: what you still have to do, the next raid night, notices from the officers and guild news.
- Info: the message of the day, the guild information and everything that happened in the guild.
- Members: zone, rank and whether each member has the addon, with a card for the member you click: professions, raid place, wishlist and addon version.
- Groups: say what you are forming and which roles are missing; guildmates answer with one click.
- Polls: the officers ask, every member has one vote. A vote counts when the member's own addon says it, or an officer's: one that only a guildmate's addon passed on is shown as unconfirmed and is not counted.

**Raids**, under the headings Raid and Loot
- Raid team: who has which place, and how well each role is covered, with one team per raid size (ten, twenty, forty), each ten under its own heading and the raid leads in their own column; two teams of twenty can be looked at as one forty. It opens on the team your own place is in.
- Raid nights: answer Coming, Maybe or Can't, and see who else is coming. An answer that only a guildmate's addon passed on stands in a column of its own, Unconfirmed, until the member's own addon or an officer's says it; it is not counted.
- Gear check: item level, empty slots and missing enchants for each raider, found by name or role (neck, chest, legs, feet, wrist, hands, back, main hand and what is held in the off hand), and what each item is enchanted with: an enchant, an armor kit or the like.
- My wishlist: add items, then drag them into order or move them with Up and Down.
- The loot history: what went to whom, and who gave it. Which wishlist number it was handed out on is shown to officers only.

**Professions**
- Crafters: who in the guild has which profession. Click a crafter for all their recipes, a tab a profession; right-click to whisper.
- Recipes: shared by every member who runs the addon. One line an item with a count and who can make it, online first in their class colour; search by recipe or member, Known or Missing, one profession or All. Right-click a line to whisper an online crafter.
- Cooldowns: Mooncloth, Arcanite and the other transmutes, and the camp crafts like the Loom, show when each crafter is ready again.
- Bank: the guild bank as a member last saw it, searchable anywhere, with the gold in coin icons and when and by whom it was seen.

**Officers**
- Raid team setup: places grouped per ten, dragged between tens and teams, raid leads, a forty from two teams of twenty, and an Offspec Tank spec for warriors and paladins. A raider's class and spec are the raider's own: they go along when two raiders swap places, are kept when a place is emptied, and come back with the next place. A raider who leaves the guild is taken off the team by an officer's addon, and the place stays open with what it wants.
- Raid night planning with attendance, notices and polls. A notice posted as an alert is shown once to every member in a box, with a sound, also to those who log in later.
- Addon version: the officers ask everyone to run their version or newer, and whoever runs an older one is told once a day until they update.
- Secret notes: a private note on any player that only officers and the guild master see, the addon's own and apart from the game's officer note. It goes only over the officer channel, so members never receive it, and shows on the member card, the raid place card and when hovering a player's line. The Recruiter addon uses the same notes if officers have it.
- Wishlists: the wishlist lock, the lock time and how loot is handed out, with the two rules the officers can change, and any member's wishlist, to add to, take from and put in order.
- Guild wishlists: every raider's whole wishlist at a glance, team by team, in order, with what was received. Where a list has not come it says why: not online since the lock, or an addon too old to send it. A list changed too late for the lock is shown as it is, to take in or leave.
- Raid drops: each drop with who has it on a wishlist and on which number. Announce says in raid chat who gets it or who rolls, and from then on the page shows what each of them rolled, who wins, and every roll that should not have been made.

Guildmates who share their position show on the world map with their class icon.

Under Settings every member can turn off the alerts, the map, the sharing of the guild bank and the chat line for a new group.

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

The tests run several simulated clients in three guilds against each other: sync, permissions, late joiners, forged and stale messages, and every button on every page. `test/safety.lua`, run with them, is what a changed addon, an older version, a second character of the same account or an officer who was away can do, each in a guild of its own.

What the addon protects and what it does not is written down in `docs/forever-api.md`.

## License

MIT
