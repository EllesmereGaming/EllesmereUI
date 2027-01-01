# EllesmereUI Plugin API (for addon developers)

Give your addon its own settings pages inside the EllesmereUI options panel.
A plugin registers once and gets a new section of its own in the EUI sidebar,
with one or more modules (sidebar rows) under it, each with its own page tabs.

## Quick start

1. Depend on EllesmereUI so it loads before you:

```
## Dependencies: EllesmereUI
```

(Use `## OptionalDeps: EllesmereUI` instead if your addon also runs without
EUI, and keep the `if` guard below.)

2. Register anywhere in your main file:

```lua
if EllesmereUI and EllesmereUI.RegisterPlugin then
    EllesmereUI.RegisterPlugin("MyAddon", {
        label   = "My Addon",          -- sidebar section header
        modules = {
            {
                key         = "General",
                title       = "General",
                description = "Everything MyAddon does, in one place.",
                pages       = { "Display", "Behavior" },
                buildPage   = function(pageName, parent, yOffset)
                    local W = EllesmereUI.Widgets
                    local y = yOffset
                    local _, h
                    _, h = W:SectionHeader(parent, "APPEARANCE", y); y = y - h
                    _, h = W:Toggle(parent, "Show the frame", y,
                        function() return MyAddonDB.shown end,
                        function(v) MyAddonDB.shown = v; MyAddon:Refresh() end); y = y - h
                    return math.abs(y)         -- total content height
                end,
            },
        },
    })
end
```

3. Open it from your own slash command:

```lua
SLASH_MYADDON1 = "/myaddon"
SlashCmdList.MYADDON = function() EllesmereUI.OpenPlugin("MyAddon") end
```

That's everything. Your section appears in the sidebar the next time the panel
is shown, even if you register after the panel was already opened.

## Rules

These are enforced by EUI and cannot be worked around through the API:

- **A plugin only ever creates a new section.** It cannot add a row to one of
  EUI's own sections, add a tab to an EUI module, or replace an EUI page.
- **One section per plugin.** All of your modules live in it, in the order you
  list them. A plugin id can be registered once per session.
- **Your section sits outside EUI's own block.** By default it goes to the
  bottom of the sidebar, below every EUI section; `position = "top"` puts it
  above them instead. Sections that choose the same position keep their
  registration order.
- **Labels are plain text.** Color codes, textures, links and line breaks are
  stripped from `label` and `title`. Labels that imitate EUI's own entries are
  refused: EUI's section names (in any client language), "Click to Edit
  Anything", "Global Settings", "Appearance", "Profiles", "Patch Notes", and
  anything starting with "EllesmereUI" or "EUI".
- **Registration is a snapshot.** EUI copies what it needs when you register;
  editing your spec table afterwards has no effect.
- **EUI's own functions and internals are off limits.** Replacing or hooking
  EUI's functions (`EllesmereUI.RegisterModule` in particular) never reaches
  EUI's own pages: EUI puts its own function back before it registers them.
  Fields whose names start with `_` are internal and can change or disappear in
  any update.
- **EUI loads its own settings.** Its options load only when the player first
  opens the panel, so don't load `EllesmereUIOptions` yourself; your
  `buildPage` always runs after it has loaded.

When an addon breaks these rules, EUI keeps its own pages working and leaves
the change out, and once per session the player sees a popup that names the
addon, says it needs an update, and links this page.

