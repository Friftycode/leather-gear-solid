# Leather Gear Solid

A guild addon for WoW: Forever. It puts the raid team, raid nights with sign-ups and the guild's loot system (wishlists, soft reserve, open roll or loot council) in one window, along with the guild's members, professions and bank.

Everything is shared over your guild's addon channel, so only guildmates who run the addon see it. Each member's addon only takes in what that member can see: officers' notes go only between officers, and raid nights, teams, loot history, gear and raid logs only between the raiding ranks. A member who loses a rank has that rank's data removed from their addon.

![Home page](assets/screenshots/01-home.png)

## Install

Get it from [CurseForge](https://www.curseforge.com/wow/addons/leather-gear-solid), or copy the `LeatherGearSolid` folder into `World of Warcraft/_forever_/Interface/AddOns`.

Open it with `/lgs`, the minimap button or a key you set under Settings.

## Features

**Raids**
- Raid teams of 10, 20 and 40 with roles, specs and raid leads. Each player's line shows which raids they are already saved to.
- As many tanks, healers and damage dealers as you like: a role comes from the spec and an officer can change it, along with what else a player can do. Teams count tanks, healers, melee and ranged.
- Raid nights with sign-ups and attendance.
- Gear check: item level, empty slots, missing enchants and the Onyxia key.
- Raid logs: each pull read from the game's own damage meter and shared with the guild, one log per raid group. Damage (on bosses or by enemy too), healing, damage taken, per second figures, deaths with their last hits, dispels, interrupts, each player's abilities, and a short account of each wipe.
- Why we wiped: each pull's deaths on a timeline, where the wipe began, what killed the first ones with the raid guide's tip for it, and every pull on the boss side by side.
- The game's combat log turns itself on in guild raids for Warcraft Logs, and off a while after the raid group breaks up. It never stops or restarts a log someone else started: a log you or another addon already runs is left alone, one you turn off with /combatlog stays off for that raid, and with Archon Logger or another logging addon loaded the log is left to it. Raids where guildmates join another guild are left out.

**Loot**
- The officers pick the guild's loot system: wishlists, soft reserve, open roll or loot council.
- Wishlists ranked by number. The lowest number in the raid wins; ties roll, or go to whoever has had the least loot if the officers choose that.
- Soft reserve: each member reserves 1 to 4 items, and everyone in the raiding ranks sees who reserved what. One reserver in the raid gets the drop; several roll; a drop nobody reserved is an open roll. With SR+ a reserver gains points on an item each time it goes to someone else, added to the next roll on it.
- Loot history, and a page that explains the rules of the guild's system with an example.

**Guild**
- Home page with your next raid, your place and the officers' notices.
- About you: your gear slot by slot against the best in slot list of your spec for this season (Tier 1 raids or pre-raid, from BiS Forever) and where each piece drops, with your raid place, item level and enchants.
- Members, guild bank, polls, and guildmates on the world map.
- Crafters and recipes shared by everyone who runs the addon, with cooldowns.

**Officers**
- Team setup, raid night planning, notices, polls and secret notes on players.
- In Edit raid teams: invite a team, sort the raid into its groups, see which raid buffs, boss debuffs and party buffs the team brings, save and load setups or go back to an earlier day, split a team evenly in two, and see who sat out the most nights. A player in two teams is marked.
- Set each member's spec, pick the loot system, lock the wishlists or reserves and hand out loot from the drop list. Rolls are read from chat, with SR+ points added.
- Delete a raid log, one pull or its trash for the whole guild.
- Export the member list for a spreadsheet, filter it by guild rank, and set raid friends from it, with a search by name.
- Inactive: members who have not been online for 7, 14, 30, 60 or 90 days, 30 by default, longest away first, with notes and any follow-up already written.
- Joins and leaves: who came and went, and for each leaver the raid team, group and role they left from.
- Right-click a player on the raid team page or the officers' member list to write a secret note or a follow-up. Follow-ups wait on their own list until an officer marks them done.

![Raid team](assets/screenshots/05-raid-team.png)

## How the wishlists stay private

Before the lock, a member's addon only tells the guild a salted SHA-256 fingerprint of their list, so nobody sees another member's wishlist, officers included. At the lock the fingerprints are sealed, and each member's addon sends its list to the officers, who can check it against the seal. Members never receive anyone else's list.

The details, and what WoW: Forever allows an addon to do, are in [docs/forever-api.md](docs/forever-api.md).

![My wishlist](assets/screenshots/08-my-wishlist.png)

## Development

The tests need Lua 5.1 or LuaJIT:

```
lua test/run.lua
```

They run several simulated clients in three guilds against each other, covering sync, permissions, late joiners, forged messages and every button on every page. `test/safety.lua` runs with them.

## License

MIT
