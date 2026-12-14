-- Fence: the pure core.
--
-- Each function here gives the same result for the same arguments. No function
-- reads the game API, a frame, or saved state, so tests/core_test.lua can call
-- them without the game. Fence.lua holds all effects.
--
-- The rules:
--
--   - Junk is an item of poor quality (grey) that a vendor buys. The add-on
--     sells nothing else.
--   - A kept item is never junk. `keep` is a set of item IDs.
--   - The add-on repairs only if the player has the money for the full cost.

local _, ns = ...

local Core = {}
ns.Core = Core

--- The mark of a kept item: a closed lock.
Core.ICON = "Interface\\Buttons\\LockButton-Locked-Up"

--- The item quality "Poor": a grey item.
Core.POOR = 0

--- An amount of copper as text: "1g 20s 5c". Zero parts are left out.
function Core.Money(copper)
  copper = math.max(0, math.floor(tonumber(copper) or 0))
  local parts = {}
  local gold, silver = math.floor(copper / 10000), math.floor(copper / 100) % 100
  if gold > 0 then parts[#parts + 1] = gold .. "g" end
  if silver > 0 then parts[#parts + 1] = silver .. "s" end
  if copper % 100 > 0 or #parts == 0 then parts[#parts + 1] = (copper % 100) .. "c" end
  return table.concat(parts, " ")
end

--- True if the add-on sells this bag item. `item` holds: `id`, `quality`,
--- `noValue` (a vendor does not buy it), and `locked` (the game moves it
--- now, for example in a sale that is not complete).
function Core.IsJunk(item, keep)
  return type(item.id) == "number"
    and item.quality == Core.POOR
    and item.noValue == false
    and item.locked ~= true
    and not keep[item.id]
end

--- The sale of a bag: the items to sell, the number of units, and the
--- copper that the vendor pays. Each item also holds `bag`, `slot`, `count`,
--- and `price` (the price of one unit; nil if the game did not load it).
function Core.Plan(items, keep)
  local sales, units, copper = {}, 0, 0
  for _, item in ipairs(items) do
    if Core.IsJunk(item, keep) then
      local count = type(item.count) == "number" and item.count or 1
      sales[#sales + 1] = item
      units = units + count
      copper = copper + count * (type(item.price) == "number" and item.price or 0)
    end
  end
  return sales, units, copper
end

--- What to do about a repair: "repair", "poor" (not enough money), or nil
--- (nothing is damaged, or the vendor does not repair).
function Core.Repair(canRepair, cost, money)
  if not canRepair or type(cost) ~= "number" or cost <= 0 then return nil end
  return type(money) == "number" and money >= cost and "repair" or "poor"
end

--- Keeps the item, or stops that. Returns true if the item is now kept.
function Core.Toggle(keep, id)
  keep[id] = not keep[id] or nil
  return keep[id] == true
end

--- The slot of the buyback list to buy back, or nil. `ids` is the list:
--- slot -> item ID, or false. An item comes back if it is kept, the add-on
--- did not ask for it before (`pending`), and the player did not mark it
--- after the sale (`settled`). The function removes an item from `pending`
--- when it left the list.
function Core.Guard(ids, keep, pending, settled)
  local listed = {}
  for _, id in ipairs(ids) do
    if id then listed[id] = true end
  end
  for id in pairs(pending) do
    if not listed[id] then pending[id] = nil end
  end
  for slot, id in ipairs(ids) do
    if id and keep[id] and not pending[id] and not settled[id] then return slot end
  end
  return nil
end

--- The slash command as an action: { "status" }, { "list" }, { "help" },
--- { "set", key, value }, or { "keep", itemID }.
function Core.Command(text)
  text = type(text) == "string" and text or ""
  local id = text:match("item:(%d+)")
  if id then return { "keep", tonumber(id) } end
  text = text:lower():gsub("^%s+", ""):gsub("%s+$", "")
  if text == "" then return { "status" } end
  if text == "list" then return { "list" } end
  local key, value = text:match("^(%a+)%s+(%a+)$")
  if (key == "sell" or key == "repair") and (value == "on" or value == "off") then
    return { "set", key, value == "on" }
  end
  return { "help" }
end

local function Units(count)
  return count == 1 and "1 junk item" or count .. " junk items"
end

--- The chat line after a sale.
function Core.SaleLine(units, copper)
  return ("Sold %s for %s."):format(Units(units), Core.Money(copper))
end

--- The chat line after a repair.
function Core.RepairLine(cost)
  return ("Repaired your gear for %s."):format(Core.Money(cost))
end

--- The chat line if the player cannot pay the repair.
function Core.PoorLine(cost)
  return ("No repair: it costs %s, and you do not have that."):format(Core.Money(cost))
end

--- The chat line after a mark or after its removal. `name` is the item
--- link, or nil.
function Core.KeepLine(name, kept)
  name = type(name) == "string" and name ~= "" and name or "This item"
  if kept then return name .. " is kept: no vendor sale, no delete. Alt+right-click it again to stop." end
  return name .. " is not kept now."
end

--- The chat line when the add-on stops a sale or a delete of a kept item.
--- `what` is "sale" or "delete".
function Core.StopLine(name, what)
  name = type(name) == "string" and name ~= "" and name or "This item"
  if what == "sale" then return name .. " is kept: the add-on buys it back." end
  return name .. " is kept: no delete. Alt+right-click it in your bags to stop."
end

--- The tooltip line of a kept item, without the icon.
Core.TOOLTIP = "Fence: kept. No vendor sale, no delete."

--- The chat lines of /fence.
function Core.Status(sell, repair, kept)
  local function Word(on) return on and "on" or "off" end
  return {
    ("sell junk is %s, repair is %s, %d kept %s."):format(Word(sell), Word(repair), kept, kept == 1 and "item" or "items"),
    "/fence sell on|off, /fence repair on|off, /fence list. Alt+right-click a bag item to keep it.",
  }
end
