# Fluidd

Swaps the Snapmaker-shipped Fluidd web UI for the current upstream release.

## What you get

- Input-shaper graphs.
- Integrated config and G-code editors.
- Tool-colour preview.
- A modern bed-mesh visualizer.
- UI plugins: add-ons that other Bespok3d plugins put into Fluidd. They are listed under
  **Settings > UI plugins**, where each one can be turned off.

This version is built with switchboard, the piece that loads UI plugins. The Bespok3d changes the
earlier versions carried come back as UI plugins. This plugin's own UI plugin hides the unused tool
buttons; the Spoolman helper plugin brings the Spoolman buttons, the lane weight box rule and the
fresh spool list. The lane bar, the spool bars and multi colour spools come back in coming versions.

## Configuration

- **Fluidd port** (default `80`): the port Fluidd is served on.
- **Hide unused tool buttons** (default `off`): on, the tool row shows one button per lane the
  printer actually has, instead of all 32 the firmware keeps room for. Reload the page after
  changing this.

## How it works

Snapmaker serves `/home/lava/fluidd` through nginx. This plugin symlinks that path to a
Bespok3d-managed build of upstream Fluidd v1.38.1, and adds one nginx location, `/ui-modules/`, the
folder Fluidd reads its UI plugins from.

## Uninstall

Removing the plugin deletes the symlink and the `/ui-modules/` location, and the overlay filesystem falls back to the
Snapmaker-shipped copy automatically. No backup is needed.

## After installing or updating: refresh the browser

Fluidd is a PWA: your browser caches its assets through a service worker, so a freshly
installed or updated Fluidd may keep showing the old version until the cache clears. If the UI
looks unchanged after an install/update:

1. Hard-refresh the page (Ctrl/Cmd + Shift + R), possibly more than once.
2. If it still looks stale, open the browser's DevTools, go to **Application > Service Workers**
   and **Unregister**, then **Application > Storage > Clear site data**, and reload.

This is a browser caching quirk, not a failed install.

## Notes

- Snapmaker U1.
- Pairs with **Mainsail** if you want both frontends side by side on different ports.
