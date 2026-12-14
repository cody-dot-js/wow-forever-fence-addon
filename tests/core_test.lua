-- Checks the pure core: the rules of Core.lua, with no game.

local H = dofile("tests/helpers.lua")
local eq = H.eq
local Core = H.Load({ "Core.lua" }).Core

local function Item(fields)
  local item = { id = 1, quality = 0, noValue = false, locked = false, count = 1, price = 10 }
  for key, value in pairs(fields or {}) do
    item[key] = value
  end
  return item
end

-- Money.
eq(Core.Money(0), "0c", "no money")
eq(Core.Money(5), "5c", "copper")
eq(Core.Money(1200), "12s", "silver with no copper")
eq(Core.Money(12005), "1g 20s 5c", "each part")
eq(Core.Money(30000), "3g", "gold only")
eq(Core.Money(10007), "1g 7c", "no silver")
eq(Core.Money(nil), "0c", "no number")

-- Junk.
eq(Core.IsJunk(Item(), {}), true, "a grey item that a vendor buys")
eq(Core.IsJunk(Item({ quality = 1 }), {}), false, "a white item")
eq(Core.IsJunk(Item({ quality = false }), {}), false, "a quality that the game did not give")
eq(Core.IsJunk(Item({ noValue = true }), {}), false, "a grey item with no price")
eq(Core.IsJunk(Item({ noValue = false, id = false }), {}), false, "an item with no ID")
eq(Core.IsJunk(Item({ locked = true }), {}), false, "a locked item")
eq(Core.IsJunk(Item(), { [1] = true }), false, "a kept item")
eq(Core.IsJunk(Item(), { [2] = true }), true, "an other item is kept")

-- The sale.
do
  local items = {
    Item({ id = 1, count = 3, price = 10 }),
    Item({ id = 2, quality = 2 }),
    Item({ id = 3, count = 1, price = 250 }),
    Item({ id = 4, price = false }),
    Item({ id = 5, count = 20, price = 1 }),
  }
  local sales, units, copper = Core.Plan(items, { [5] = true })
  eq(#sales, 3, "the items to sell")
  eq(sales[1].id .. " " .. sales[2].id .. " " .. sales[3].id, "1 3 4", "which items, in bag order")
  eq(units, 5, "the units")
  eq(copper, 280, "the copper: an item with no known price adds none")
  local none, zero = Core.Plan({}, {})
  eq(#none + zero, 0, "an empty bag")
end

-- The repair.
eq(Core.Repair(true, 100, 100), "repair", "the exact money")
eq(Core.Repair(true, 100, 99), "poor", "too little money")
eq(Core.Repair(true, 0, 100), nil, "no damage")
eq(Core.Repair(false, 100, 100), nil, "the game says no repair")
eq(Core.Repair(true, nil, 100), nil, "no cost")
eq(Core.Repair(true, 100, nil), "poor", "no money value")

-- The mark.
do
  local keep = {}
  eq(Core.Toggle(keep, 7), true, "keep")
  eq(keep[7], true, "the set after keep")
  eq(Core.Toggle(keep, 7), false, "stop")
  eq(next(keep), nil, "the set is empty after stop")
end

-- The buyback.
do
  local keep = { [7] = true, [9] = true }
  eq(Core.Guard({ 3, 7, 9 }, keep, {}, {}), 2, "the first kept item")
  eq(Core.Guard({ 3, false, 4 }, keep, {}, {}), nil, "no kept item")
  eq(Core.Guard({ 7, 9 }, keep, { [7] = true }, {}), 2, "an item that the add-on asked for is not asked again")
  eq(Core.Guard({ 7, 9 }, keep, {}, { [7] = true, [9] = true }), nil, "items that were marked after the sale")
  local pending = { [7] = true }
  eq(Core.Guard({ 3 }, keep, pending, {}), nil, "the item came back")
  eq(pending[7], nil, "an item that left the list is not pending")
  eq(Core.Guard({ 7 }, keep, pending, {}), 1, "a new sale of the item")
end

-- The slash command.
local function Command(text)
  local action = Core.Command(text)
  return table.concat({ tostring(action[1]), tostring(action[2]), tostring(action[3]) }, " ")
end
eq(Command(""), "status nil nil", "no text")
eq(Command(nil), "status nil nil", "no argument")
eq(Command("  LIST "), "list nil nil", "list")
eq(Command("sell off"), "set sell false", "sell off")
eq(Command("Repair  ON"), "set repair true", "repair on")
eq(Command("sell maybe"), "help nil nil", "a wrong value")
eq(Command("keep on"), "help nil nil", "a wrong key")
eq(Command("keep |Hitem:6948::::|h[Hearthstone]|h"), "keep 6948 nil", "an item link")

-- The lines.
eq(Core.SaleLine(1, 5), "Sold 1 junk item for 5c.", "a sale of one")
eq(Core.SaleLine(14, 12005), "Sold 14 junk items for 1g 20s 5c.", "a sale of many")
eq(Core.RepairLine(350), "Repaired your gear for 3s 50c.", "a repair")
eq(Core.PoorLine(350), "No repair: it costs 3s 50c, and you do not have that.", "no money")
eq(Core.KeepLine("[Rock]", false), "[Rock] is not kept now.", "stop")
eq(Core.KeepLine(nil, false), "This item is not kept now.", "no name")
eq(Core.Status(true, false, 1)[1], "sell junk is on, repair is off, 1 kept item.", "the status")
eq(Core.Status(false, true, 2)[1], "sell junk is off, repair is on, 2 kept items.", "the status, plural")
