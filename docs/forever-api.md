# What WoW: Forever lets an addon do

Checked on 2026-12-01 against three things: the game's own interface code and API documentation
(wow-ui-source, live branch), the API wiki (warcraft.wiki.gg), and what other guild addons for WoW: Forever
found in game (GuildOS, DragonGildMaster, ForeverGuild, GuildWatch, NilbasForever).

## Refused to addons

These raise "blocked from an action only available to the Blizzard UI", from a click too. The addon never
calls them. Where a rank may do the thing, the addon opens the game's own guild window (`UI.GameGuildWindow`).

| What | Call | Seen by |
|---|---|---|
| Change a rank | `C_GuildInfo.SetGuildRankOrder`, `Promote`, `Demote` | this addon in game (2026-12-01), GuildOS, wiki (#protected) |
| Public and officer note | `C_GuildInfo.SetNote` | GuildOS, DragonGildMaster, ForeverGuild, Blizzard forum |
| Remove from the guild | `C_GuildInfo.RemoveFromGuild`, `Uninvite` | GuildOS |
| Invite to the guild | `C_GuildInfo.Invite` | GuildOS (direct call, secure macro, chat line and saved macro all refused) |
| Message of the day, guild information | `C_GuildInfo.SetMOTD`, `SetInfoText` | GuildOS (#377) |

There is no `COMBAT_LOG_EVENT_UNFILTERED` for addons: the raid logs read the game's damage meter instead
(see Works).

The guild slash commands (`/gpromote`, `/gdemote`, `/gremove`, `/ginvite`, `/gmotd`) are not registered on
Forever, so a secure macro button cannot run them either (DragonGildMaster). A popup of the game's own
(`StaticPopup_Show`) opened by an addon runs its accept with the addon's taint, so it is refused too.

## Works

| What | Call | Notes |
|---|---|---|
| Guild list | `GetGuildRosterInfo`, `C_GuildInfo.GuildRoster`, `SetGuildRosterShowOffline(true)` | 8th return is the officer note, 17th the GUID |
| Role behind the crown, main professions | `C_Club.GetClubMembers`, `GetMemberInfo`, `FocusMembers`, `AreMembersReady` | secret in a chat lockdown; the profession skill is always 1 on Forever and is left out |
| Message of the day, guild information (read) | `C_GuildInfo.GetMOTD`, `GetInfoText` | the old globals are deprecation aliases |
| Guild chat history | `C_Club.GetMessagesBefore` and friends | secret in a chat lockdown |
| Send guild or officer chat | `C_ChatInfo.SendChatMessage(text, "GUILD")` | from a key press or a click |
| Whisper, group invite | `ChatFrame_SendTell(name)`, `C_PartyInfo.InviteUnit(name)` | the bare name, surname and all |
| Addon messages | `C_ChatInfo.SendAddonMessage(prefix, text, "GUILD")` | not in a chat lockdown |
| Fight numbers | `C_DamageMeter.GetAvailableCombatSessions`, `GetCombatSessionFromID`, `GetCombatSessionSourceFromID` | the game's own meter; every value is secret until the fight is over for the player |
| Last hits before a death | `C_DeathRecap.GetRecapEvents`, `GetRecapMaxHealth` | by the recap id the meter's Deaths list gives; the first event is the killing blow |
| Boss health at a wipe | `ENCOUNTER_END`, 6th argument | `remainingHealthPercent` per boss unit; `UnitHealth` of a boss is always secret |
| The combat log file | `LoggingCombat(true)` | ignored for about ten seconds after a loading screen, reports the new state late, five calls in ten seconds for all addons together |
| Open the game's guild window | `ToggleGuildFrame()` | not in combat; nothing else of that window is touched, or it taints |
| The guild key | `SetOverrideBindingClick` | not in combat. Not used: the key is left to the game |

A frame with a secure button in it cannot be closed in combat, so the window has none.

## The window's art

The window is built from the same parts as the game's profession window, read from the interface source of
build 1.60.1 (71139), branch `forever` of Gethe/wow-ui-source. The Forever flavor is called `camelot` there.

| Part | Template or art | Where the game uses it |
|---|---|---|
| Frame, title, portrait, close button | `PortraitFrameTemplate` | `ProfessionsFrameBase` |
| Backdrop | atlas `Profession-Background-Overview` on `Bg`, set with `SetTextureWithAddressModeOptions`; `TopTileStreaks` hidden | `ProfessionsMixin:OverrideArt` (Camelot) |
| Name tabs on top | `TabSystemTopButtonTemplate`, which asks its parent for `GetTabWidthConstraints`, `SetTab` and `PlayTabSelectSound` | `TabSystemTemplate` |
| List on the left | atlas `Professions-background-summarylist` | `ProfessionsRecipeListTemplate` |
| Heading in the list | `ListHeaderVisualTemplate` (`SetHeaderText`, `SetTitleColor`, `CollapseButton:UpdateCollapsedState`) | `ProfessionsRecipeListCategoryTemplate` |
| Picked line, line under the mouse | atlases `Professions_Recipe_Active`, `Professions_Recipe_Hover` | `ProfessionsRecipeListRecipeTemplate` |
| Inset on the right | atlas `common-insideframe`, anchored to the pane | `SchematicFormCraftingTemplate` (Camelot), the who list, the character sheet |
| Red button | `SharedButtonSmallTemplate` (atlas `128-RedButton`) | `ProfessionsCraftingPageMixin:GetButtonTemplate` (Camelot) |
| Search box | `SearchBoxTemplate` | the recipe list |
| Filter button | `DropdownButton` with `WowStyle1FilterDropdownTemplate`, filled with `SetupMenu` and `CreateCheckbox` | the recipe list |

The portrait is a 62 by 62 texture under a round mask (`PortraitContainer.CircleMask`), but what shows is the hole of the ring Forever draws over it: 48 across, with its middle 1.25 left of and 2.5 above the middle of the texture (measured in the game against a known texture). `Art/Portrait.tga` fills the whole square and draws its mark around that point. `SetPortraitToAsset` is a plain `SetTexture` on this client. The game draws a `.tga` with no smaller copies of it, so a texture much larger than its place on screen comes out grainy: `Portrait.tga` is 128 for a 62 place, `Minimap.tga` 32 for a 23.5 place.

The minimap button library (LibDBIcon) sets a square icon 18 across under the ring. On Forever the ring's hole is 21 across and the ring 25.5, and the library's icon sits 1.25 right of and 1 below the hole's middle (measured twice in the game, the second time against an icon moved by a known amount). A square game icon hides that; a round one shows it. `UI.lua` moves our icon onto the hole and makes it 23.5 across, so its edge ends under the ring. `Art/Minimap.tga` is a plain round piece of leather with the gear and nothing else: a line or a row of stitches inside the ring would show every half pixel the icon is off by.

Not used: the icon tabs on the right side (`LargeSideTabButtonTemplate`), and `Profession-Background-Template2`,
which is drawn for the game's own 750 wide window and its fixed panes.

## Things that read differently on this client

- `GetProfessions()` returns one place per profession (two main, then first aid, fishing, cooking) with nothing in the place of one not learned. Read by position: walked as a list it ends at the first gap.
- `GetNumSkillLines` and `GetSkillLineInfo` exist only under `C_SkillInfo`.
- `GUILD_ROSTER_UPDATE` comes with one value, `canRequestRosterUpdate`. True means the guild changed (someone came online, joined, left, was promoted) and the list the client holds is the old one: the game leaves the asking to whoever wants the new list, and its own guild window asks only while it is open (`FriendsFrame.lua` and `CommunitiesFrame.lua` of build 1.60.1). The addon asks then, ten seconds apart at most, and also when a guildmate it holds as offline or does not hold speaks on the addon channel.
- A text put into a height it does not fit is cut there, and `GetStringHeight` then says the height it was cut to. A text is measured with room to spare and given its height after.
- Cooldowns, a unit's numbers and names can be secret values in a fight: the game's generated API documentation marks them `SecretWhenCooldownsRestricted`, `SecretWhenUnitStatsRestricted` and the like. The addon asks `issecretvalue` before it compares or counts with one.
- An item link names its quality by number, `|cnIQ4:|Hitem:...|h[Name]|h|r`, not by color as on older clients. `Loot.lua` reads both, and takes no drop for epic when the quality is not known.
- A random item ("of Shadow Wrath") is its base item with a bonus number in its link: `item:10097::::::::60:1490::1:1:12761:...`. The thirteenth field counts the bonus numbers and they follow it; the suffix and unique fields of older clients stay empty. The item's number alone names the plain item, so the gear sheet sends the bonus numbers with it, and the gear check asks the game for `item:10097::::::::::::1:12761`. Of 444 links in saved data on 7 December 2026, 34 had one bonus number and none had more.
- An enchant, an armor kit, a spur or a scope is the second field of the link (`item:14153:8492`), whatever put it there. The gear sheet sends that number. The words for it ("Spell Power +6 and Armor +40") are read from `C_TooltipInfo.GetHyperlink` of the item with the enchant: the line of type `Enum.TooltipDataLineType.ItemEnchantmentPermanent`, or where no line is marked so the last line the item lacks without the enchant, with `ENCHANTED_TOOLTIP_LINE` taken off where the client writes it before them. Until the item is loaded the gear check says "Enchanted". A crafted item names its maker last in its link (`Player-6947-...`), after the numbers.
- An enchant put on an item that is worn changes no slot. The game's own character window hears of it by `ENCHANT_SPELL_COMPLETED` and `UNIT_INVENTORY_CHANGED` (`CharacterFrame.lua` and `PaperDollFrame.lua`, Camelot), so the gear sheet looks again on those as on `PLAYER_EQUIPMENT_CHANGED`.

## How guildmates keep the same data

Everything goes over the guild's addon channel. Each client says in a hello what it holds, asks for what it lacks, and whoever has it answers after a random wait.

- An answer leaves a few records at a time. Each message is put together only when it is about to be sent and leaves out what a guildmate has sent since the question, so several answering at once share the list. A short answer never silences a longer one.
- Three lines of outgoing messages: what was just done, answers, and the list of known loot. A message that has begun is sent whole, since the receiver joins parts by sender, and then the first line goes first. The server allows ten messages at once and one a second after that.
- An officer's record (loot award, raid team, notice, raid night, poll, the lock, the seal, the options) is taken only when an officer's own addon sends it: the game says who sent a message, and that is the one thing a changed addon cannot make up. A member passes on awards, notices, raid nights and polls so they reach whoever logs in while no officer is on; such a copy is kept apart, shown as unconfirmed and counted for nothing until an officer says the same. The lock, the seal, the options and the raid teams are passed on by officers alone.
- An answer to a raid night and a vote are their member's own word (kinds G and Y of the X records). A copy counts only when the member's own character sent it, or when an officer's addon that counts it says so (`v` on the record). Any other copy, passed on by a guildmate, is held by everyone alike, officers too, apart from those that count (`maybe`): shown as unconfirmed, counted for nothing, and never put in the place of one that counts. It is passed on marked as that (`u`), by its own member's addon as well, so it never counts for coming from the character it names. It goes when a copy that counts and is as new arrives, or with its raid night or poll. The record is held under its raid night or poll and its member's name (`id/First Surname`) and under nothing else: one under another id is taken by nobody, and one an older version took is not counted.
- For these two kinds `x` in the hello tells of all that is held, which is what a version before 2026.12.8.98 holds and tells, and `xc` of what counts: two sides that hold the same send nothing, whatever each of them counts. An officer's addon gives what is newer than all the other side counts. What is older is asked for by the id of the record (Q with `xo`, twelve ids at a time) by whoever holds an unconfirmed copy, when the member it names or an officer is online with this version: a few seconds after the copy came, after the own hello and after theirs. One asks and the rest hear the answer; the member's addon and the officers' answer with the copy that counts. One copy is asked for three times, ten minutes apart at least, and then every six hours. A version before this one takes every copy as real and passes it on unmarked. What its own character says counts here, and it says its answers and votes again after each login.
- The wishlist number an item was handed out on is not part of the award: the award everyone gets says the item, the player, the officer and the time. The number is the officers' (`prio`, by the award's id) and is told among them as the lists are: on the officers' channel where that is the officers' alone, else by whisper to each officer online (PT, and PH for what each holds, after a hello from an officer). The winner's own addon is whispered the numbers of its own awards (PT; `ap` in the hello says how many it holds, and an officer who holds more says them), so that its own page can tell that number 1 is used. An award from an officer's addon of before carries the number to the whole guild: it is taken off the award and kept the same way. A member's addon throws away the numbers an older version left with the awards, except those of its own characters.
- Who counts as an officer is believed only from the guild master, or from an officer passing on what the guild master set. The lock and the ranks carry separate stamps.
- A stamp more than fifteen minutes ahead of the clock is refused, and wishlists of those who left the guild are neither asked for nor passed on. What is said of a wishlist's hash is taken from its owner or from an officer, of our own list too: a member's word about it is not answered.
- A wishlist is its owner's: the owner's addon puts its own copy back when another comes by. On a computer the list was not written on, only its hash is held: there it is no list to look at, and what is said of it is believed as of anyone's list.
- A list itself never goes over the guild channel: only its hash and its length (W), and the seal with the hashes (ZS). Under the seal an officer asks for the lists it lacks (LQ, guild channel), each owner whispers the list that gives the sealed hash to the officer who asked (WL, `SendAddonMessage(prefix, text, "WHISPER", "First Surname-ServerID")`, the name as the member list has it), and officers tell each other what they hold and pass it on (LH and WL): after a hello from an officer, after a seal, and whenever one hears that another holds what it lacks. An officer's change to a locked list goes to the officers and to its owner by whisper, at once or when the owner next says hello. An officer keeps the lists apart from the hashes (`shown`), for one seal; a member's addon keeps no list but its own and drops what an older version left. A question that comes before its seal waits for it up to 90 seconds.
- The seal has a kind of its own (ZS, `ss` in the hello) that versions before 2026.12.8.98 do not know: those showed their list to the whole guild when they heard of a seal, and now never hear of one. A list in the open from such a version is not kept. The lock time goes under a name of its own as well (`lt`, where it was `la`): an older version would lock the lists by itself at that time, in its own way, and its members' addons would then show their lists to the whole guild. Without the time it locks nothing; the lock itself still reaches it. A lock time an older officer's addon sets is taken, and said again as `lt` by the next officer's hello. A lock that comes with no seal, from an officer on an older version, is sealed by an officer's addon of this version two minutes later.
- Officer chat is the officers' alone only where the guild's ranks say so. `C_GuildInfo.GuildControlGetRankFlags(order)[3]` is read for every rank: the officers are the unbroken run of ranks from the top that read officer chat, and the channel counts as private only when no rank below them reads it too. Where one does, where every rank does, or where the game does not tell, no list and no word of who holds which is said on the officers' channel: LH and WL then go by whisper to each officer who is online. The officers' notes still go on the channel, as what they are: for whoever reads officer chat.
- Anyone in the game can whisper anyone. A whisper is read only from a guild member, under the very name the member list has for them: the same first name and surname with another server after the dash is somebody else.
- Whether the game carries whispers between addons is found out, not assumed: the addon whispers itself once after its first hello (PING), up to three times 25 seconds apart, and every whisper a guildmate's addon gets through counts as well. `Comm.Whispers()` is true, false or not known yet, with the number the game answered the last whisper it refused. Where it is false, a member with a list under the seal and every officer are told so in a box, and the pages say it.
- The owner is told that the list arrived (LA, whisper): the member's own page then says the officers have it. An officer who hears a member's hello without that, while holding the list, says it again.
- A list that is not the sealed one is handed over as late (WL with `late`): its owner changed it at a time the officer who locked had not heard of, or the officer had never heard of it. It is kept apart (`late`), counts for nothing and is shown on the officers' Guild wishlists page to take into the lock or to leave. Taken, it is an officer's change like any other. Left, that member is not asked for it again under this seal.
- A member whose computer does not hold their own sealed list (saved data lost, another computer) asks for it (LB, guild channel, and `nl` in the hello), and an officer who holds it whispers it back (WL with `back`). It is taken only when it gives the sealed hash, or is an officer's change.
- The lists lock by themselves at the time an officer set, and an officer's addon does it: twenty seconds after the time at the earliest, not before the guild has answered that addon's first hello (45 seconds, and while records still come in), not while a guildmate's hello tells of a newer lock or seal than the one held (for a day at most), and one officer at a time: the first by name among the officers online with the addon, each next one thirty seconds later. An officer's own click is refused for ten minutes after such news. Two officers who lock in the same second: the one whose name sorts last is taken by everyone, for the lock, the seal and the options as for the teams.
- A seal that takes the place of a seal: the lists shown under the old one that give the new one's hashes are kept, and so is what an officer changed.
- The salt of a list is 22 letters of a SHA-256 over the game's dice, the clocks, the memory in use and the salt before it: the dice alone are not something nobody can guess on every client.
- The saved data are the account's. Every character that logs in is noted (`mine`), and a list is written only by the character it belongs to, so a list found here is this account's own and is kept whoever is logged in. The lists an officer holds stay while any character of the account is an officer, shown only to the one that is. They are thrown away only when it is certain that none is: the whole member list read, and the game having said who the officers are.
- The options (O, `o` in the hello) are what the officers change for the whole guild without a new version: `first` (read by versions before 2026.12.11.2 only: from that version a number stays with its item and is won once), `tie` (roll, or least loot first), `mv` (the version asked for). One record, an officer's word, the newest wins. A key this version does not know is kept and passed on as it came (twenty-four keys at most, plain values, texts of 160 letters), so a later version can add one and have it reach everyone through those who have not updated.
- A notice can be posted as an alert (`al`). Every addon then shows it once, in a box with a sound, out of combat, and in chat: on receipt, or 40 seconds after logging in for whoever was away, for three days. Only a notice an officer's addon said is shown, never one a member passed on. What was shown is noted for the account. The same box tells a member on an older version than `mv` to update, once a day; a raider with an empty wishlist that the lists lock within two days; and what stands between a list and the officers under a lock.
- A name out of a message is kept without the game's escape codes and line breaks: with them a name could draw an icon, a color or a link where it stands.
- Whisper addon messages are not confirmed on Forever by another addon's use, which is why the addon tests them on itself. A whisper the game refuses is given up after three tries, and the officer asks again at its next hello. A whisper to someone who has just logged off prints the game's own "no player named" line once.
- A hello tells how many records of a kind each side holds and the newest stamp among them. A change to a record everyone has shows in neither once both sides hold anything newer, so a change made with nobody online, or held back by the game until logging out, would never be passed on. Each addon therefore says again, once a login and a minute after its first hello, what its own character wrote: its profile, gear and recipes, its answers and votes that are still open, and for an officer the notices, raid nights, polls and loot awards it wrote or changed in that time.
- The hello is said 12 to 18 seconds after logging in and every quarter of an hour after. A character with no guild when the first one was due, or who changes guild, says it 14 to 18 seconds after the guild is there (`PLAYER_GUILD_UPDATE`, which the game's own guild window answers by asking for the member list, then the list) and once more at 45 seconds: a message from a name the member list does not hold is not taken, and an addon that dropped the first has asked for the list by the second. What the character shares of itself goes out at 25 seconds.
- Catching up: on from logging in (30 seconds at least) or from joining (57 seconds at least), and for as long as whole record messages keep coming (kinds W, A, C, S, R, T, Z and X), at most 40 seconds apart. Measured on a real guild of 33 addon users with nothing held: one guildmate online answers in about four minutes with up to 22 seconds between two messages, three in under two minutes, six in about one. Meanwhile the strip under the window says "Receiving guild data ...", and so does an empty list instead of that there is nothing. Once it has ended, records that come as things happen are not counted, nor is what follows the hello of every quarter of an hour. Where a guildmate is on the map (L, every 30 seconds from each one who shares it), groups (F, J), hellos and questions never count: counted, they would keep it on all day. A list of this computer's own or the game's (`own` in `UI.Table`: the guild news, the member list, the member picker, the own wishlist, answers to the own group) keeps its own text.
- `C_Timer.NewTicker` hands the ticker to its function as the first argument: a function that takes an argument of its own is wrapped.
- The game has two notes of its own on every member, the public note and the officer note. The note the officers write in the addon is named Secret note, never after the officers, and its name stands above the box whatever is in it.
- An answer, a vote or a look at the bank by someone who has left the guild since is still taken: refused, those who lack it would hold one record less than the rest and be sent every record at every hello. It is not counted.
- An older version keeps and passes on only the fields of a record that it knows. A gear sheet that arrives under the stamp already held, with the bonus numbers or the enchants the held one lacks, takes its place; never the other way round.
- A kind of record added in a later version is unknown to the older ones: their hello says nothing of it. Such a hello is sent none of that kind and asked for none, where an empty answer would have every record of it sent at every hello.
- The class and the spec an officer sets for a raider are a record of their own, by the player's name, beside the teams: a place in a team is sent with them as before, so older versions show the same.
- Which team a page shows is each looker's own: nothing of it is sent. With no team picked, it is the team the looker's own place is in, the main team for a looker in both or in none.
- A raider who leaves the guild is taken out of their place by an officer's addon: only those its own guild wall saw leave, once two whole readings of the member list a while apart lack the name, and not more than five at once. The teams then get the stamp after the one they had, not the time of day: a copy that was not the guild's newest stays the older one, and undoes nothing another officer has changed since. A name from outside the guild that an officer put in a place is left alone.
- Two officers who change the raid teams in the same second write the same stamp, and neither copy is the newer. The copy of the one whose name sorts last is taken by everyone, the two of them included.

## What is protected, and what is not

Protected, and tested in `test/safety.lua`:

- A wishlist is on its owner's computer and, once locked, on the officers'. It is never said on the guild channel, and never to a rank that only reads officer chat.
- A locked list cannot be changed by its owner: it has to give the hash that was sealed, or wait for an officer.
- What an officer did (an award, the lock, the seal, the teams, the options, a notice, a raid night, a poll) is believed only from an officer's own addon. A member's copy is marked unconfirmed and counts for nothing.
- A whisper from outside the guild is not read, whatever name it comes under.
- A vote or an answer in the name of someone who is not in the guild counts for nothing.
- A vote or an answer to a raid night counts only when the member's own character said it, or an officer's addon says it counts. One made up in another member's name is held apart as unconfirmed on every computer, the officers' included, and counts nowhere. A member has one vote in a poll and one answer to a raid night, whatever a changed addon sends.
- The wishlist number an item was handed out on is known to the officers and to the winner. The loot history of a member shows the item, the player and the officer, and no number goes over the guild channel.

Not protected:

- A member with a changed addon can pass on a profile, a gear sheet or a look at the bank under another member's name. The game says who sent a message, not who wrote the record inside it, and records travel through guildmates so they reach whoever logs in later. The member named puts their own copy back when their addon next sees it.
- A member on a version before 2026.12.8.98 who has not voted or answered takes a made-up vote or answer in their own name as their own, and their addon says it again from their own character: it then counts. So does an award number said by an officer's addon of before: it goes to the whole guild.
- Any member can add an item to the known loot, and the list holds 800. One with a changed addon could fill it.
- The officers' notes go on the officers' channel: whoever reads officer chat in the game can read them.
- The guild bank is shared as the member who opened it saw it, so a tab only some ranks may look at in the game is seen by every member in the addon. Each member can turn their own sharing off.
- A member's place on the map is shared with the guild unless they turn it off.
- An officer on a version before 2026.12.8.98 who locks the lists does it the old way: members who are also on an older version then show their lists to the whole guild. The officers' Wishlists page says who locked with an older version.
- Who counts as an officer can be set by hand by the guild master, and is passed on by officers. An officer with a changed addon could pass on a setting the guild master never made.
