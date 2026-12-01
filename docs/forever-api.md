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
