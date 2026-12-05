if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIMail.lua -- a mailbox window in place of Blizzard's: the inbox
--  with quick-open buttons per mail type, mail read in a popup, and a Send
--  page with an address book. The module itself is the switch, as Bags: off
--  until enabled from the EllesmereUI sidebar (TOC DefaultState: disabled).
-------------------------------------------------------------------------------
local ADDON_NAME = ...
if not (EllesmereUI and EllesmereUI._ModuleNS and EllesmereUI.Lite) then EUI_CLIENT_BLOCKED = true; return end -- stale-parent guard
local ns = select(2, ...)
EllesmereUI._ModuleNS[ADDON_NAME] = ns  -- LOD options files read this module ns via the registry

local EML = EllesmereUI.Lite.NewAddon(ADDON_NAME)
ns.addon = EML

local defaults = {
    profile = {
        mail = {
            keepFree     = 0,         -- bag slots opening leaves free
            showQuick    = true,      -- quick-open buttons under the inbox
            popup        = true,      -- read a mail in a popup beside the window
            bookSort     = "recent",  -- address book order: "recent", "level" or "name"
            -- the Send page's rows of name buttons: which show, top to bottom
            nameRows     = { order = { "alts", "recent", "friends" }, alts = true, recent = true, friends = false },
            takeAction   = "delete",  -- row Take button: "delete" (as Shift-click) or "take"
            columns = { type = true, items = true, gold = true, left = true, take = false },
            -- the right-hand columns, left to right (Type always sits before the subject)
            columnOrder = { "items", "gold", "left", "take" },
            -- color: the background tint (nil = black at 25%, as the bags);
            -- gradient / gradientDir / gradientColor: the optional gradient to gradientColor
            look = { scale = 1, opacity = 100, strata = "HIGH" },
            window = {},              -- position, size, lock
        },
    },
}

---The mail settings of the active profile.
function ns.P()
    local db = EML.db
    return db and db.profile and db.profile.mail
end

-------------------------------------------------------------------------------
--  Events. ns:On(event, fn) adds a handler (several per event). Two sets:
--  MAIL_SHOW / MAIL_CLOSED always, the rest only while a
--  mailbox is open. ns:Listen / ns:Fire carry the module's own messages.
-------------------------------------------------------------------------------
local handlers = {}
local GATE = { MAIL_SHOW = true, MAIL_CLOSED = true }
local registered = {}
local mailOpen = false

local function Dispatch(_, event, ...)
    if event == "MAIL_SHOW" then ns.SetMailOpen(true) end
    local list = handlers[event]
    if list then
        for i = 1, #list do list[i](...) end
    end
    if event == "MAIL_CLOSED" then ns.SetMailOpen(false) end
end

local function Want(event)
    return GATE[event] or mailOpen
end

local function SyncEvent(event)
    local want = Want(event) and true or false
    if want == (registered[event] or false) then return end
    registered[event] = want or nil
    if want then
        -- an event this client lacks must not stop the rest
        if not pcall(EML.RegisterEvent, EML, event, Dispatch) then registered[event] = nil end
    else
        EML:UnregisterEvent(event)
    end
end

function ns.SyncEvents()
    for event in pairs(handlers) do SyncEvent(event) end
end

function ns.SetMailOpen(open)
    mailOpen = open and true or false
    ns.SyncEvents()
end

function ns.IsMailOpen() return mailOpen end

function ns:On(event, fn)
    local list = handlers[event]
    if not list then list = {}; handlers[event] = list end
    list[#list + 1] = fn
end

local listeners = {}

function ns:Listen(msg, fn)
    local list = listeners[msg]
    if not list then list = {}; listeners[msg] = list end
    list[#list + 1] = fn
end

function ns:Fire(msg, ...)
    local list = listeners[msg]
    if not list then return end
    for i = 1, #list do list[i](...) end
end

-------------------------------------------------------------------------------
--  Lifecycle
-------------------------------------------------------------------------------
---Re-reads the profile: events, and the window if it exists (profile switch,
---the options page, a reset).
function ns.Apply()
    ns.SyncEvents()
    if ns.MailUI and ns.MailUI.Apply then ns.MailUI.Apply() end
end

function EML:OnInitialize()
    EML.db = EllesmereUI.Lite.NewDB("EllesmereUIMailDB", defaults)
    -- Global bridge for options <-> main communication
    _G._EML_DB = EML.db
    _G._EML_Apply = ns.Apply
end

function EML:OnEnable()
    ns.SyncEvents()
    -- before the first mailbox: Blizzard's window unseen, holding no panel slot
    if ns.MailUI and ns.MailUI.TakeOver then ns.MailUI.TakeOver() end
end