Plugin pages take part in the EUI global search (see [Search](#search)). They
do not take part in EUI profiles, profile sync or spec/conditional overrides:
while the user is editing an override session, plugin rows are locked like
every other module that can't be overridden.

## Reference

`EllesmereUI.PLUGIN_API_VERSION` is `11`. The API only ever grows; existing
functions and fields will not change. Version 2 added
`EllesmereUI.GetCDMIconsForSpell`, version 3 `EllesmereUI.RequestCDMRepopulate`,
version 4 `EllesmereUI.GetCDMRepopulateStatus`, version 5
`EllesmereUI.RegisterQuestTrackerRow` and `EllesmereUI.RefreshQuestTrackerRows`,
version 6 `EllesmereUI.RegisterMerchantItemCallback` and
`EllesmereUI.RefreshMerchantItems`, version 7 the `elementOptions` field of
[Unlock Mode movers](#unlock-mode-movers-elementoptions), version 8 the
[optional mover fields](#optional-mover-fields),
[`EllesmereUI.NotifyElementResized`](#ellesmereuinotifyelementresizedkey), the
[Unlock Mode and panel callbacks](#unlock-mode-and-panel-callbacks) and the
[font helpers](#fonts), version 9
[`EllesmereUI.MailContacts`](#ellesmereuimailcontacts), the
[row types](#wdualrow-row-types) of `W:DualRow` (`reorderCheck` among them),
more [font helpers](#fonts), [client flags](#client-flags),
[UI helpers](#ui-helpers) and [data helpers](#data-helpers), version 10
`MC.IsHidden` and `MC.SetHidden` of
[`EllesmereUI.MailContacts`](#ellesmereuimailcontacts), version 11
[`EllesmereUI.ProfessionTabs`](#ellesmereuiprofessiontabs).

### `EllesmereUI.RegisterPlugin(id, spec)` -> `boolean`

`id`: your plugin's unique id: a letter followed by letters, digits, `_` or
`-`, at most 40 characters. Use your addon's folder name.

`spec` fields:

| Field | Required | Meaning |
|---|---|---|
| `label` | yes | Sidebar section header, up to 32 characters. |
| `position` | no | `"bottom"` (default) or `"top"`. |
| `modules` | yes | List of 1-20 module specs (below), in sidebar order. |

Module spec fields:

| Field | Required | Meaning |
|---|---|---|
| `key` | yes | Module id, unique within your plugin (same format as `id`). |
| `title` | yes | Sidebar row text and panel header title, up to 48 characters. |
| `description` | no | Line under the panel header title (may contain color codes). |
| `pages` | yes | List of 1-20 unique page names (the tabs). Plain text: no `\|` escapes. |
| `buildPage(pageName, parent, yOffset)` | yes | Builds one page into `parent`, starting at `yOffset` (negative, top-down). Return the total content height. The built page is cached, so this normally runs once per page, and again after `RefreshPage(true)` or a cache invalidation. |
| `getHeaderBuilder(pageName)` | no | Return a function `(headerFrame, width) -> height` to draw a fixed header above the page's scroll area (e.g. a live preview), or nil for none. |
| `onPageCacheRestore(pageName)` | no | Called when a cached page is shown again; refresh anything that changed while it was hidden. |
| `onReset()` | no | Enables the footer's Reset button for this module. Reset your settings here. |
| `onModuleLeave()` | no | Called when the user switches away from this module. |
| `searchPrebuild` | no | `false` keeps this module out of the search's hidden pre-build pass (see [Search](#search)). Default `true`. |

Returns `true` on success. On a rejected spec it returns `false` and reports the
reason through the error handler (BugSack/BugGrabber will show it), for example
`EllesmereUI.RegisterPlugin(MyAddon): label "Core Addons" is reserved`. Nothing
is registered from a rejected spec.

### `EllesmereUI.OpenPlugin(id [, moduleKey [, pageName]])` -> `boolean`

Opens the panel on your module (the first one when `moduleKey` is nil),
optionally on a given page. Returns `false` when the plugin, module or page is
unknown. Like the panel itself, it does not open in combat.

### `EllesmereUI.GetPluginModuleKey(id, moduleKey)` -> `string` or `nil`

The full key EUI uses for your module (`"plugin:<id>:<moduleKey>"`). Pass it to
the panel calls that take a module key, e.g.:

```lua
local key = EllesmereUI.GetPluginModuleKey("MyAddon", "General")
if EllesmereUI:GetActiveModule() == key then
    EllesmereUI:RefreshPage(true)           -- rebuild the visible page
end
EllesmereUI:InvalidateModulePageCache(key)  -- drop your cached pages
```

### `EllesmereUI.IsPluginRegistered(id)` -> `boolean`

### `EllesmereUI.IsSearchPrebuild()` -> `boolean`

`true` while the global search's hidden pre-build pass is running one of your
page builders (see [Search](#search)).

### `EllesmereUI.GetCDMIconsForSpell(spellID [, out])` -> `table`

The Cooldown Manager icons currently showing `spellID`, on every CDM bar,
including spells the player added that Blizzard's Cooldown Manager doesn't
track. An icon matches when it holds the spell, its base spell or one of its
overrides, the same way the rotation helper highlight finds its icon. Icons
that are not shown are left out. A bar hidden by its visibility settings, or
while the player is in a vehicle, fades its icons out instead of hiding them,
so those icons are still returned.

`out` is optional: pass a table of your own to have it wiped and filled
instead of getting a new one. Each call walks every icon on every CDM bar, so
call it when the spell you track changes, not every frame. The function
exists only while the Cooldown Manager module is loaded, so test for it first:

```lua
local icons = {}
if EllesmereUI.GetCDMIconsForSpell then
    for _, icon in ipairs(EllesmereUI.GetCDMIconsForSpell(spellID, icons)) do
        -- show your own overlay on icon
    end
end
```

Some of these icons are EUI's own frames and some are Blizzard's Cooldown
Manager frames that EUI shows on its bars, so treat every icon as read-only:

- Draw on a frame of your own, created as a child of the icon
  (`CreateFrame("Frame", nil, icon)`) so it moves, fades and hides with it.
  Give it a frame level above the icon's, which carries its own cooldown,
  border and glow layers.
- Keep anything you track per icon in a table of your own, keyed by the
  icon. Never write fields onto an icon: on Blizzard's frames that spreads
  taint into Blizzard's code.
- Don't reparent, hide, move, resize or hook an icon, and don't hand one to
  code that does. Glow libraries usually store their state on the frame they
  are given, so glow your own frame, never the icon.
- Look the icons up again rather than keeping them: bars reuse their icons
  for other spells when they rebuild, so hide your overlay on any icon the
  latest call didn't return.

### `EllesmereUI.RequestCDMRepopulate([specIDs])` -> `boolean`

For profile installers that set up Blizzard's Cooldown Manager layouts. EUI's
Cooldown Manager keeps its own arrangement of Blizzard's spells, so a Blizzard
layout imported or switched to later is not mirrored onto EUI's bars by
itself. This queues the work of the **Repopulate from Blizzard CDM** button:
EUI's bars drop every spell that came from Blizzard's Cooldown Manager (the
spells a player added in EUI, trinkets and presets stay) and are filled again
from the active Blizzard layout.

The character's racial is placed as well. Blood Fury and Berserking go to the
end of the Cooldowns bar; Will of the Forsaken, War Stomp, Will to Survive,
Stoneform, Shadowmeld, Escape Artist, Read Ley Line and Skysight go to the end
of the Utility bar. Any other racial goes where your Blizzard layout puts it,
and if the layout doesn't track it, it stays where the EUI profile had it.

`specIDs` is optional: one spec ID or a list of them, as the game reports them
(`C_SpecializationInfo.GetSpecializationInfo`); leave it out for every spec of
the player's class. The request is kept for the current character only. Each
requested spec is repopulated the next time it is active, once Blizzard's
Cooldown Manager has loaded its saved layouts and finished building its icons
after a login, reload or spec change, and never during combat (it waits for
combat to end). Returns `true` once queued, `false` when nothing valid was
given.

Call it after your installer has written and activated its Blizzard layouts,
right before your own `ReloadUI()`: the bars are filled from whichever Blizzard
layout is active when the repopulate runs. The function exists only while the
Cooldown Manager module is loaded, so test for it first:

```lua
-- after importing and activating the Blizzard Cooldown Manager layouts
if EllesmereUI.RequestCDMRepopulate then
    EllesmereUI.RequestCDMRepopulate()   -- every spec of this class
end
ReloadUI()
```

A repopulate replaces a spec's arrangement, also one your EUI profile string
just imported: every Blizzard spell the string placed leaves its bar (custom
bars and Hidden CDs included) and comes back where the active Blizzard layout
puts it, and the import's protection of the spells it placed (they are kept
until Blizzard tracks them) ends. So request it only for specs whose EUI
arrangement should come from the Blizzard layout. For a spec your EUI string
already arranges, leave it out: import and activate the Blizzard layout first,
then import the EUI string.

### `EllesmereUI.GetCDMRepopulateStatus([specID])` -> `status, time, layoutID`

How a repopulate you queued with `EllesmereUI.RequestCDMRepopulate` went, for
the current character. `specID` is optional: a spec ID as the game reports it,
or leave it out for the character's current spec. It returns:

- `"pending"` while the request is still queued: that spec has not been active
  and settled since you asked, or Blizzard has not loaded its saved layouts
  yet, or combat is holding it.
- `"done", time, layoutID` once the queued repopulate has finished. `time` is
  when it ran (`time()`), and `layoutID` is the Blizzard Cooldown Manager
  layout that was active then, the one EUI's bars were filled from (`nil` when
  no saved layout was active). The record stays until your next request for
  that spec.
- `nil` when nothing was requested for that spec, or the run did not finish.

After your reload the repopulate runs a moment after login, once Blizzard has
loaded its layouts and built its icons, so check later than `PLAYER_LOGIN`
(for example when your installer's window opens again):

```lua
if EllesmereUI.GetCDMRepopulateStatus then
    local status, ranAt, layoutID = EllesmereUI.GetCDMRepopulateStatus()
    if status == "done" and layoutID == myLayoutID then
        -- EUI's bars were filled from your layout
    end
end
```

### `EllesmereUI.RegisterQuestTrackerRow(id, fn [, width])` -> `boolean`

Adds your own icons or buttons to the quest rows of EUI's Custom Quest
Tracker, on retail and WoW Forever, the way addons decorate Blizzard's
tracker. The custom tracker draws its own rows, so hooks on Blizzard's tracker
never reach it; register here as well. Only quest rows take a hook: the
tracker's other rows (a recipe, a world quest, an achievement) do not.

- `id`: your addon's folder name. One registration per id.
- `fn(slot, questID, title)`: runs for every quest title row each time the
  tracker redraws.
  - `slot` is a frame of your own at the right end of that row's title
    (titles are left-aligned, so a short one leaves a gap before it),
    `width` wide and as tall as the title. Put your icons and buttons on it
    (create them once, keyed by `slot`). It hides when the row stops showing
    a quest, and is reused for other quests, so set everything from
    `questID` on each call. Never put a secure (protected) frame on it, such
    as a `SecureActionButtonTemplate` button: the tracker moves and hides its
    rows in combat, which a protected child would block.
  - `title` is the row's title FontString, for reading its font, color or
    text width. Read-only: don't change it.
- `width`: pixels kept free right of the title for your slot, 0 to 64,
  default 0. With 0 the slot has no width; anchor to its left edge to draw
  past the title anyway (over anything to its right).

Returns `true` on success, `false` for a bad argument or a taken `id`. An
error in `fn` goes to the error handler and does not stop the tracker. Keep
`fn` cheap: it runs for every row on every redraw.

The tracker redraws on quest log, watch and settings changes. When your own
state changes, call `EllesmereUI.RefreshQuestTrackerRows()` to redraw it.

Both functions exist only with the Quest Tracker module loaded (on retail
from EllesmereUI 10.1.4), so test for them first. Your addon can load before
that module: register at `PLAYER_LOGIN`, or list `EllesmereUIQuestTracker` in
your TOC's `## OptionalDeps`. Your callback only runs while the user has the
Custom Quest Tracker on; Blizzard's tracker is used otherwise.

```lua
if EllesmereUI and EllesmereUI.RegisterQuestTrackerRow then
    local buttons = {}
    EllesmereUI.RegisterQuestTrackerRow("MyAddon", function(slot, questID, title)
        local b = buttons[slot]
        if not b then
            b = CreateFrame("Button", nil, slot)
            b:SetSize(14, 14)
            b:SetPoint("TOPRIGHT")
            b:SetNormalTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
            b:SetScript("OnClick", function(self) MyAddon:Play(self.questID) end)
            buttons[slot] = b
        end
        b.questID = questID
        b:SetShown(MyAddon:HasAudio(questID))
    end, 16)
end
```

### `EllesmereUI.RegisterMerchantItemCallback(id, fn)` -> `boolean`

For addons that mark vendor items (highlights, icons, overlays). The Merchant
skin draws every vendor on Blizzard's own tiles and pages, so your usual
`MerchantFrame_UpdateMerchantInfo` hook on `MerchantItem1`-`10` keeps working
there; each tile's item button stays the size of its icon. Custom tiles or rows
are used only for **Expand Merchant UI**, **Show As List**, and while the
player searches or sorts the grid. Register here to decorate those views too.
Forever's Gamepad interface style uses Blizzard's native grid and pager.
An addon that draws the vendor's items itself (hiding Blizzard's tiles) needs
nothing: the skin leaves the layout to it and keeps only the window's look.

- `id`: your addon's folder name. One registration per id.
- `fn(itemButton, index, tile, icon, isBuyback)`: runs for every item EUI
  shows, each time it fills them: when the window opens or updates, on every
  page flip, and when the list refreshes.
  - `itemButton`: the item's button. Tiles and rows are made from Blizzard's
    `MerchantItemTemplate`, so they carry what Blizzard's tiles carry:
    `itemButton:GetID()` is `index`, and `itemButton.link`, `.name` and
    `.price` are set as Blizzard sets them.
  - `index`: the merchant item index (for `GetMerchantItemID(index)`,
    `C_MerchantFrame.GetItemInfo(index)` and so on), or the buyback slot when
    `isBuyback` is true.
  - `tile`: the item's custom grid tile or list row.
    `tile.Name` is the item's name text; its prices are
    `_G[tile:GetName() .. "MoneyFrame"]` and
    `_G[tile:GetName() .. "AltCurrencyFrame"]`, as on Blizzard's tiles.
  - `icon`: the texture showing the item's icon. In Show As List the item
    button spans the whole row and the icon is a texture of the row, so use
    this rather than `itemButton.icon`.
  - `isBuyback`: `true` when an item is on the Buyback tab.

Returns `true` on success, `false` for a bad argument or a taken `id`. An
error in `fn` goes to the error handler and does not stop the others. Keep
`fn` cheap: it runs for every item on every fill, and a grid can show 60.

Tiles and rows are reused for other items, so set everything from `index` on
each call, turning your marks off as well as on. EUI writes the name, icon and
price colors on each fill before your callback runs; if you change those, a
change you no longer want lasts until the next fill. A tile or row with no
item is hidden, and so is everything you made as its child. These are EUI's
frames: add children of your own, but don't move, resize, hide or reparent
them.

EUI fills them on vendor updates and page flips. When your own state changes
(an item becomes collected), call `EllesmereUI.RefreshMerchantItems()`: every
callback runs again over the items shown, on the next frame.

Both functions exist only while the Blizzard Skins+ module
(`EllesmereUIBlizzardSkin`) is loaded, on retail and WoW Forever, so test for
them first. Your addon can load before that module: register at
`PLAYER_LOGIN`, or list `EllesmereUIBlizzardSkin` in your TOC's
`## OptionalDeps`. The callback runs for custom tiles and rows.

```lua
local marks = {}
local function Mark(itemButton, index, tile, icon, isBuyback)
    local m = marks[tile]
    if not m then
        m = itemButton:CreateTexture(nil, "OVERLAY")
        m:SetAtlas("common-icon-checkmark")
        m:SetSize(16, 16)
        marks[tile] = m
    end
    m:ClearAllPoints()
    m:SetPoint("TOPRIGHT", icon, "TOPRIGHT", 2, 2)
    m:SetShown(not isBuyback and MyAddon:IsCollected(GetMerchantItemID(index)))
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
    if EllesmereUI and EllesmereUI.RegisterMerchantItemCallback then
        EllesmereUI.RegisterMerchantItemCallback("MyAddon", Mark)
    end
end)
```

### `EllesmereUI.ProfessionTabs`

For addons that add a tab to the profession window (a craft queue, a recipe
guide, a shopping list). Blizzard Skins+ draws the window's profession tabs
itself on retail, and on WoW Forever when the player turns on **Title Row
Tabs**: in the title row, or in a column beside the window while the window is
minimized or the row has no room. Register here and your tab is drawn with
them, after the professions, in the same style. On WoW Forever without Title
Row Tabs, Blizzard's own side tabs stay where Blizzard puts them, and your
addon keeps its own tab as before.

- `PT.RegisterTab(key, spec)` -> `boolean`
  - `key`: a unique string, your addon's folder name or one key per tab.
  - `spec.text`: the tab's label, a string or a function returning one.
    A function that returns `nil` or `""` leaves the tab out.
  - `spec.onClick(key, mouseButton)`: the tab was clicked (`"LeftButton"` or
    `"RightButton"`). The tabs are laid out again after it.
  - `spec.isSelected()` (optional): `true` draws the tab as selected. Your
    tab is selected on its own terms: a profession tab can be selected too.
  - `spec.isShown()` (optional): `false` leaves the tab out.
  - Returns `false` for a bad argument or a taken `key`.
- `PT.UnregisterTab(key)` -> `boolean`
- `PT.IsHosting()` -> `boolean`: `true` while EUI draws the profession tabs,
  so your tab shows among them. While it is `false`, show your own tab.
- `PT.IsInTitleRow()` -> `boolean`: `true` while they stand in the title row
  (`false` in the side column).
- `PT.Refresh()`: your label, selection or shown state changed. The tabs are
  laid out again on the next frame.
- `PT.RegisterLayoutCallback(fn)` -> `boolean`: `fn(isHosting, isInTitleRow)`
  runs after every layout of the tabs.

Every function you hand over is called safely: an error goes to the error
handler and does not stop the tabs. The tabs are laid out when the window
opens, when the profession changes and after `PT.Refresh()`, never while the
window is closed. `isHosting` is known once the window has loaded
(`Blizzard_Professions`); before that, `PT.IsHosting()` is `false`.

`EllesmereUI.ProfessionTabs` exists only while the Blizzard Skins+ module
(`EllesmereUIBlizzardSkin`) is loaded, on retail and WoW Forever, so test for
it first. Register at `PLAYER_LOGIN`, or list `EllesmereUIBlizzardSkin` in
your TOC's `## OptionalDeps`.

```lua
local function Register()
    local PT = EllesmereUI and EllesmereUI.ProfessionTabs
    if not PT then return end
    PT.RegisterTab("MyAddon", {
        text = "Queue",
        onClick = function() MyAddon:ToggleQueue() end,
        isSelected = function() return MyAddon:IsQueueShown() end,
    })
    -- Hide your own tab while EUI draws yours.
    PT.RegisterLayoutCallback(function(isHosting)
        MyAddon.SideTab:SetShown(not isHosting)
    end)
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", Register)
```

### `EllesmereUI.MailContacts`

For addons that list mail recipients. It is EUI's own list of who the player
can mail, the one the Blizzard Skins+ Alt List beside Send Mail shows: the
player's other characters, guild members and Battle.net friends' characters,
with the address each takes and how far mail reaches it. It is a table of
functions that the parent addon defines on retail and WoW Forever, whatever
modules are on. At login it brings the character logged into back if it was
removed (`RemoveChar`); nothing else runs, registers or is saved until you
call one. It is `nil` before version 9, so test for it. Below, `MC` is
`EllesmereUI.MailContacts`.

Every function takes and returns plain entries:

| Field | Meaning |
|---|---|
| `name` | The name to show: your character's name (the full name, "Name Surname", on WoW Forever), a guild member's as the guild roster shows it, a friend's character name. |
| `target` | Guild members and friends: the mail address. Your characters have none (`Reach` gives theirs). |
| `realmKey` | Your characters: their realm as mail addresses it (their ruleset on WoW Forever). |
| `class` | Class file token, such as `"MAGE"`. |
| `level` | Level, or `nil` while unknown. |
| `faction` | `"Alliance"` or `"Horde"` (your characters and friends). |
| `seen` | A `time()` value: last played (your characters), now or the last time online (guild), last seen online (friends). |
| `far`, `rules` | Friends: `far` is `true` for a character in another region, `rules` the ruleset its realm name ends in (WoW Forever). |

Your characters' entries are EUI's character records and friends' entries its
saved store: read them, and change them only through `RemoveChar`,
`SetHidden` and `ForgetFriend`, which the Alt List shares with you. An open
Alt List shows your change the next time Send Mail shows.

Your characters:

- `MC.Roster()` -> `{ [guid] = entry }`: every character EUI has recorded
  (each one logged in with EUI loaded), the current one included, minus those
  removed. A new table each call.
- `MC.Hidden()` -> `{ [guid] = true }` or `nil`: the characters the player
  ignores: the Alt List's Ignore This Character and Shown Characters, or
  `SetHidden`.
- `MC.IsHidden(guid)` -> `boolean`: whether the player ignores this
  character (version 10).
- `MC.SetHidden(guid, on)` -> `boolean`: ignores the character (`on` true) or
  shows it again; `false` when EUI has no record of that GUID. The Alt List
  shares the mark, and the Blizzard Skins+ module reset clears every one
  (version 10).
- `MC.RemoveChar(guid)` -> `boolean`: leaves a deleted or moved character
  (the game never tells) out of every list, the Alt List's too, until it next
  logs in.

Guild members and friends:

- `MC.GatherGuild(into, pool, me, now)`: every guild member but the GUID `me`
  into `into`, keyed by mail address. `pool` is an array of entry tables you
  keep and pass on every call: they are reused, so an entry changes on the
  next call. `now` is `time()`. Call `C_GuildInfo.GuildRoster()` first and
  gather again on `GUILD_ROSTER_UPDATE`.
- `MC.GatherFriends(into, now)`: saves the Battle.net friends' characters
  online in this game now, then puts every saved one into `into`, keyed by
  mail address. One unseen for `MC.FRIEND_KEEP` seconds (90 days) is
  forgotten. Gather again on `BN_FRIEND_INFO_CHANGED`.
- `MC.RememberFriend(accountInfo, now)`: saves one friend's character from a
  `C_BattleNet.GetFriendAccountInfo` result, while it is online in this game.
- `MC.ForgetFriend(address)` -> `boolean`: forgets a friend's character until
  it is seen online again.
- `MC.FriendStore()` -> the saved friends' characters by mail address, or
  `nil` before saved variables load.
- `MC.Locked()` -> `true` during chat messaging lockdown (a Mythic+ run, a
  raid encounter). The guild roster and friends are not read then: no guild
  members, and the saved friends stay listed.

Reach and order:

- `MC.ReachContext()` -> `ctx`: what `Reach` compares with (this character's
  realm, its connected realms, faction and ruleset). Read it once per list.
- `MC.Reach(entry, ctx)` -> `target, foreign, limited`:
  - `target`: the address for the To: box. For your characters, the name, or
    "Name-Realm" for another realm; on WoW Forever the full name.
  - `foreign`: `true` for your character on another realm (another ruleset
    on WoW Forever).
  - `limited`: `false` when any mail reaches it. `true` when only part does
    (retail: your character on a realm that is not connected, which takes
    Warbound items only) or none does (WoW Forever: the other faction).
    On WoW Forever also `"region"` or `"ruleset"`: a friend mail cannot
    reach. On retail guild members and friends always read `false`.
- `MC.Sorter(kind [, map])` -> a `table.sort` comparator. `kind`: `"recent"`
  (by `seen`, newest first), `"level"` (highest first) or `"name"`; ties go
  by name, then realm. With `map`, sort a list of keys into it (the GUIDs
  of `Roster()`, the addresses of a gather).
- `MC.Describe(entry)` -> `"Level 80 Mage, Horde"`, in Blizzard's own
  strings, for a tooltip line.
- `MC.OwnRealmKey()`, `MC.ConnectedRealms()` (`{ [realmKey] = true }`) and
  `MC.OwnRules()` (WoW Forever) are what `ReachContext` reads.

```lua
local MC = EllesmereUI and EllesmereUI.MailContacts
if MC then
    local roster, me = MC.Roster(), UnitGUID("player")
    local ctx, guids = MC.ReachContext(), {}
    for guid in pairs(roster) do
        if guid ~= me then guids[#guids + 1] = guid end
    end
    table.sort(guids, MC.Sorter("recent", roster))
    for _, guid in ipairs(guids) do
        local e = roster[guid]
        local target, foreign, limited = MC.Reach(e, ctx)
        MyAddon:AddRecipient(target, MC.Describe(e), limited)
    end
end
```

### Unlock Mode movers: `elementOptions`

A frame of yours gets a mover in EUI's Unlock Mode when you build an element
with `EllesmereUI.MakeUnlockElement(opts)` and pass a list of them to
`EllesmereUI:RegisterUnlockElements(elements)`. The required fields:

| Field | Meaning |
|---|---|
| `key` | Unique element key. Prefix it with your addon's name. |
| `label` | Name shown on the mover. |
| `group` | Group name in Unlock Mode's element filter. |
| `order` | Sort order within the group (lower first). |
| `getFrame()` | Returns the frame the mover moves. |
| `getSize()` | Returns the frame's width and height. |
| `savePos(key, point, relPoint, x, y)` | Saves the position and places the frame there. |
| `loadPos(key)` | Returns the saved `{ point = ..., relPoint = ..., x = ..., y = ... }`, or nil. |
| `clearPos(key)` | Forgets the saved position. |
| `applyPos(key)` | Places the frame at its saved position. |

Since version 7, `elementOptions` sends the **Element Options** entry of the
mover's cog menu to your own settings page. It is a table:

| Field | Required | Meaning |
|---|---|---|
| `module` | yes | Your module's full key, from `EllesmereUI.GetPluginModuleKey(id, moduleKey)`. |
| `page` | yes | The page (tab) to open. |
| `sectionName` | no | A section on that page to scroll to and flash: the text you passed to `W:SectionHeader`. |
| `highlightText` | no | With `sectionName`: a row label in that section to scroll to and flash instead of the header. |
| `preSelectFn` | no | Runs after the page is selected; the page is then built again. Use it to pick the item a selector page shows. |

Without it, or while `module` or `page` is not a string, the cog menu shows
no Element Options for your mover. Get the module key after your
`RegisterPlugin` call: it is `nil` before.

```lua
EllesmereUI.RegisterPlugin("MyAddon", spec)
EllesmereUI:RegisterUnlockElements({
    EllesmereUI.MakeUnlockElement({
        key = "MyAddon_Frame", label = "My Frame", group = "My Addon", order = 1,
        getFrame = function() return MyAddonFrame end,
        getSize  = function() return MyAddonFrame:GetSize() end,
        savePos  = function(key, point, relPoint, x, y) MyAddon:SavePos(point, relPoint, x, y) end,
        loadPos  = function(key) return MyAddon:LoadPos() end,
        clearPos = function(key) MyAddon:ClearPos() end,
        applyPos = function(key) MyAddon:ApplyPos() end,
        elementOptions = {
            module = EllesmereUI.GetPluginModuleKey("MyAddon", "General"),
            page = "Display",
        },
    }),
}, "MyAddon")
```

#### Optional mover fields

| Field | Meaning |
|---|---|
| `setWidth(key, w)` | Lets the cog's Width box and width matches set your frame's width: store it and rebuild. `w` may be `nil`: re-apply your stored width. Without it the element can't be resized or width-matched from Unlock Mode. |
| `setHeight(key, h)` | The same for height. |
| `isHidden(key)` | Return `true` while your frame is turned off; Unlock Mode hides its mover. |
| `noInitHook` | `true` when your addon places the frame itself (for example a window that grows from one edge). EUI never applies its stored position to it: at login it leaves the frame alone, and after a resize, a size match or a revert it calls your `applyPos` instead. |
| `noSpecLayout` | `true` keeps the element out of per-spec Unlock Mode layouts: one position for every spec. |

`EllesmereUI:RegisterUnlockElements(elements [, folder])`: pass your addon's
folder name as `folder` so layout export and import attribute your elements,
and their anchor and match links, to your addon.

### `EllesmereUI.NotifyElementResized(key)`

Call it after your element's size changes outside Unlock Mode (a setting in
your own options, a rebuild), so elements width- or height-matched to it, or
anchored to it, follow. It does nothing while Unlock Mode is open, and EUI
ignores calls made while it is applying a match itself, so calling it from a
rebuild that `setWidth` triggered is safe. Calls are throttled per key: one
that lands inside the throttle window runs again when the window closes, so
the size a burst of calls ends at is applied.

### Unlock Mode and panel callbacks

`EllesmereUI:RegisterUnlockModeListener(owner, fn)`: `fn(active, closeAction)`
runs when an Unlock Mode session opens (`active` is `true`) and when it closes
(`false`). Registering while a session is open calls `fn(true)` at once.
Combat pausing Unlock Mode does not end the session. Use your folder name as
`owner`; one listener per owner. `EllesmereUI:UnregisterUnlockModeListener(owner)`
removes it, and `EllesmereUI:IsUnlockModeActive()` tells whether a session is
open. `closeAction` is:

- `"save"`: positions were committed through `savePos` before `fn` runs.
- `"exit"`: closed with no changes, or with Exit Without Saving, after EUI
  restored positions by calling `savePos` with the values `loadPos` gave when
  the session opened.
- `"discard"`: EUI closed the session itself because the layout changed;
  unsaved positions are reverted the same way.

So `savePos` must accept a position your `loadPos` returned and put the frame
back there.

`EllesmereUI:RegisterOnShow(fn)` / `EllesmereUI:RegisterOnHide(fn)`: `fn()`
runs each time the options panel opens or closes, for example to apply a font
the player changed in EUI's Fonts settings. They can be called any time after
EUI has loaded, and cannot be unregistered.

### Fonts

To match EUI's text:

- `EllesmereUI.GetFontPath([addonKey])` -> font file path.
- `EllesmereUI.GetFontOutlineFlag([addonKey])` -> `"OUTLINE, SLUG"`,
  `"THICKOUTLINE, SLUG"` or `""` (none or shadow), with "Never Show Slug"
  already applied.
- `EllesmereUI.GetFontUseShadow([addonKey])` -> `true` when the outline mode
  is "none" or "shadow" (text gets EUI's drop shadow rather than an outline).

Leave `addonKey` out for the global setting. EUI's own modules pass their
font key (`"unitFrames"`, ...) for their per-module override.

To set a font string in that font (version 9):

- `EllesmereUI.ApplyModuleFont(fs, fontPath, size [, addonKey [, flags]])`:
  `fontPath` and `flags` default to the font and outline above (pass `nil`
  for `fontPath`); a `""` outline gets EUI's drop shadow.
- `EllesmereUI.ApplyModuleFontFamily(fs, fontPath, size [, addonKey [, flags]])`:
  the same as a font family, for text that can show other players' writing
  (names, chat, mail), so Cyrillic and CJK draw in their own glyphs. Once a
  font string has a family, don't call `ApplyModuleFont` on it.
- `EllesmereUI.GetFontFamily(fontPath, size, flags, shadow)` -> font object or
  `nil`: the family itself, for an edit box (`SetFontObject`). `nil` when the
  client can't make one: set the font the plain way then.

### Client flags

- `EllesmereUI.IS_FOREVER`: `true` on WoW Forever, `false` on retail.
- `EllesmereUI.ForeverLookMajority()` -> `boolean`: on WoW Forever, `true`
  while most of EUI's styled surfaces use the WoW Forever look, for a window of
  your own that should match them. Always `false` on retail.
- `EUI_CLIENT_BLOCKED` (a global): set on a client EUI refuses to run on (older
  than 12.1), and when a partial update leaves EUI's files out of step with
  each other. EUI stops loading then. Start each of your Lua files with
  `if EUI_CLIENT_BLOCKED then return end`, as EUI's own files do.

### UI helpers

For frames of your own that should look like EUI's. They exist once EUI has
loaded, except `RegisterEscapeClose`, which is defined at `PLAYER_LOGIN`.

**Pixel-perfect placement.** `EllesmereUI.PP` for frames in the game UI,
`EllesmereUI.PanelPP` for frames inside the options panel (it follows the
panel's scale):

- `PP.Size(frame, w, h)`, `PP.Point(region, point, ...)` (as `SetPoint`),
  `PP.Scale(x)`: sizes and offsets snapped to whole physical pixels.
- `PP.CreateBorder(frame, r, g, b, a [, size [, drawLayer [, subLevel]]])`,
  `PP.SetBorderColor(frame, r, g, b, a)`, `PP.SetBorderSize(frame, size)`: a
  1-pixel (or `size`) border that stays crisp at any UI scale. Call
  `CreateBorder` once per frame: each call makes a new border that stays for
  the session. Change it later with the two setters.

**Colors.**

- `EllesmereUI.GetAccentColor()` -> `r, g, b`: the player's accent color.
- `EllesmereUI.RegAccent({ type = "callback", fn = function(r, g, b) end })`:
  `fn` runs whenever the accent changes. `{ type = "solid", obj = texture, a = alpha }`
  and `{ type = "vertex", obj = texture }` recolor a texture for you.
  Registering the same `fn` or `obj` again replaces the entry.
- `EllesmereUI.CB_BOX_R`, `CB_BOX_G`, `CB_BOX_B`, `CB_BRD_A`, `CB_ACT_BRD_A`:
  the options checkboxes' box color and border alpha (resting and checked).
- `EllesmereUI.Gradient.Solid(tex, dir, sr, sg, sb, sa, er, eg, eb, ea)`:
  with `dir` (`"HORIZONTAL"` or `"VERTICAL"`), a gradient from the start color
  to the end color on a texture; with `dir` `nil`, the start color flat (leave
  the end color out).

**Buttons.** `EllesmereUI.MakeStyledButton(button, text, fontSize, colours, onClick [, square])`
-> `bg, border, label` styles a `Button` of yours as EUI's buttons, with
their hover. `EllesmereUI.WB_COLOURS` is EUI's own `colours` table; a table of
your own has the same 24 numbers: fill, border and text color, each resting
then hovered, as `r, g, b, a`.

**Tooltips.** `EllesmereUI.ShowWidgetTooltip(anchor, text [, opts])` shows
EUI's plain-text tooltip by `anchor`; `opts` may hold `color = { r, g, b }`,
`width` and `footer` (a dimmer line under the text). `EllesmereUI.HideWidgetTooltip()`
hides it.

**Context menus.** `EllesmereUI.ShowContextMenu(anchor, items [, opts])` opens
EUI's menu at the cursor; a second call from the same `anchor` while it is open
closes it. Each item is `{ text = "...", onClick = fn, isDisabled = fn }`, or
`"---"` for a separator; an item may also have `tooltip`, `checked` (keeps the
menu open; `onClick` returns the new state), `children` (a submenu) and
`icon`. `opts.below = true` hangs it under `anchor` instead of the cursor.
`EllesmereUI.CloseContextMenu()` closes it. The menu closes when combat
starts.

**Confirm popups.** `EllesmereUI:ShowConfirmPopup(opts)` -> `handle`. `opts`:
`title`, `message`, `confirmText`, `cancelText`, `onConfirm(checked)`,
`onCancel`, and optionally `onDismiss` (Escape or a click outside; defaults to
`onCancel`), `checkbox` (a checkbox label; its state goes to `onConfirm`),
`hideCancel`, `modal` (no Escape or click-outside) and `typeToConfirm` (a word
the player types before confirming). `EllesmereUI:CloseConfirmPopup(handle)`
closes it if it still shows your request, without calling anything.
A question asked while the settings window shows counts as one of your settings
page: it closes the same way when the profile changes, and with `typeToConfirm`
it is cancelled when combat closes that window. The window may just be open
beside it, so pass `outsidePanel = true` for a question your addon asks outside
the settings, from an event or a window of its own: it stays up in both cases.
Pass `profileBound = true` for one about profile settings asked there: it always
closes when the profile changes. A popup with `hideCancel` or `modal` stays
through a profile change.

**Escape.** `EllesmereUI.RegisterEscapeClose(frame [, opts])`: Escape (and a
controller's Back) hides `frame` while it shows, newest window first. Use it
for your windows rather than `UISpecialFrames`. `opts.onEscape(frame)` runs
instead of the hide.

**Friends art.** `EllesmereUI.FriendsKit.StatusOrbArt(tex)` paints the status
orb of EUI's friend tiles on `tex`; tint it yourself.

### Data helpers

- `EllesmereUI.IsSecret(v)` -> `boolean`: `v` is a secret value (12.x). Don't
  compare, index or do arithmetic on one.
- `EllesmereUI.PlainString(v)` -> `string` or `nil`: `v` when it is a
  readable, non-empty string.
- `EllesmereUI.WithSurname(name, surname [, ignorePreference])`: on WoW Forever
  "First Last", as Blizzard shows names; pass `UnitName(unit)`'s two returns.
  Retail gives `name` back.
- `EllesmereUI.CharGUID()`: this character's GUID, or `nil` while it can't be
  read.
- `EllesmereUI.ClassTokenFromLocalized(name)`: the class token (`"MAGE"`) for
  a localized class name, or `nil`.

## Building pages

`buildPage` runs when the user first opens a page, after the EUI options addon
is loaded, so `EllesmereUI.Widgets` (the same widget factory EUI's own pages
use) is always available there. Widgets such as `W:SectionHeader` and
`W:Toggle` take the parent and the current y offset and return the created
frame plus its height; subtract the height from your running offset as in the
quick-start example.

### `W:DualRow` row types

`W:DualRow(parent, yOffset, left, right)` -> `row, height` puts two settings
side by side, as EUI's own pages do. `left` and `right` each describe one
half. Fill halves left to right; never pass `nil` for `right`: use
`EllesmereUI.BlankRowCfg()` (a new blank half each call). Only the last row
of a section may have a blank half.

Every half has `type` and `text` (its label), and may have `tooltip`,
`disabled` (a function: `true` greys the half out and blocks it) and
`disabledTooltip` (why, shown on hover while disabled). The types:

| `type` | Fields |
|---|---|
| `"label"` | Just the label. |
| `"toggle"` | `getValue()`, `setValue(on)` |
| `"slider"` | `min`, `max`, `step`, `getValue()`, `setValue(v)` |
| `"dropdown"` | `values` (`{ [key] = label }`), `order` (a list of keys), `getValue()`, `setValue(key)`, optional `dropdownWidth` |
| `"colorpicker"` | `getValue()` -> `r, g, b[, a]`, `setValue(r, g, b, a)`, `hasAlpha` |
| `"multiSwatch"` | `swatches`: a list of `{ tooltip, getValue, setValue, hasAlpha }`, shown left to right. A swatch with `gradientPicker` edits a gradient (below). |
| `"input"` | `getValue()` -> text, `setValue(text)` (on Enter or focus loss), optional `inputWidth` |
| `"labeledButton"` | `buttonText`, `onClick`, optional `width`: a button on the right of the label |
| `"button"` | `onClick`, optional `width`: a button filling the half, `text` on it |
| `"reorderCheck"` | `items`, `getValue(key)`, `setValue(key, on)`, and for dragging `setOrder(keys)` (below) |

Every setter is recorded for EUI's Undo on its own. When a setter changes what
other rows show, call `EllesmereUI:RefreshPage()`.

**`reorderCheck`** is a checkbox dropdown whose rows can be dragged into
order, like the Minimap page's button list. `items` is a list (or a function
returning one) of `{ key, label }`; `fixed = true` keeps an item checkbox-only,
under the others. `setValue(key, on)` runs on each click, `setOrder(keys)` on
each drop with the movable keys in their new order, and `openOrder()` may give
the order to show when the menu opens. `hint` is a line above the rows
(`"Drag to Reorder"`), `grip = true` draws a drag handle on each row, and
`dropdownWidth` defaults to 210. Each click is an undo step for its key; with
`undoDeep = function() return yourSettingsTable end` (and `undoAfter`, called
after an undo) each click and drop is one step over every key of that table it
changed.

**Frame strata dropdowns:** `values = EllesmereUI.FRAME_STRATA_LABELS` with
`order = EllesmereUI.FRAME_STRATA_ORDER_BASE` (Background to Dialog) or
`FRAME_STRATA_ORDER_FULL` (up to Tooltip).

**Gradients:** a `multiSwatch` swatch with `gradientPicker` shows and edits a
gradient. Its own `getValue` / `setValue` are the end color.
`EllesmereUI.GradientPickerKeys(getTable, onKey, dirKey, apply [, extra])`
builds the `gradientPicker` for a gradient kept as `t[onKey]` (on or off) and
`t[dirKey]` (`"HORIZONTAL"` / `"VERTICAL"`) in the table `getTable()` returns,
calling `apply()` after each write. Put the picker's other fields in `extra`:
`start()` -> `r, g, b, a` (the start color as drawn), `setStart(r, g, b, a)`,
`startHasAlpha`, and `snapshot`, a function returning
`EllesmereUI.KeySnapshot(t, apply, key, ...)`: that puts the keys back as they
were when the picker opened, for its Cancel. Every field is listed at the top
of `EllesmereUIOptions/EllesmereUI_Widgets_Gradient.lua`.

## Search

The EUI global search (the search box in the sidebar) covers plugin pages the
same way it covers EUI's own. There is nothing to register:

- Every page is a search result on its own ("Page: Display" under
  "My Addon > General").
- Every row you build with `EllesmereUI.Widgets` is indexed with its label,
  tooltip and section, and a result scrolls to that row and highlights it.
- Your section label narrows the search to your plugin: "my addon scale" looks
  for "scale" in your modules only.

Rows are indexed when a page is built. For pages the user has not opened yet,
the first search runs a hidden pre-build pass: it calls your `buildPage` once
per page with a stub widget factory that only records labels and creates no
frames. That makes your options searchable before the user ever visits them,
but it means `buildPage` has to tolerate being run that way:

- Check `EllesmereUI.IsSearchPrebuild()` and skip side effects while it is
  true: registering events, hooking functions, starting timers, building
  previews or touching your addon's live frames.
- Frames you create yourself with `CreateFrame` on `parent` are real; keep
  them cheap or skip them during the pass.
- An error during the pass is swallowed and the page is indexed the first time
  the user opens it instead.

If a page cannot run that way at all (heavy previews, builders that must
always see real widgets), set `searchPrebuild = false` on its module. Its rows
then become searchable once the user has opened the page in the session.

Controls you draw yourself without `EllesmereUI.Widgets` are not indexed; the
page itself still is.

## Errors

Every callback you give EUI runs protected. If `buildPage` or any other
callback throws, the error is reported through the error handler and the panel
keeps working; a failed page simply shows empty.

## FAQ

**Can I add a page to an EUI module, e.g. an extra Unit Frames tab?** No. Put
it in your own section; that is the only place plugins can add pages.

**Do I need to wait for PLAYER_LOGIN?** No. Register from your main chunk or any
later point; the panel picks the section up whenever it is shown.

**My old code called `EllesmereUI:RegisterModule`, wrote into
`EllesmereUI._modules` or edited `EllesmereUI.ADDON_GROUPS`.** It keeps working.
A page your addon registers under a key of its own keeps that key, from any of
your code (a `loadstring` chunk included), and a group of your own that you
inserted into `EllesmereUI.ADDON_GROUPS` shows above or below EUI's groups,
wherever you inserted it, labelled from your entry in
`EllesmereUI._addonInfoByFolder`. A row you placed inside one of EUI's groups
appears in a section of your own instead, as does a page with no row (named
after your addon). Changes aimed at EUI's own pages are ignored (see
[Rules](#rules)). New code should use `RegisterPlugin`: it checks your spec,
guards your callbacks and lets you pick your section's label and position.

**Players see an update popup naming my addon. What should I change?**

| If your addon... | Do this instead |
|---|---|
| Adds a page or tab to an EUI module, for example by wrapping `EllesmereUI.RegisterModule` | Move that page into your own section with `RegisterPlugin` |
| Builds its own rows into EUI's sidebar, or draws its pages over EUI's content area | Register a plugin: EUI builds your rows and hands each page a frame to draw into |
| Inserts rows into one of EUI's sidebar sections | Register your own section; for now those rows are moved into one for you |

## Naming your addon

- Don't start your addon's folder name with `EllesmereUI`. EUI treats every
  such folder as one of its own modules: **Uninstall EllesmereUI** turns them
  off, and messages strip the prefix as if the folder were an EUI module.
- Use your folder name as the plugin id, the `folder` of
  `RegisterUnlockElements`, the `owner` of `RegisterUnlockModeListener`, and
  the prefix of your mover keys (`MyAddon_Frame`).

## Before you release

- [ ] Your section is registered with `RegisterPlugin`, using your folder name
      as the id.
- [ ] Nothing in your addon replaces or hooks EUI's own functions, pages or
      sidebar, or reads fields starting with `_`.
- [ ] `buildPage` skips side effects while `EllesmereUI.IsSearchPrebuild()` is
      true.
- [ ] After a `/reload`, opening the panel shows your section and no update
      popup naming your addon.
