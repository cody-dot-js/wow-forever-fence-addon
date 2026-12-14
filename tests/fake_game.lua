-- A small fake of the WoW API, enough to run the add-on outside the game.
-- It is the edge of the test. A test sets what the game would do (give an
-- item, open a vendor, click an item) and reads what a player would see: the
-- bags, the money, the chat, the marks, and the tooltip line.
--
-- Strict globals are on while the add-on runs: a read of a global that the
-- fake does not define is an error. A frame method that the fake does not
-- know is an error too.
--
-- The fields of the fake on a widget start with "_". The add-on owns the
-- other fields.

local Fake = {}

local methods = {}
function methods:SetScript(what, fn) self._scripts[what] = fn end
function methods:HookScript(what, hook)
  local original = self._scripts[what]
  self._scripts[what] = function(...)
    if original then original(...) end
    hook(...)
  end
end
function methods:RegisterEvent(event) self._events[event] = true end
function methods:SetTexture(texture) self._texture = texture end
function methods:SetShown(shown) self._shown = shown and true or false end
function methods:Show() self._shown = true end
function methods:IsVisible() return self._shown end
function methods:SetPoint() end
function methods:SetSize() end
function methods:GetID() return self._slot end
function methods:GetBagID() return 0 end
function methods:CreateTexture()
  local texture = Fake.New("Texture")
  texture._owner = self
  return texture
