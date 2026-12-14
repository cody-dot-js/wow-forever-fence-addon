# Fence

A World of Warcraft add-on for the **WoW Forever** client. It sells your grey items and repairs your gear when you open a vendor. It also lets you keep an item, so that you cannot sell or delete it by accident.

```
Fence: Sold 14 junk items for 1g 20s 5c.
Fence: Repaired your gear for 3s 50c.
```

## What it does

- **Sell.** When a vendor window opens, Fence sells each grey item in your bags that the vendor buys. It sells nothing else.
- **Repair.** If the vendor repairs, Fence repairs all your gear with your own money. If you do not have the money, it tells you the cost and does not repair.
- **Keep.** Alt+right-click an item in your bags to keep it. There is no prompt. Alt+right-click it again to stop.

A kept item:

- shows a lock in its bottom left corner, in the bags of [Baganator](https://github.com/plusmouse/Baganator) and in the bags of the game
- has a line in its tooltip: `Fence: kept. No vendor sale, no delete.`
- is never sold by Fence, also if it is grey
- comes back if you sell it to a vendor: Fence buys it back immediately
- goes back to your bags if you start a delete: the delete prompt closes

The mark is for the item, not for one stack. It applies to each stack of the item and to each character of your account.

Fence does nothing when no vendor window is open, apart from the keep mark.

## Commands

| Command | Result |
| --- | --- |
| `/fence` | Shows the settings and the number of kept items. |
| `/fence sell off` | Stops the sale of junk. `on` starts it again. |
| `/fence repair off` | Stops the repair. `on` starts it again. |
| `/fence list` | Shows the kept items. |
| `/fence [item link]` | Keeps the item of the link, or stops that. Shift-click an item to put its link in the chat line. |

## Limits

- Fence can stop a vendor sale and a delete. It cannot stop a trade, a mail, an auction, or a disenchant.
- The buyback needs a free bag slot. The buyback list of a vendor has 12 slots, and the list is empty after you close the window.
- With Baganator, an Alt+click also makes Baganator flash the items that are the same. That is a Baganator feature.
- If you use an other add-on that sells junk or repairs (for example the "Auto Sell Junk" and "Auto Repair" options of Polestar), set those options to off, or use `/fence sell off` and `/fence repair off`.

## Install

The add-on folder must have the name `Fence`.

### With the script (macOS, Linux)

```sh
curl -fsSL https://raw.githubusercontent.com/cody-dot-js/wow-forever-fence-addon/main/install.sh | sh
```

If the game is not in `/Applications/World of Warcraft`, clone the repository and give the path:

```sh
./install.sh "/path/to/World of Warcraft"
```

Run the script again to update.

### With git

macOS:

```sh
git clone https://github.com/cody-dot-js/wow-forever-fence-addon.git "/Applications/World of Warcraft/_forever_/Interface/AddOns/Fence"
```

Windows:

```bat
git clone https://github.com/cody-dot-js/wow-forever-fence-addon.git "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\Fence"
```

### With an agent

Give this repository to a coding agent and ask it to install the add-on. [AGENTS.md](AGENTS.md) has the steps.

Then start the game again and enable **Fence** in the add-on list. A `/reload` does not find a new add-on.

## How it works

| File | Contents |
| --- | --- |
| `Core.lua` | The rules, as pure functions: what junk is, the sale of a bag, the repair decision, the buyback decision, the slash command, and each chat line. |
| `Fence.lua` | The edges: game events, the bags, the vendor, the click, the marks, and the tooltip line. |

- **Sale.** On `MERCHANT_SHOW`, Fence reads the bags. An item is junk if its quality is Poor, a vendor buys it, the game does not move it now, and it is not kept. Fence calls `C_Container.UseContainerItem` for each junk item. The game can refuse a sale in a large batch, so a pass that sold an item starts one more pass after 0.5 seconds. There are 3 passes at most.
- **Repair.** Fence calls `RepairAllItems` if `CanMerchantRepair` is true, the cost is more than zero, and you have the money. The money of a sale comes a moment later, so the next pass tries again.
- **Keep.** The game calls `HandleModifiedItemClick` for a click with a modifier key on an item. Fence hooks it and acts only on Alt+right-click of a bag item.
- **Buyback.** While the vendor window is open, Fence reads the buyback list on each bag change. It buys back a kept item one time. An item that you marked after its sale stays sold.
- **Delete.** On `DELETE_ITEM_CONFIRM`, Fence clears the cursor if the item on it is kept. The delete prompt of the game closes when the cursor has no item.

Fence saves its settings and the kept items in `FenceDB`, for the account.

## Develop

```sh
luajit tests/run.lua   # the tests
tools/package.sh       # the release zip, from the last commit
```

The tests run the add-on on a fake of the game API ([tests/fake_game.lua](tests/fake_game.lua)). [AGENTS.md](AGENTS.md) has the rules for a change.

## License

[MIT](LICENSE)
