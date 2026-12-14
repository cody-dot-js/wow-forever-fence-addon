# Agent guide

Fence is a World of Warcraft add-on for the WoW Forever client (`_forever_`, interface 16001). [README.md](README.md) describes the features, the limits, and the files.

## Install it for a user

1. Find the game folder. Defaults:
   - macOS: `/Applications/World of Warcraft`
   - Windows: `C:\Program Files (x86)\World of Warcraft`
   If it is not there, ask the user for the path. Do not search the full disk.
2. Make sure that `<game>/_forever_` exists. If it does not, stop and tell the user: this add-on is only for WoW Forever.
3. Look at `<game>/_forever_/Interface/AddOns/Fence`.
   - It does not exist: `git clone --depth 1 https://github.com/cody-dot-js/wow-forever-fence-addon.git "<game>/_forever_/Interface/AddOns/Fence"`
   - It is a git clone of this repository: `git -C "<that folder>" pull --ff-only`
   - It is something else: stop and ask the user. Do not delete it.
4. Make sure that `<game>/_forever_/Interface/AddOns/Fence/Fence.toc` exists. The folder name must be `Fence`.
5. Tell the user to start the game again and to enable **Fence** in the add-on list. A `/reload` does not find a new add-on. You cannot do this step.

On macOS and Linux, `./install.sh ["<game>"]` does steps 2 to 4.

Do not change other add-ons, the `WTF` folder, or game files.

## Change the code

Read [README.md](README.md) first: **What it does**, **Limits**, and **How it works**.

- Put logic in `Core.lua` as a pure function, and add its cases to `tests/core_test.lua`. `Fence.lua` reads the game API and owns the effects.
- A change that a player sees gets a check in `tests/addon_test.lua`, through the fake game API. If the add-on calls a new game API, add it to `tests/fake_game.lua`.
- Run `luajit tests/run.lua` after each change. Each file must print `ok`.
- A new test must be able to fail: break the code, see the test fail, then restore the code.
- A wrong sale loses an item of the player. Fence sells only an item of Poor quality that is not kept. Do not add a second source of junk without a request from the user.
- Fence never deletes an item and never accepts a prompt.
- Fence acts by itself only on `MERCHANT_SHOW` and its passes. Keep it that way.
- Pass each value that the game returns through `Plain` before you compare it or use it as a table key. The client hides some values from add-ons.
- A new add-on file goes in `Fence.toc` and in the file list in `tools/package.sh`. A new file that is not for the game goes in `.gitattributes`.
- Run `tools/package.sh` after a commit that adds or removes a file.
- You cannot run the game. Tell the user which behaviour is not tested in the game.
- Do not copy code or data from other add-ons.
- Do not push a tag or publish a release unless the user tells you to.
