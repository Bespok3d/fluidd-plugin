# Changelog

## 0.1.0-pre

- First version. A FilaMan card in Fluidd and in Mainsail shows the spool FilaMan has on each
  extruder, with its colour and the grams left, which follow the print. Clear takes a spool off an
  extruder, and Repush sends the assigned spools to the printer again.
- The card shows only on a printer where FilaMan runs. Without it, nothing changes on the page.
- The card asks the printer the way the page does, with the same login, so it also works behind a
  proxy, on any port, and on a printer that needs a login.
- Based on ManuelW77's FilaMan card for Fluidd.
