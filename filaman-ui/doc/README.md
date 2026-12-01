# filaman-ui

A FilaMan card for Fluidd and Mainsail. It shows the spool FilaMan has on each extruder: the
filament name, its colour and, when FilaMan knows both, the grams left out of a full spool.

- **Clear** takes the spool off that extruder in FilaMan.
- **Repush** sends the assigned spools to the printer again, as FilaMan does when it starts.

The card only shows and clears spools. You assign a spool with FilaMan itself, by an NFC tap or its
own app.

## What it needs

- Fluidd or Mainsail from Bespok3d, in a build that carries switchboard. Installing without one is
  refused.
- The filaman plugin. Without it the card does not show, and nothing changes on the page.
- A printer without a Moonraker login. With the Moonraker Login plugin on, the card cannot ask the
  printer anything yet, so it does not show.

## Where it is

On the dashboard, as a card called FilaMan. You can move it or turn it off like any other card, and
turn the whole snap-in off under Settings > Switchboard, where it is called FilaMan. Reload the page
after.

Based on ManuelW77's FilaMan card for Fluidd.
