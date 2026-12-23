# CLAUDE.md

Be surgical with updates and only change the specific section of code required and no other.

## Project Overview

**LunaUITweaks_Nameplates** adds tank-threat health bar colours, quest marks, "casting at you" outlines and sound alerts to Blizzard's own enemy nameplates. It does not replace the nameplates.

- Runs standalone. When the main LunaUITweaks addon is installed, it also adds a "Nameplates" tab to that addon's config window.
- SavedVariables: `LunaNameplatesDB` (account-wide)
- Pure Lua with no build step and no libraries. Test in-game with `/reload`.
- **Two TOCs, one source tree:** `LunaUITweaks_Nameplates.toc` (Retail) and `LunaUITweaks_Nameplates_Camelot.toc` (WoW Forever, interface 16xxx). Their file lists must stay identical. Version bumps and new files go in **both**.

## File Map (TOC load order)

| File | Role |
|---|---|
| `utils/Secret.lua` | `addon.Secret`: helpers for secret values |
| `Client.lua` | `addon.Client`: `isForever`, `flavor`, `interface` |
| `EventBus.lua` | `addon.EventBus`: event dispatch with per-listener error isolation |
| `Core.lua` | Stand-down check, `DEFAULTS`, `ApplyDefaults`, `ResetDefaults`, `ApplyAll`, `addon.Font`, DB setup on `ADDON_LOADED` |
| `SoundAlerts.lua` | `addon.Sound`: plays `sounds/*.ogg` for the `cast`, `kick` and `threat` events, rate-limited |
| `NameplateColors.lua` | `addon.NameplateColors`: threat colours |
| `NameplateQuestMarks.lua` | `addon.NameplateQuestMarks`: quest icon, progress and outline; the shared plate glow; `/lnp debug` |
| `NameplateCastTarget.lua` | `addon.NameplateCastTarget`: outline and sounds for casts aimed at you |
| `NameplateThreatText.lua` | `addon.NameplateThreatText`: your threat percentage beside the bar (off by default) |
| `Config.lua` | Settings page, own window, slash commands, Settings > AddOns entry, tab in the main addon |
| `MinimapButton.lua` | Minimap button, created only when the main addon is absent |

**Stand-down:** older versions of the main addon contain this code. If `LunaUITweaks.NameplateColors` exists, `Core.lua` sets `addon.disabled`. Every file loaded after `Core.lua` must start with `if addon.disabled then return end`.

**Slash commands:** `/lnp` or `/lunanameplates` toggles the window, `/lnp debug` dumps the target's nameplate regions, `/lnp minimap` toggles the minimap button.

## Settings

- On first run, settings are copied from the main addon's old `UIThingsDB.nameplateColors`.
- **`ApplyDefaults` clamps every number to 0-1**, because most are colour components. Only the keys `size` (12-40), `thickness` (1-10) and `fontSize` (8-24) are exempt. A new numeric setting needs its own case there.
- String settings are only type-checked, except `anchor`, which must be `RIGHT`, `LEFT` or `TOP`.
- `ResetDefaults` wipes `LunaNameplatesDB` in place and creates new sub-tables. Never cache a sub-table such as `LunaNameplatesDB.questMarks`; look it up each time, as `DB()` and Config's `Section()` proxy do.
- `minimap` is deliberately not in `DEFAULTS`: it survives a reset, and its angle would be clamped.
- `BuildPage` can be built twice (own window and main addon tab). Each control adds a function to `refreshers` so that Reset and reopening show current values. Colour pickers and sliders apply through `Debounced`. The page scrolls and uses fixed y offsets; raise `PAGE_HEIGHT` when adding rows at the bottom.

## Secret Values and Taint

These rules matter most; breaking them causes errors or taint in combat and instances.

- Unit API results can be secret. Check `Secret.IsPublic(value)` before comparing, branching on, doing arithmetic with, or using a value as a table key.
- Never branch on a secret boolean. Pass it to `SetAlphaFromBoolean` or `SetVertexColorFromBoolean`. In the glow code, `g.cast` may be secret; test only `g.hasCast`.
- When a value is unreadable, fall back to Blizzard's look. Unknown threat must not be shown as "no tank".
- Check `IsForbidden()` before touching a plate or its `UnitFrame`.
- **Never call `CompactUnitFrame_UpdateHealthColor`.** It would run tainted. Only post-hook it with `hooksecurefunc`.
- Do not write fields onto Blizzard frames. Keep state in our own tables, keyed by plate or frame.
- Blizzard regions may only be recoloured, and must be restored afterwards (`nativeColors` for health bars, `RememberTint`/`Untint` for selection borders).
- Do not use `UISpecialFrames`, Blizzard dropdown templates or popup dialogs. The config window handles Escape itself, and options use cycling buttons or radio-style checks.

