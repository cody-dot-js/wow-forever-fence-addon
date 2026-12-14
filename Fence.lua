-- Fence: the edges. Core.lua holds the rules.
--
-- When a vendor window opens, the add-on sells each junk item of your bags
-- and repairs your gear. It does nothing else by itself.
--
-- Alt+right-click a bag item to keep it. For a kept item:
--
--   - the add-on does not sell it
--   - if you sell it to a vendor, the add-on buys it back
--   - if you start a delete, the add-on puts the item back in your bags
--
-- The mark is for the item ID, so it applies to each stack of the item and
-- to each character of the account.

local _, ns = ...
local Core = ns.Core

local TAG = "|cff66ccffFence|r: "
local RETRY = 0.5 -- seconds from one pass at a vendor to the next
local PASSES = 3 -- the passes at one vendor window

local db -- FenceDB
local open = false -- a vendor window is open
local pending = {} -- item ID -> true: the add-on asked for the buyback
local settled = {} -- item ID -> true: marked after its sale, at this vendor
local listeners = {}

--- The value, or nil if the client hides it from add-ons. A hidden value
--- cannot be compared or used as a table key.
local function Plain(value)
  if issecretvalue and issecretvalue(value) then return nil end
  return value
end

local function Say(text)
  print(TAG .. text)
end

local function ItemID(link)
  local id = Plain((C_Item.GetItemInfoInstant(link)))
  return type(id) == "number" and id or nil
end

local function Kept(id)
  return type(id) == "number" and db ~= nil and db.keep[id] == true
end

local function Changed()
  for _, listener in ipairs(listeners) do
    listener()
  end
end

--- The items of the bags, as Core.Plan reads them.
local function ReadBags()
  local items = {}
  for bag = 0, NUM_BAG_SLOTS or 4 do
    for slot = 1, Plain(C_Container.GetContainerNumSlots(bag)) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      local id = type(info) == "table" and Plain(info.itemID)
      if type(id) == "number" then
        local _, _, _, _, _, _, _, _, _, _, price = C_Item.GetItemInfo(id)
        items[#items + 1] = {
          bag = bag, slot = slot, id = id, quality = Plain(info.quality), noValue = Plain(info.hasNoValue),
          locked = Plain(info.isLocked), count = Plain(info.stackCount), price = Plain(price),
        }
      end
    end
  end
  return items
end

--- The ID of each item in the buyback list of the vendor: slot -> ID, or
--- false.
local function ReadBuyback()
  local ids = {}
  for slot = 1, Plain(GetNumBuybackItems()) or 0 do
    local link = Plain(GetBuybackItemLink(slot))
    ids[slot] = type(link) == "string" and ItemID(link) or false
  end
  return ids
end

-- The vendor.

--- One pass at the vendor: sells the junk, then repairs. The money of a sale
--- comes a moment later, and the game can refuse a sale in a large batch, so
--- a pass that sold an item starts one more pass.
local function Visit(pass)
  if not open then return end
  local sold = false
  if db.sell then
    local sales, units, copper = Core.Plan(ReadBags(), db.keep)
    for _, item in ipairs(sales) do
      C_Container.UseContainerItem(item.bag, item.slot)
    end
    if units > 0 then
      sold = true
      Say(Core.SaleLine(units, copper))
    end
  end
  local again = sold and pass < PASSES
  if db.repair and CanMerchantRepair() then
    local cost, can = GetRepairAllCost()
    cost = Plain(cost)
    local verdict = Core.Repair(Plain(can), cost, Plain(GetMoney()))
    if verdict == "repair" then
      RepairAllItems()
      Say(Core.RepairLine(cost))
    elseif verdict == "poor" and not again then
      Say(Core.PoorLine(cost))
    end
  end
  if again then C_Timer.After(RETRY, function() Visit(pass + 1) end) end
end

--- Buys back a kept item that the player sold.
local function Guard()
  if not open then return end
  local ids = ReadBuyback()
  local slot = Core.Guard(ids, db.keep, pending, settled)
  if not slot then return end
  pending[ids[slot]] = true
  local link = Plain(GetBuybackItemLink(slot))
  BuybackItem(slot)
  Say(Core.StopLine(link, "sale"))
end

--- Stops the delete of a kept item. The game shows its delete prompt only
--- while the item is on the cursor.
local function StopDelete()
  local kind, id, link = GetCursorInfo()
  if Plain(kind) ~= "item" or not Kept(Plain(id)) then return end
  ClearCursor()
  Say(Core.StopLine(Plain(link), "delete"))
end

-- The mark.

--- Keeps the item, or stops that.
local function Toggle(id, link)
  local kept = Core.Toggle(db.keep, id)
  if kept and open then
    -- A stack that the player sold before the mark stays sold.
    for _, sold in ipairs(ReadBuyback()) do
      if sold == id then settled[id] = true end
    end
  end
  Say(Core.KeepLine(link, kept))
  Changed()
