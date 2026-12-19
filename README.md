# App Switcher for Omarchy

macOS-style app switcher overlay for [Omarchy](https://omarchy.org/). Super+Tab shows open apps as icons in the center of the screen. Tab cycles, Shift+Tab goes back, Enter / click / releasing Super focuses that app — including if it lives on another workspace or monitor.

One icon per app class (Chrome is one slot even with several windows). Alt+Tab still cycles windows. Super+Ctrl+Tab still jumps to the former workspace.

This is a fork of [920four4/omarchy-app-switcher](https://github.com/920four4/omarchy-app-switcher), which wrote the switcher. This version changes how it looks:

- Centered on the screen instead of at the top
- Semi-transparent light grey background, with a white border that fades toward the bottom
- Even margins around the icons, and a drop shadow under each one
- Dark highlight and underline on the selected app, so they show on light grey
- Omarchy's agent console gets the agent icon instead of a blank slot

The look is the same in every Omarchy theme.

Plugin id: `920four.app-switcher` (overlay). Modeled on `omarchy.emojis` / `omarchy.clipboard`.

## Install

```sh
omarchy plugin add https://github.com/cameronlockey/omarchy-app-switcher.git --enable
```

It keeps the original's plugin id, so the two can't be installed together. If you have the original, run `omarchy plugin remove 920four.app-switcher` first. Your keybindings keep working. After switching or updating, run `omarchy restart shell` to load the new version.

Omarchy's default Super+Tab is **next workspace**. Unbind it, then bind the switcher in `~/.config/hypr/bindings.lua`:

```lua
hl.unbind("SUPER + TAB")
hl.unbind("SUPER + SHIFT + TAB")
o.bind("SUPER + TAB", "App switcher", "omarchy-shell shell summon 920four.app-switcher '{\"action\":\"next\"}'")
o.bind("SUPER + SHIFT + TAB", "App switcher previous", "omarchy-shell shell summon 920four.app-switcher '{\"action\":\"prev\"}'")
```

Hyprland reloads that file on save. If the bind does not take immediately:

```sh
hyprctl reload
hyprctl configerrors
```

Optional, to go back with Super+` while the switcher is open, like on a Mac. When it is closed, the key still toggles Omarchy's Quake console:

```lua
o.rebind("SUPER + code:49", "App switcher previous / Quake console", function()
  if #hl.get_layers({ namespace = "omarchy-app-switcher" }) > 0 then
    hl.exec_cmd("omarchy-shell shell summon 920four.app-switcher '{\"action\":\"prev\"}'")
  else
    hl.dispatch(hl.dsp.workspace.toggle_special("qconsole"))
  end
end)
```

Optional recovery hatch if the strip ever sticks on screen:

```lua
o.bind("SUPER + SHIFT + ESCAPE", "Close app switcher", "omarchy-shell shell hide 920four.app-switcher")
```

## Use

| Shortcut | Action |
|---|---|
| Super+Tab | Open switcher / next app |
| Super+Shift+Tab | Previous app |
| Tab / Right | Next while open |
| Shift+Tab / Left | Previous while open |
| Enter, Space, click, or release Super | Focus that app |
| Esc or click the dimmed scrim | Cancel |

## Change the look

There are no settings, so edit `AppSwitcher.qml` and run `omarchy restart shell`.

| What | Where |
|---|---|
| Background color and opacity | `Qt.rgba(0.85, 0.85, 0.87, 0.65)`; the last number is the opacity |
| Border gradient | `gradient:` under `borderSpec` |
| Icon size and margins | `iconSize`, `cellSize` and `pad` |
| Icon shadow | the `shadow` lines under `MultiEffect` |

`omarchy plugin update` refuses to update a plugin with local edits, so fork this repo if you want to keep yours.

For Mac-style colorful icons, run `omarchy icons set Original`. Omarchy's default icon set recolors them to match your theme. This changes the icons everywhere, not only here.

## Why focus waits until the overlay closes

The overlay takes exclusive keyboard while open, so Hyprland cannot focus another window until the strip is gone. Enter/click remembers the window, closes the overlay, then runs:

1. focus that monitor
2. focus that workspace
3. focus that window by address (`hl.dsp.focus`)
4. raise it by address (`hl.dsp.window.alter_zorder`), so it also comes forward on a floating workspace, where focus alone leaves it behind the other windows

That is why apps on another workspace or screen still get you there.

## Remove

```sh
omarchy plugin remove 920four.app-switcher
```

That disables the plugin and deletes the git checkout. It does not edit Hyprland binds. If you added the Super+Tab binds yourself, remove them from `~/.config/hypr/bindings.lua` (and restore next/previous workspace if you still want those on Super+Tab).

## External dependencies

No sudo, no install hooks, no extra packages. Uses Omarchy Shell + Hyprland only.

## Files

| File | Role |
|---|---|
| `manifest.json` | Overlay contract (`keepLoaded`) |
| `AppSwitcher.qml` | Icon strip + exclusive keyboard grab |

Not affiliated with Omarchy / Basecamp. Offered as an external plugin so it can be tried without changing Omarchy defaults.