## How the Modules Work

**Threat colours.** `Colors.State(unit)` returns the first match:
1. `tapped`: tagged by someone else
2. `idleNeutral` / `idle`: out of combat
3. `selfTank`: you are a tank with threat
4. `selfThreat`: you have threat but are not a tank
5. `otherTank`: another tank has threat
6. `noTank`: no tank has threat

`nil` means not applicable or unreadable, and keeps Blizzard's colour. Each state name is also the settings key for its colour. The player's role and the list of possible tanks are cached; `OnGroupChanged` marks them for rebuild.

**Shared glow.** `NameplateQuestMarks` owns one glow per plate. `NameplateCastTarget` feeds it through `Marks.SetCastTarget`; the cast colour overrides the quest colour.
- Not your target: our own tinted copy of Blizzard's selection-border art.
- Your target: Blizzard's own selection border is tinted instead.
- Plates without that art: each module draws its own line outline.

**Threat percentage.** Never shares a position with visible quest marks: `ThreatText.Anchor()` resolves the position in use and leaves the saved choice alone. Changing any quest mark setting must therefore also call `NameplateThreatText.UpdateSettings` (Config's quest `Apply` does). The value may be secret: pass it only to `SetFormattedText`. The module reuses `Marks.PlateFor` and `Marks.AnchorsOf`, so it must load after `NameplateQuestMarks.lua`.

**Pooling.** Plates are reused for different units, so clear per-unit state on `NAME_PLATE_UNIT_ADDED` and `NAME_PLATE_UNIT_REMOVED`.

**Performance.** Quest marks read a tooltip per plate, so `UpdateSoon` handles at most 8 per frame and queues the rest. Quest log bursts are merged into one refresh after 0.3s, and threat refreshes after 0.1s. Keep new work inside these paths.

**EventBus.** Callbacks receive `(event, ...)`. Events unknown to the client are skipped. Quest marks, cast outlines and the threat percentage register their plate events only while enabled (`SyncEvents`). Wrap per-plate loops in `EventBus.Call` so one failing plate does not stop the rest.

## WoW Forever Differences

- Plates have no `namePlateUnitToken`. Loop over `nameplate1` to `nameplate40` instead.
- There are no specialisations, so the player's role is not inferred from spec.
- Some events and APIs are missing. Feature-detect them, or check `addon.Client.isForever`.

## Tests

`tests/*.lua` are standalone scripts with stubbed WoW APIs. Run them from the repo root, e.g. `lua tests/standalone_regressions.lua`. This machine has no `lua` binary, so use the system library:

```bash
for t in tests/*.lua; do python3 - "$t" <<'EOF'
import ctypes, sys
P, I, S = ctypes.c_void_p, ctypes.c_int, ctypes.c_char_p
l = ctypes.CDLL("liblua5.4.so.0")
l.luaL_newstate.restype = P
l.luaL_openlibs.argtypes = [P]
l.luaL_loadfilex.argtypes = [P, S, S]
l.lua_pcallk.argtypes = [P, I, I, I, ctypes.c_longlong, P]
l.lua_tolstring.argtypes = [P, I, P]
l.lua_tolstring.restype = S
L = l.luaL_newstate()
l.luaL_openlibs(L)
if l.luaL_loadfilex(L, sys.argv[1].encode(), None) or l.lua_pcallk(L, 0, -1, 0, 0, None):
    sys.exit("FAIL " + l.lua_tolstring(L, -1, None).decode())
EOF
done
```

- WoW runs Lua 5.1. Newer syntax (`//`, `&`, `goto`) passes here but breaks in-game.
- Stubs cannot reproduce taint or real secret values, so changes still need checking in-game on both clients.
- Tests build their own `addon` table. A module that starts using another shared helper needs it added to the stub.
- `standalone_regressions.lua` has its own file list, which omits `SoundAlerts.lua` and `MinimapButton.lua`.
- Delayed and queued work runs from `OnUpdate` frames. Call the test's `Pump()` to run it, and do not pick frames by creation order.

## Release

Pushing a `v*` tag runs `.github/workflows/release.yml` (BigWigs packager, uploads to CurseForge). Pushes to `main` do not build anything. Bump `## Version` in both TOCs first.

## API Documentation

These live in the main addon's repo, expected as a sibling folder:

- `../LunaUITweaks/.api/index.md`: API notes with secret-value and taint caveats. **Check this before using a WoW API that is new to this addon.**
- `../LunaUITweaks/docs/`: API docs extracted from the game client, one file per system.