end

--- The game calls HandleModifiedItemClick for a click with a modifier key
--- on an item. Only a bag item gives its place.
local function OnModifiedClick(link, place)
  if not db or not IsAltKeyDown() or IsControlKeyDown() or IsShiftKeyDown() then return end
  if GetMouseButtonClicked() ~= "RightButton" then return end
  if type(place) ~= "table" or not place:IsBagAndSlot() then return end
  link = Plain(link)
  local id = type(link) == "string" and ItemID(link)
  if id then Toggle(id, link) end
end

local function OnTooltip(tooltip, data)
  if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
  if not Kept(type(data) == "table" and Plain(data.id) or nil) then return end
  tooltip:AddLine("|T" .. Core.ICON .. ":14|t " .. Core.TOOLTIP, 0.6, 0.8, 1)
  tooltip:Show() -- the tooltip gets its new size
end

local function NewMark(button)
  local mark = button:CreateTexture(nil, "OVERLAY")
  mark:SetTexture(Core.ICON)
  mark:SetSize(16, 16)
  return mark
end

local function UseBaganator()
  local api = Baganator and Baganator.API
  if not (api and api.RegisterCornerWidget and api.RequestItemButtonsRefresh) then return end
  api.RegisterCornerWidget("Fence", "fence", function(_, details)
    return Kept(Plain(details.itemID))
  end, NewMark, { corner = "bottom_left", priority = 1 })
  listeners[#listeners + 1] = function() api.RequestItemButtonsRefresh() end
end

-- The bags of the game. An item button -> its mark.
local marks = setmetatable({}, { __mode = "k" })

--- The bag windows of the game.
local function GameBags()
  local frames = { ContainerFrameCombinedBags }
  for index = 1, NUM_CONTAINER_FRAMES or 13 do
    frames[#frames + 1] = _G["ContainerFrame" .. index]
  end
  return frames
end

local function MarkGameBags()
  for _, frame in ipairs(GameBags()) do
    if frame.EnumerateValidItems and frame:IsVisible() then
      for _, button in frame:EnumerateValidItems() do
        local info = C_Container.GetContainerItemInfo(button:GetBagID(), button:GetID())
        local show = Kept(type(info) == "table" and Plain(info.itemID) or nil)
        if show and not marks[button] then
          marks[button] = NewMark(button)
          marks[button]:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 1, 1)
        end
        if marks[button] then marks[button]:SetShown(show) end
      end
    end
  end
end

local function UseGameBags()
  listeners[#listeners + 1] = MarkGameBags
  for _, frame in ipairs(GameBags()) do
    frame:HookScript("OnShow", MarkGameBags)
    -- The game fills the item buttons of a bag with this function.
    if frame.UpdateItems then hooksecurefunc(frame, "UpdateItems", MarkGameBags) end
  end
end

-- Events.

local events = CreateFrame("Frame")
for _, event in ipairs({
  "PLAYER_LOGIN", "MERCHANT_SHOW", "MERCHANT_CLOSED", "MERCHANT_UPDATE", "BAG_UPDATE_DELAYED", "DELETE_ITEM_CONFIRM",
}) do
  events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" then
    FenceDB = type(FenceDB) == "table" and FenceDB or {}
    db = FenceDB
    if db.sell == nil then db.sell = true end
    if db.repair == nil then db.repair = true end
    db.keep = type(db.keep) == "table" and db.keep or {}
    hooksecurefunc("HandleModifiedItemClick", OnModifiedClick)
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnTooltip)
    UseBaganator()
    UseGameBags()
    return
  end
  if not db then return end
  if event == "MERCHANT_SHOW" then
    open, pending, settled = true, {}, {}
    Visit(1)
  elseif event == "MERCHANT_CLOSED" then
    open = false
  elseif event == "DELETE_ITEM_CONFIRM" then
    StopDelete()
  else
    Guard()
  end
end)

SLASH_FENCE1 = "/fence"
SlashCmdList.FENCE = function(text)
  if not db then return end
  local action = Core.Command(text)
  if action[1] == "set" then
    db[action[2]] = action[3]
  elseif action[1] == "keep" then
    local _, link = C_Item.GetItemInfo(action[2])
    return Toggle(action[2], Plain(link))
  elseif action[1] == "list" then
    local count = 0
    for id in pairs(db.keep) do
      local _, link = C_Item.GetItemInfo(id)
      count = count + 1
      Say(Plain(link) or ("item " .. id))
    end
    if count == 0 then Say("No item is kept.") end
    return
  end
  local count = 0
  for _ in pairs(db.keep) do
    count = count + 1
  end
  for _, line in ipairs(Core.Status(db.sell, db.repair, count)) do
    Say(line)
  end
end
