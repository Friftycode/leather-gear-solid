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

The portrait is a 62 by 62 texture under a round mask (`PortraitContainer.CircleMask`), but what shows is the hole of the ring Forever draws over it: 48 across, with its middle 1.25 left of and 2.5 above the middle of the texture (measured in the game against a known texture). `Art/Portrait.tga` fills the whole square and draws its mark around that point. `SetPortraitToAsset` is a plain `SetTexture` on this client. The game draws a `.tga` with no smaller copies of it, so a texture much larger than its place on screen comes out grainy: `Portrait.tga` is 128 for a 62 place, `Minimap.tga` 32 for a 22 place.

The minimap button library (LibDBIcon) sets its icon 18 across and one above the button's middle. On Forever the ring's hole is 21 across and sits 1.2 right of and 1.2 below that icon, which a square icon hides and a round one shows. `UI.lua` moves our icon onto the hole and makes it 22 across.

Not used: the icon tabs on the right side (`LargeSideTabButtonTemplate`), and `Profession-Background-Template2`,
which is drawn for the game's own 750 wide window and its fixed panes.
