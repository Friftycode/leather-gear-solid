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
- An officer's record (loot award, raid team, notice, raid night, poll, the lock) is taken when its author is an officer now, or when the one sending it is: that is how what a former officer did reaches a newcomer.
- Who counts as an officer is believed only from the guild master, or from an officer passing on what the guild master set. The lock and the ranks carry separate stamps.
- A stamp more than fifteen minutes ahead of the clock is refused, and wishlists of those who left the guild are neither asked for nor passed on.
- A wishlist is its owner's: the owner's addon puts its own copy back when another comes by. A copy that names an officer as the one who changed it is taken instead, also while the lists are locked. On a computer the list was not written on, only its hash is held: there it is no list to look at, and what is said of it is believed as of anyone's list.
- A hello tells how many records of a kind each side holds and the newest stamp among them. A change to a record everyone has shows in neither once both sides hold anything newer, so a change made with nobody online, or held back by the game until logging out, would never be passed on. Each addon therefore says again, once a login and a minute after its first hello, what its own character wrote: its profile, gear and recipes, its answers and votes of the last two weeks, and for an officer the notices, raid nights, polls and loot awards it wrote or changed in that time.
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
- Not protected: a member with a changed addon can still pass on a record under an officer's name. Closing that would mean records only travel while an officer is online.