end
function methods:AddLine(text) self._lines[#self._lines + 1] = text end

function Fake.New(kind)
  local widget = { _kind = kind, _scripts = {}, _events = {}, _shown = true, _lines = {} }
  Fake.widgets[#Fake.widgets + 1] = widget
  -- A name with a capital first letter is a method. Other names are fields
  -- of the add-on, and read as nil until the add-on sets them.
  return setmetatable(widget, { __index = function(_, key)
    if methods[key] or not tostring(key):match("^%u") then return methods[key] end
    error("unknown frame method: " .. tostring(key), 2)
  end })
end

-- Globals that the add-on can read as nil: they are not in each client or
-- in each session.
local OPTIONAL = { Baganator = true, FenceDB = true, ContainerFrameCombinedBags = true }

local function Link(item)
  return "|Hitem:" .. item.id .. "|h[" .. item.name .. "]|h"
end

local function LinkID(link)
  return tonumber(tostring(link):match("item:(%d+)"))
end

--- Sends a game event to each frame that registered it.
function Fake.Fire(event, ...)
  for _, widget in ipairs(Fake.widgets) do
    if widget._events[event] and widget._scripts.OnEvent then widget._scripts.OnEvent(widget, event, ...) end
  end
end

--- Installs the fake API as globals. Options: `baganator` (the Baganator
--- add-on is there), `saved` (the saved variables of an earlier session),
--- `money` (copper), `repairs` (the vendor repairs), `cost` (the repair
--- cost in copper), `lag` (the vendor pays only when a test calls
--- Fake.Pay).
function Fake.Install(options)
  options = options or {}
  Fake.widgets, Fake.chat, Fake.timers = {}, {}, {}
  Fake.bag = {}                    -- slot -> item, the one bag of the player
  Fake.size = 16                   -- the slots of the bag
  Fake.money = options.money or 0
  Fake.owed = 0                    -- sale money that the vendor did not pay yet
  Fake.cost = options.cost or 0
  Fake.merchant = false            -- a vendor window is open
  Fake.buyback = {}                -- the buyback list of the vendor
  Fake.cursor = nil                -- the slot of the item on the cursor
  Fake.keys = {}                   -- the modifier keys and the mouse button of a click
  Fake.secret = {}                 -- a value that issecretvalue reports as hidden
  Fake.widget = nil                -- the corner widget that the add-on gave to Baganator
  Fake.refreshes = 0               -- the refreshes that the add-on asked of Baganator
  Fake.tips = {}                   -- the tooltip functions of the add-on

  local tooltip = Fake.New("GameTooltip")
  Fake.tooltip = tooltip
  -- The bag window of the game, with one item button for each slot.
  local bags = Fake.New("Frame")
  bags._buttons = {}
  for slot = 1, Fake.size do
    bags._buttons[slot] = Fake.New("ItemButton")
    bags._buttons[slot]._slot = slot
  end
  rawset(bags, "EnumerateValidItems", function(self) return ipairs(self._buttons) end)
  rawset(bags, "UpdateItems", function() end)
  Fake.gameBags = bags

  local function Slot(bag, slot)
    return bag == 0 and Fake.bag[slot] or nil
  end
  local function FreeSlot()
    for slot = 1, Fake.size do
      if not Fake.bag[slot] then return slot end
    end
  end

  local globals = {
    FenceDB = options.saved,
    NUM_BAG_SLOTS = 4,
    NUM_CONTAINER_FRAMES = 1,
    ContainerFrame1 = bags,
    GameTooltip = tooltip,
    ItemRefTooltip = Fake.New("GameTooltip"),
    SlashCmdList = {},
    Enum = { TooltipDataType = { Item = 0 } },
    issecretvalue = function(value) return value == Fake.secret end,
    print = function(text) Fake.chat[#Fake.chat + 1] = text end,
    CreateFrame = function(kind) return Fake.New(kind) end,
    hooksecurefunc = function(object, method, hook)
      if type(object) == "string" then object, method, hook = _G, object, method end
      local original = assert(rawget(object, method), "no function to hook: " .. method)
      rawset(object, method, function(...)
        original(...)
        hook(...)
      end)
    end,
    C_Timer = { After = function(_, fn) Fake.timers[#Fake.timers + 1] = fn end },
    C_Container = {
      GetContainerNumSlots = function(bag) return bag == 0 and Fake.size or 0 end,
      GetContainerItemInfo = function(bag, slot)
        local item = Slot(bag, slot)
        if not item then return nil end
        return {
          itemID = item.hidden and Fake.secret or item.id, quality = item.quality or 1, stackCount = item.count or 1,
          hasNoValue = (item.price or 0) == 0, isLocked = item.sold == true, hyperlink = Link(item),
        }
      end,
      -- At a vendor, a use of an item sells it. The item stays in the bag,
      -- locked, until the vendor pays.
      UseContainerItem = function(bag, slot)
        local item = Slot(bag, slot)
        assert(Fake.merchant, "use of an item with no vendor")
        assert(item and not item.sold, "use of an empty or locked slot")
        item.sold = true
        Fake.owed = Fake.owed + (item.price or 0) * (item.count or 1)
        if not options.lag then Fake.Pay() end
      end,
    },
    C_Item = {
      GetItemInfoInstant = function(link) return type(link) == "number" and link or LinkID(link) end,
      GetItemInfo = function(id)
        for _, list in ipairs({ Fake.bag, Fake.buyback }) do
          for _, item in pairs(list) do
            if item.id == id then
              return item.name, Link(item), item.quality or 1, 1, 1, "", "", 20, "", 1, item.price or 0
            end
          end
        end
        return nil
      end,
    },
    CanMerchantRepair = function() return options.repairs == true end,
    GetRepairAllCost = function() return Fake.cost, Fake.cost > 0 end,
    RepairAllItems = function()
      assert(Fake.money >= Fake.cost, "repair with too little money")
      Fake.money, Fake.cost = Fake.money - Fake.cost, 0
    end,
    GetMoney = function() return Fake.money end,
    GetNumBuybackItems = function() return #Fake.buyback end,
    GetBuybackItemLink = function(slot) return Fake.buyback[slot] and Link(Fake.buyback[slot]) or nil end,
    BuybackItem = function(slot)
      local item, to = table.remove(Fake.buyback, slot), FreeSlot()
      assert(item and to, "buyback of nothing, or full bags")
      Fake.money = Fake.money - (item.price or 0) * (item.count or 1)
      Fake.bag[to] = item
      Fake.Fire("BAG_UPDATE_DELAYED")
    end,
    GetCursorInfo = function()
      local item = Fake.cursor and Fake.bag[Fake.cursor]
      if item then return "item", item.id, Link(item) end
    end,
    ClearCursor = function() Fake.cursor = nil end,
    IsAltKeyDown = function() return Fake.keys.alt == true end,
    IsControlKeyDown = function() return Fake.keys.ctrl == true end,
    IsShiftKeyDown = function() return Fake.keys.shift == true end,
    GetMouseButtonClicked = function() return Fake.keys.button end,
    HandleModifiedItemClick = function() return false end,
    TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) Fake.tips[#Fake.tips + 1] = fn end },
  }
  if options.baganator then
    globals.Baganator = { API = {
      RegisterCornerWidget = function(_, id, onUpdate, onInit, position)
        Fake.widget = { id = id, onUpdate = onUpdate, onInit = onInit, position = position }
      end,
      RequestItemButtonsRefresh = function() Fake.refreshes = Fake.refreshes + 1 end,
    } }
  end
  Fake.names = {}
  for name, value in pairs(globals) do
    Fake.names[#Fake.names + 1] = name
    rawset(_G, name, value)
  end
  setmetatable(_G, {
    __index = function(_, key)
      if OPTIONAL[key] or tostring(key):match("^ContainerFrame%d+$") then return nil end
      error("read of an unknown global: " .. tostring(key), 2)
    end,
  })
end

--- Removes the fake. Returns the saved variables of the session.
function Fake.Uninstall()
  setmetatable(_G, nil)
  local saved = rawget(_G, "FenceDB")
  for _, name in ipairs(Fake.names) do
    rawset(_G, name, nil)
  end
  for _, name in ipairs({ "FenceDB", "SLASH_FENCE1" }) do
    rawset(_G, name, nil)
  end
  rawset(_G, "print", Fake.realPrint)
  return saved
end
Fake.realPrint = print

function Fake.Login()
  Fake.Fire("PLAYER_LOGIN")
end

--- Puts an item in the first free slot. Returns the slot. `item` holds
--- `id`, `name`, `quality`, `price` (of one unit), `count`, and `hidden`
--- (the client hides the item ID).
function Fake.Give(item)
  for slot = 1, Fake.size do
    if not Fake.bag[slot] then
      Fake.bag[slot] = item
      return slot
    end
  end
  error("the bag is full")
end

--- The vendor pays each sale: the items go to the buyback list.
function Fake.Pay()
  for slot = 1, Fake.size do
    local item = Fake.bag[slot]
    if item and item.sold then
      item.sold = nil
      Fake.bag[slot] = nil
      Fake.buyback[#Fake.buyback + 1] = item
    end
  end
  Fake.money, Fake.owed = Fake.money + Fake.owed, 0
  Fake.Fire("BAG_UPDATE_DELAYED")
  Fake.Fire("MERCHANT_UPDATE")
end

function Fake.OpenVendor()
  Fake.merchant = true
  Fake.Fire("MERCHANT_SHOW")
end

function Fake.CloseVendor()
  Fake.merchant, Fake.buyback = false, {}
  Fake.Fire("MERCHANT_CLOSED")
end

--- The player sells the item of a slot to the open vendor.
function Fake.Sell(slot)
  C_Container.UseContainerItem(0, slot)
end

--- Runs the timers that the add-on started, and the timers that those
--- start.
function Fake.RunTimers()
  while #Fake.timers > 0 do
    table.remove(Fake.timers, 1)()
  end
end

--- A click on the bag item of a slot. `keys` holds `alt`, `ctrl`, `shift`,
--- and `button`.
function Fake.Click(slot, keys)
  Fake.keys = keys
  local place = { IsBagAndSlot = function() return true end }
  HandleModifiedItemClick(Link(Fake.bag[slot]), place)
  Fake.keys = {}
end

--- Alt+right-click on the bag item of a slot.
function Fake.AltRightClick(slot)
  Fake.Click(slot, { alt = true, button = "RightButton" })
end

--- A modified click on an item link in the chat: the game gives no place.
function Fake.ClickLink(item)
  Fake.keys = { alt = true, button = "RightButton" }
  HandleModifiedItemClick(Link(item))
  Fake.keys = {}
end

--- The player drops the item of a slot outside the bags: the game asks to
--- confirm the delete. Returns true if the prompt stays, which is while the
--- item is on the cursor.
function Fake.StartDelete(slot)
  Fake.cursor = slot
  Fake.Fire("DELETE_ITEM_CONFIRM", Fake.bag[slot].name)
  local stays = Fake.cursor ~= nil
  Fake.cursor = nil
  return stays
end

--- The names of the items in the bag, in slot order.
function Fake.Bag()
  local names = {}
  for slot = 1, Fake.size do
    if Fake.bag[slot] then names[#names + 1] = Fake.bag[slot].name end
  end
  return table.concat(names, ", ")
end

--- The chat lines since the last call, without the tag of the add-on.
function Fake.Chat()
  local lines = {}
  for _, line in ipairs(Fake.chat) do
    lines[#lines + 1] = (line:gsub("^|cff66ccffFence|r: ", ""):gsub("|Hitem:%d+|h(%b[])|h", "%1"))
  end
  Fake.chat = {}
  return table.concat(lines, "\n")
end

--- The text that the add-on adds to the tooltip of an item.
function Fake.Hover(id)
  Fake.tooltip._lines = {}
  for _, tip in ipairs(Fake.tips) do
    tip(Fake.tooltip, { id = id })
  end
  return table.concat(Fake.tooltip._lines, "\n")
end

--- The item IDs that have the mark in the bags of Baganator.
function Fake.BaganatorMarks()
  local ids = {}
  for slot = 1, Fake.size do
    local item = Fake.bag[slot]
    if item and Fake.widget.onUpdate(nil, { itemID = item.id }) then ids[#ids + 1] = item.id end
  end
  return table.concat(ids, " ")
end

--- The slots that show the mark in the bags of the game.
function Fake.GameMarks()
  Fake.gameBags._scripts.OnShow(Fake.gameBags)
  local slots = {}
  for slot, button in ipairs(Fake.gameBags._buttons) do
    for _, widget in ipairs(Fake.widgets) do
      if widget._kind == "Texture" and widget._owner == button and widget._shown then slots[#slots + 1] = slot end
    end
  end
  return table.concat(slots, " ")
end

--- Runs the slash command of the add-on.
function Fake.Slash(text)
  SlashCmdList.FENCE(text)
end

return Fake
