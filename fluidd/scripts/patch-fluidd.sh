#!/bin/sh
# Apply every Bespok3d modification to the vendored upstream Fluidd bundle.
#
# The bundle in files/fluidd/ is upstream's own build. These are the only edits
# this plugin makes to it, and each one exists because upstream has not taken
# the change yet. Every patch is literal text, idempotent, and fails loudly if
# its upstream text is gone: a minified chunk that changed shape must be
# re-derived by hand, never skipped silently.
#
# The one exception is a patch upstream has since taken: it is recognised by what
# upstream's fix leaves in the bundle, skipped, and the skip is printed (9j).
#
# fetch-fluidd.sh runs this automatically after extracting a new release, so a
# re-vendor never loses a patch. Run it directly to re-check an existing tree.
#
# Usage: ./scripts/patch-fluidd.sh            apply (and re-check) every patch
#        ./scripts/patch-fluidd.sh --verify   check only, change nothing
#
# The gate runs --verify, so a vendored bundle that lost a patch fails the build.

set -eu

VERIFY_ONLY=""
if [ "${1:-}" = "--verify" ]; then
  VERIFY_ONLY="yes"
fi

PLUGIN_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ASSETS_DIR="$PLUGIN_DIR/files/fluidd/assets"
# A patch that does not depend on the Fluidd version is applied to every channel this repo vendors,
# not only to the one this script sits in.
REPO_ROOT="$(cd "$PLUGIN_DIR/.." && pwd)"

if [ ! -d "$ASSETS_DIR" ]; then
  echo "ERROR: $ASSETS_DIR not found; run ./scripts/fetch-fluidd.sh first" >&2
  exit 1
fi

# Upstream chunk filenames carry a content hash that changes every release, so
# each chunk is found by its stable prefix and must resolve to exactly one file.
resolve_chunk() {
  prefix="$1"
  # shellcheck disable=SC2086 # the glob is the point: it resolves the hashed chunk name
  set -- $ASSETS_DIR/$prefix-*.js
  if [ ! -f "$1" ]; then
    echo "ERROR: no chunk matching $prefix-*.js in $ASSETS_DIR" >&2
    exit 1
  fi
  if [ "$#" -ne 1 ]; then
    echo "ERROR: $# chunks match $prefix-*.js; expected exactly one" >&2
    exit 1
  fi
  echo "$1"
}

# A file this plugin adds to the bundle, rather than an edit to upstream's own text. The vendored
# tree is deleted and re-extracted on a re-vendor, so the file has to be put back the same way a
# patch is.
install_file() {
  label="$1"
  source_file="$2"
  destination="$3"

  if cmp -s "$source_file" "$destination"; then
    echo "  $label: present"
    return 0
  fi

  if [ -n "$VERIFY_ONLY" ]; then
    echo "ERROR: $label: $(basename "$destination") is missing or out of date" >&2
    echo "  Run ./scripts/patch-fluidd.sh to install it." >&2
    exit 1
  fi

  cp "$source_file" "$destination"
  echo "  $label: installed"
}

apply_patch() {
  label="$1"
  chunk="$2"
  upstream_text="$3"
  patched_text="$4"

  # grep -F reads a newline as the start of another pattern, so a two-line patched_text matches
  # when only its first line is there and the patch silently reports itself present.
  case "$upstream_text$patched_text" in
    *"
"*)
      echo "ERROR: $label: a patch's text must be one line" >&2
      exit 1
      ;;
  esac

  if grep -qF "$patched_text" "$chunk"; then
    echo "  $label: present"
    return 0
  fi

  if [ -n "$VERIFY_ONLY" ]; then
    echo "ERROR: $label: missing from $(basename "$chunk")" >&2
    echo "  Run ./scripts/patch-fluidd.sh to apply it." >&2
    exit 1
  fi

  if ! grep -qF "$upstream_text" "$chunk"; then
    echo "ERROR: $label: upstream text not found in $(basename "$chunk")" >&2
    echo "  Upstream changed this code. Re-derive the patch by hand, then" >&2
    echo "  update this script. Do not skip it." >&2
    exit 1
  fi

  UPSTREAM_TEXT="$upstream_text" PATCHED_TEXT="$patched_text" \
    perl -0777 -i -pe 's/\Q$ENV{UPSTREAM_TEXT}\E/$ENV{PATCHED_TEXT}/g' "$chunk"

  if ! grep -qF "$patched_text" "$chunk"; then
    echo "ERROR: $label: replacement did not land in $(basename "$chunk")" >&2
    exit 1
  fi
  echo "  $label: applied"
}

DASHBOARD_CHUNK="$(resolve_chunk Dashboard)"
INDEX_CHUNK="$(resolve_chunk index)"
# shellcheck source=/dev/null # the helper is read from the plugin dir at run time, as check.sh reads gate-lib.sh
. "$PLUGIN_DIR/scripts/power-loading-upstream.sh"
AFC_DIALOG_CHUNK="$(resolve_chunk AfcPrintStartDialogTool)"

echo "Checking Bespok3d patches in $ASSETS_DIR..."

# 1. AFC lane Eject gating. Upstream enables Eject only when the lane's tool is
#    NOT loaded, which is backwards for a toolchanger: on the U1 a lane can only
#    be ejected while its tool is mounted. Ours also locks Eject while a print
#    is running, matching Load/Unload, and stays usable while paused.
#    Upstream PR fluidd-core/fluidd#1899. See doc/CHANGELOG.md 0.1.2 and 0.1.4.
apply_patch "AFC eject gating" "$DASHBOARD_CHUNK" \
  'disabled:e.toolLoaded||!e.laneRunout&&e.toolLoaded' \
  'disabled:!e.laneActive||e.printerPrinting'

# 2. AFC print-start dialog trigger. Upstream opens the dialog only when the
#    file's metadata carries a per-tool weight list named `filament_weights`.
#    Snapmaker's Moonraker publishes the same list as `filament_weight`, so the
#    dialog never opened on a U1. Accept either name. A file with no metadata at all still opens
#    the dialog, as upstream does.
# shellcheck disable=SC2016 # the backticks are JavaScript string literals in the bundle, not shell
apply_patch "AFC dialog trigger" "$INDEX_CHUNK" \
  'shouldShowAfcDialog(e){return this.afc==null?!1:e==null||(e!=null&&`filament_weights`in e?(e.filament_weights??[]).filter(e=>e>0):[]).length>0}' \
  'shouldShowAfcDialog(e){return this.afc==null?!1:e==null||(e?.filament_weights??e?.filament_weight??[]).filter(e=>e>0).length>0}'

# 3. Which tools the file actually uses, same field-name reason as 2.
#
#    This is also the one place that knows both which tools the file uses and
#    how to talk to the printer, so it is where the count is declared. The U1
#    keeps room for 32 logical tools and every entry no file ever set reads as
#    fed by the first lane, so without the count the AFC panel lists T0 through
#    T30 on lane one. The watcher returns an empty command when the printer has
#    no afc-lite or already holds the right count, so nothing is sent twice and
#    a printer without the plugin is never sent a command it would reject.
#    The dialog also opens before the file's metadata has loaded, and a file
#    not known yet uses no tools, so nothing is declared until it is known.
apply_patch "AFC dialog tool list" "$INDEX_CHUNK" \
  'get usedTools(){return(this.currentFile?.filament_weights??[]).reduce((e,t,n)=>(t>0&&e.push(n),e),[])}' \
  'get usedTools(){let e=(this.currentFile?.filament_weights??this.currentFile?.filament_weight??[]).reduce((t,n,r)=>(n>0&&t.push(r),t),[]),b3dToolsInPlay=this.currentFile?window.b3dAfcToolmap?.toolsInPlayDeclaration(e)??"":"";return b3dToolsInPlay&&E.printerGcodeScript(b3dToolsInPlay),e}'

# 4. The per-tool row inside the dialog. Same field-name reason as 2, plus:
#    Snapmaker's Moonraker publishes filament_name and filament_type as one
#    semicolon-joined string, not a list, so indexing them by tool yielded a
#    single character. Fluidd already ships getStringArray for exactly this and
#    uses it on the history path; use it here too when the value is a string.
#
#    The colour is worse than a name-only mismatch. Upstream reads
#    `filament_colors`, which on a U1 is not the file's colours at all: the
#    printer builds that list from the spools sitting in its own lanes, so the
#    dialog showed the lane colours and not the ones the file was sliced with.
#    The slicer's own per-filament colours arrive as `filament_colour`, one
#    semicolon-joined string, split the same way. Fall back to the old field,
#    which is all a non-Snapmaker Moonraker publishes.
# shellcheck disable=SC2016 # $filters is a Vue property name and the backticks are JavaScript, not shell
apply_patch "AFC dialog tool row" "$AFC_DIALOG_CHUNK" \
  'let e=this.file.filament_colors??[],t=this.file.filament_name??[],n=this.file.filament_type??[],r=this.file.filament_weights??[];' \
  'let e=this.file.filament_colour?this.$filters.getStringArray(this.file.filament_colour):this.file.filament_colors??[],t=Array.isArray(this.file.filament_name)?this.file.filament_name:this.$filters.getStringArray(this.file.filament_name??``),n=Array.isArray(this.file.filament_type)?this.file.filament_type:this.$filters.getStringArray(this.file.filament_type??``),r=this.file.filament_weights??this.file.filament_weight??[];'

# 5. Open that dialog for a print the printer is already holding. A print sent from a slicer with
#    "start printing after upload" never reaches a browser, so upstream's trigger (opening the
#    dialog from the file list) never fires and the file runs with whatever map was left over. The
#    afc-lite plugin keeps such a print from starting and raises a flag; the watcher below opens
#    the dialog on it. Inert on a printer without afc-lite, which never raises the flag.
install_file "AFC toolmap watcher" \
  "$PLUGIN_DIR/patches/afc-toolmap.js" \
  "$PLUGIN_DIR/files/fluidd/b3d-afc-toolmap.js"

apply_patch "AFC toolmap watcher loaded" "$PLUGIN_DIR/files/fluidd/index.html" \
  '<div id="app"></div>' \
  '<div id="app"></div><script src="./b3d-afc-toolmap.js"></script>'

# 6. The dialog's print button. A held print has not started yet and its file has not been
#    selected, so upstream's call would start it without the map that was just made; releasing the
#    hold is what starts it. With no print held, and on a bundle where the watcher never loaded,
#    this is upstream's own behaviour.
# shellcheck disable=SC2016 # the backticks are a JavaScript string literal in the bundle, not shell
apply_patch "AFC toolmap release" "$INDEX_CHUNK" \
  'handlePrint(){this.filename&&(E.printerPrintStart(this.filename),' \
  'handlePrint(){this.filename&&(window.b3dAfcToolmap?.releaseHeldPrint()?E.printerGcodeScript(`AFC_TOOLMAP_GO`):E.printerPrintStart(this.filename),'

# 7. The dialog being dismissed. A held print waits for an answer and never starts by itself, so
#    closing the dialog without printing has to tell the printer to drop it, or the file stays held
#    and the dialog comes back on the next browser reload. The watcher answers false here when the
#    print button is what closed the dialog, and on a bundle where the watcher never loaded.
# shellcheck disable=SC2016 # the backticks are a JavaScript string literal in the bundle, not shell
apply_patch "AFC toolmap dismissal" "$INDEX_CHUNK" \
  'onOpenChange(e){e&&this.filename&&this.currentFile==null&&E.serverFilesMetadata(this.filename)}' \
  'onOpenChange(e){!e&&window.b3dAfcToolmap?.heldPrintWasAbandoned()&&E.printerGcodeScript(`AFC_TOOLMAP_CANCEL`),e&&this.filename&&this.currentFile==null&&E.serverFilesMetadata(this.filename)}'

# 8. Moonraker's subscription cache. Snapmaker's firmware answers printer.objects.subscribe out of
#    another connection's cached status whenever every object asked for is already covered, and
#    Moonraker never caches configfile.settings. The second browser to open the page, and every
#    later subscribe the first one makes, therefore gets a configfile with the settings stripped
#    out: the Tune page empties and the extruder controls vanish. Asking as well for one object
#    name the printer has never heard of, different on every call, means no other subscription can
#    cover the request and the printer is asked for real. Klipper answers an unknown object with
#    nothing and logs nothing, so this costs one empty entry in the reply.
#
#    The name has to be new on every call, not once per page load: the connection's own previous
#    subscription counts as covering it, so a page that reused one name lost its settings again on
#    its second subscribe. Measured on the bench printer.
# shellcheck disable=SC2016 # the backticks are JavaScript in the bundle, not shell
CACHE_BUST_UPSTREAM='printerObjectsSubscribe(e,t){return Q(`printer.objects.subscribe`,{dispatch:`printer/onPrinterObjectsSubscribe`,...t,params:{objects:e}})}'
# shellcheck disable=SC2016 # the backticks are JavaScript in the bundle, not shell
CACHE_BUST_PATCHED='printerObjectsSubscribe(e,t){return Q(`printer.objects.subscribe`,{dispatch:`printer/onPrinterObjectsSubscribe`,...t,params:{objects:Object.assign({},e,{["b3d_cachebust_"+Math.random().toString(36).slice(2,10)]:null})}})}'

# 8a. The same cache answers printer.objects.list, which is the call Fluidd makes first and the one
#     it needs before it knows what to subscribe to. That request carries no objects at all, so
#     there is nothing in it to vary: a second browser, or a reload, asks a question the firmware
#     has already answered for someone else and waits. The page then draws its frame with no
#     printer objects behind it. Moonraker ignores a parameter it does not know, checked on the
#     bench printer, so a throwaway parameter makes the request new without changing the answer.
# shellcheck disable=SC2016 # the backticks are JavaScript in the bundle, not shell
OBJECT_LIST_UPSTREAM='printerObjectsList(e){return Q(`printer.objects.list`,{dispatch:`printer/onPrinterObjectsList`,...e})}'
# shellcheck disable=SC2016 # the backticks are JavaScript in the bundle, not shell
OBJECT_LIST_PATCHED='printerObjectsList(e){return Q(`printer.objects.list`,{dispatch:`printer/onPrinterObjectsList`,...e,params:{["b3d_cachebust_"+Math.random().toString(36).slice(2,10)]:null}})}'

channels_cache_busted=0
for socket_chunk in "$REPO_ROOT"/*/files/fluidd/assets/socketActions-*.js; do
  [ -f "$socket_chunk" ] || continue

  channel_path="${socket_chunk#"$REPO_ROOT"/}"
  channel="${channel_path%%/*}"

  apply_patch "Moonraker cache bust ($channel)" "$socket_chunk" \
    "$CACHE_BUST_UPSTREAM" \
    "$CACHE_BUST_PATCHED"

  apply_patch "Moonraker cache bust on the object list ($channel)" "$socket_chunk" \
    "$OBJECT_LIST_UPSTREAM" \
    "$OBJECT_LIST_PATCHED"

  # Fluidd's service worker precaches the hashed chunk with a null revision, which tells it the URL
  # can never change its contents. A browser that already holds this build would go on serving the
  # unpatched chunk from its own cache forever; giving the entry a revision is what makes it fetch
  # ours. Bump the revision string whenever the patch above changes.
  apply_patch "Moonraker cache bust served fresh ($channel)" "${socket_chunk%/assets/*}/sw.js" \
    "{\"revision\":null,\"url\":\"assets/$(basename "$socket_chunk")\"}" \
    "{\"revision\":\"b3d-cachebust-3\",\"url\":\"assets/$(basename "$socket_chunk")\"}"

  channels_cache_busted=$((channels_cache_busted + 1))
done

if [ "$channels_cache_busted" -eq 0 ]; then
  echo "ERROR: Moonraker cache bust: no vendored Fluidd bundle found under $REPO_ROOT" >&2
  exit 1
fi

# 9. The tool row. The U1 registers a T0 to T31 gcode macro whatever it has lanes for, so the row
#    lists 32 buttons on a 4 lane printer. The settings file the daemon renders at install says
#    whether the plugin's "Hide unused tool buttons" setting is on and holds the rule; the row asks
#    it, passing Fluidd's own extruder list so the count comes from the printer and never from a
#    number written here. With the setting off, and on a bundle where the settings file never
#    loaded, every tool is kept, which is upstream's own behaviour.
install_file "Tool button rule" \
  "$PLUGIN_DIR/files/b3d-tool-buttons.js.tmpl" \
  "$PLUGIN_DIR/files/fluidd/b3d-tool-buttons.js"

apply_patch "Tool button rule loaded" "$PLUGIN_DIR/files/fluidd/index.html" \
  '<script src="./b3d-afc-toolmap.js"></script>' \
  '<script src="./b3d-afc-toolmap.js"></script><script src="./b3d-tool-buttons.js"></script>'

# shellcheck disable=SC2016 # $typedGetters is a Vue property name and the backticks are JavaScript
apply_patch "Tool row hides unused tools" "$DASHBOARD_CHUNK" \
  'Object.keys(e).filter(e=>/^t\d+$/i.test(e))' \
  'Object.keys(e).filter(toolCommand=>/^t\d+$/i.test(toolCommand)&&(window.b3dToolButtons?window.b3dToolButtons.keepsToolButton(toolCommand,this.$typedGetters[`printer/getExtruders`]):!0))'

# 9b. Which name the AFC lane card shows. Upstream reads the name off the Spoolman record the
#     browser has cached and only falls back to the lane's own filament_name when that record is
#     missing, so the label the printer pushes into the lane never reaches the card while Spoolman
#     answers. The Bespok3d Spoolman helper pushes the brand and the product line into that lane
#     field on purpose, because the card already prints the material and the colour on their own
#     lines. Read the lane first and keep upstream's Spoolman name as the fallback, so a printer
#     without the helper shows exactly what it showed before.
apply_patch "AFC lane name" "$INDEX_CHUNK" \
  'filamentName:r?.filament?.name||t?.filament_name||void 0,' \
  'filamentName:t?.filament_name||r?.filament?.name||void 0,'

# 9c. The lane card's hover tooltip prints the Spoolman vendor and then the name. With 9b the name
#     already opens with the brand, so the tooltip read "ELEGOO, ELEGOO Translucent". Print the
#     vendor only when the name does not already start with it.
apply_patch "AFC lane tooltip vendor" "$DASHBOARD_CHUNK" \
  'e.spoolFilamentVendor?[e._v(' \
  'e.spoolFilamentVendor&&e.spoolFilamentName?.indexOf(e.spoolFilamentVendor)!==0?[e._v('

# 9d. The Bespok3d Spoolman buttons in the AFC unit header. The Spoolman Klipper helper registers
#     the SH_ gcode commands and Klipper publishes every command it has registered, so the rule file
#     below draws a button only for a command this printer actually answers. On a printer without
#     that plugin, and on a bundle where the rule file never loaded, the header is upstream's own.
install_file "AFC Spoolman header buttons" \
  "$PLUGIN_DIR/patches/afc-spoolman-header.js" \
  "$PLUGIN_DIR/files/fluidd/b3d-afc-spoolman-header.js"

apply_patch "AFC Spoolman header buttons loaded" "$PLUGIN_DIR/files/fluidd/index.html" \
  '<script src="./b3d-tool-buttons.js"></script>' \
  '<script src="./b3d-tool-buttons.js"></script><script src="./b3d-afc-spoolman-header.js"></script>'

# shellcheck disable=SC2016 # the backticks are a JavaScript string literal in the bundle, not shell
apply_patch "AFC Spoolman header" "$DASHBOARD_CHUNK" \
  't(ye),e._l(e.hubs,function(e){return t(`afc-card-unit-hub`,{key:e,attrs:{name:e}})})' \
  't(ye),window.b3dAfcSpoolmanHeader?window.b3dAfcSpoolmanHeader.headerButtons(t,e):[],e._l(e.hubs,function(e){return t(`afc-card-unit-hub`,{key:e,attrs:{name:e}})})'

# 9e. The Bespok3d Spoolman bar under every AFC lane. Same gate as the header buttons: the rule file
#     draws a button only for an SH_ command this printer answers, so a printer without the Spoolman
#     helper, and a bundle where the rule file never loaded, get the lane exactly as upstream drew
#     it. The two buttons that need a spool open Fluidd's own spool selection dialog.
install_file "AFC lane Spoolman bar" \
  "$PLUGIN_DIR/patches/afc-lane-toolbar.js" \
  "$PLUGIN_DIR/files/fluidd/b3d-afc-lane-toolbar.js"

apply_patch "AFC lane Spoolman bar loaded" "$PLUGIN_DIR/files/fluidd/index.html" \
  '<script src="./b3d-afc-spoolman-header.js"></script>' \
  '<script src="./b3d-afc-spoolman-header.js"></script><script src="./b3d-afc-lane-toolbar.js"></script>'

# shellcheck disable=SC2016 # the backticks are a JavaScript string literal in the bundle, not shell
apply_patch "AFC lane Spoolman bar drawn" "$DASHBOARD_CHUNK" \
  ':e._e()],1)},[],!1,null,`f383496d`,null,null).exports' \
  ':e._e(),window.b3dAfcLaneToolbar?window.b3dAfcLaneToolbar.laneToolbar(t,e):null],1)},[],!1,null,`f383496d`,null,null).exports'

# 9f. Fluidd's own message bar, reached by name. The lane bar says "Spool added" once the printer
#     reports the new spool on the lane, and that message bar is where a Fluidd page says such
#     things. Its bus is a module-local object with no way in from a script tag, so the app hands it
#     to the window as it starts listening. Without this the lane bar just stays quiet.
# shellcheck disable=SC2016 # the backticks are a JavaScript string literal in the bundle, not shell
apply_patch "Flash message bus reachable" "$INDEX_CHUNK" \
  ',z.bus.$on(`flashMessage`,' \
  ',window.b3dFlashBus=z,z.bus.$on(`flashMessage`,'

# 9g. The lane filament dialog offers a weight box, and AFC Lite refuses SET_WEIGHT outright, so
#     typing in it can only ever produce an error. A lane on a Spoolman spool keeps the box, because
#     Spoolman is what owns that number; a lane without one loses it, and the dialog then sends only
#     the colour and the material the user came to set. Upstream's own hasSpoolId getter is the
#     condition, and the divider above the box goes with it so the dialog has no gap where it was.
# shellcheck disable=SC2016 # the backticks are a JavaScript string literal in the bundle, not shell
apply_patch "Weight box only on a Spoolman spool" "$DASHBOARD_CHUNK" \
  't(L,{staticClass:`my-3`}),t(p,{attrs:{title:e.$t(`app.afc.Weight`),"sub-title":e.$t(`app.afc.WeightSubtitle`)}},[t(x,{attrs:{placeholder:`1000`,dense:``,outlined:``,type:`number`,min:0,step:1,"hide-details":``},model:{value:e.weight,callback:function(t){e.weight=e._n(t)},expression:`weight`}})],1),' \
  'e.hasSpoolId?[t(L,{staticClass:`my-3`}),t(p,{attrs:{title:e.$t(`app.afc.Weight`),"sub-title":e.$t(`app.afc.WeightSubtitle`)}},[t(x,{attrs:{placeholder:`1000`,dense:``,outlined:``,type:`number`,min:0,step:1,"hide-details":``},model:{value:e.weight,callback:function(t){e.weight=e._n(t)},expression:`weight`}})],1)]:e._e(),'

#     Upstream will not let Set be pressed until a weight is typed. AFC Lite reports no lane weight,
#     so the box always opens at 0, and it refuses any weight typed in; a lane without a spool has
#     no box at all. Set therefore goes back to not waiting for a weight, as it did before this
#     version, and the dialog still sends SET_WEIGHT only when the weight was changed.
apply_patch "Set button does not wait for a weight" "$DASHBOARD_CHUNK" \
  'get disableSetBtn(){return!this.material||!this.weight||this.weight<0||!this.color' \
  'get disableSetBtn(){return!this.material||this.weight<0||!this.color'

# 9h. The lane's spool picker lists what the browser fetched from Spoolman when the page loaded, so
#     a spool added or changed in Spoolman since is not in it and the only way to see it is to
#     reload the page. Re-reading Spoolman as the picker opens is what keeps the list current.
# shellcheck disable=SC2016 # the backticks are a JavaScript string literal in the bundle, not shell
apply_patch "Spool picker lists what Spoolman has now" "$DASHBOARD_CHUNK" \
  'handleSelectSpool(){this.spoolmanSelection=!0,this.$typedCommit(`spoolman/setDialogState`,' \
  'handleSelectSpool(){this.spoolmanSelection=!0,this.$typedDispatch(`spoolman/init`),this.$typedCommit(`spoolman/setDialogState`,'

# 9i. Every colour of a multi colour spool. Spoolman files a dual, tri colour or gradient spool as a
#     list of colours and leaves its single colour empty, and upstream reads only the single colour,
#     so such a spool was drawn white everywhere. The rule file below paints the spool icons, the
#     Spoolman card's remaining-weight bar and the AFC lane reel in stripes, one per colour, taking
#     whichever of Spoolman and the lane's tag names more colours. On a bundle where the rule file
#     never loaded, an icon or a bar keeps the first colour.
install_file "Spool colours rule" \
  "$PLUGIN_DIR/patches/spool-colours.js" \
  "$PLUGIN_DIR/files/fluidd/b3d-spool-colours.js"

apply_patch "Spool colours rule loaded" "$PLUGIN_DIR/files/fluidd/index.html" \
  '<script src="./b3d-afc-lane-toolbar.js"></script>' \
  '<script src="./b3d-afc-lane-toolbar.js"></script><script src="./b3d-spool-colours.js"></script>'

# shellcheck disable=SC2016 # the backticks are JavaScript string literals in the bundle, not shell
SPOOL_COLOUR_UPSTREAM='getSpoolColor(e){return e?.filament.color_hex??(this.$vuetify.theme.dark?`#fff`:`#000`)}'
# shellcheck disable=SC2016 # the backticks are JavaScript string literals in the bundle, not shell
SPOOL_COLOUR_PATCHED='getSpoolColor(e){return e?.filament.colors?.[0]??(this.$vuetify.theme.dark?`#fff`:`#000`)}'

apply_patch "Spool colour on the dashboard" "$DASHBOARD_CHUNK" \
  "$SPOOL_COLOUR_UPSTREAM" \
  "$SPOOL_COLOUR_PATCHED"

apply_patch "Spool colour in the spool picker" "$INDEX_CHUNK" \
  "$SPOOL_COLOUR_UPSTREAM" \
  "$SPOOL_COLOUR_PATCHED"

# shellcheck disable=SC2016 # $typedState is a Vue property name and the backticks are JavaScript
apply_patch "Tool button spool colours" "$DASHBOARD_CHUNK" \
  't(b,{staticClass:`mr-1 spool-icon`,attrs:{color:e.getSpoolColor(e.getSpoolById(n.spoolId))}},' \
  't(b,{staticClass:`mr-1 spool-icon`,class:window.b3dSpoolColours?.iconClass(e.$typedState.printer.printer,e.getSpoolById(n.spoolId)),attrs:{color:e.getSpoolColor(e.getSpoolById(n.spoolId))}},'

#     The Spoolman card draws the active spool twice, small in its menu and large beside the details,
#     and both icons start with the same text, so this one patch reaches both.
# shellcheck disable=SC2016 # $typedState is a Vue property name and the backticks are JavaScript
apply_patch "Active spool colours" "$DASHBOARD_CHUNK" \
  't(b,{staticClass:`spool-icon`,attrs:{color:e.getSpoolColor(e.activeSpool)' \
  't(b,{staticClass:`spool-icon`,class:window.b3dSpoolColours?.iconClass(e.$typedState.printer.printer,e.activeSpool),attrs:{color:e.getSpoolColor(e.activeSpool)'

# shellcheck disable=SC2016 # $typedState is a Vue property name and the backticks are JavaScript
apply_patch "Tool menu spool colours" "$DASHBOARD_CHUNK" \
  't(b,{staticClass:`spool-icon`,attrs:{color:e.getSpoolColor(e.getSpoolById(n.variables.spool_id))}},' \
  't(b,{staticClass:`spool-icon`,class:window.b3dSpoolColours?.iconClass(e.$typedState.printer.printer,e.getSpoolById(n.variables.spool_id)),attrs:{color:e.getSpoolColor(e.getSpoolById(n.variables.spool_id))}},'

# shellcheck disable=SC2016 # $typedState is a Vue property name and the backticks are JavaScript
apply_patch "Spool picker colours" "$INDEX_CHUNK" \
  't(k,{staticClass:`spool-icon`,attrs:{color:e.getSpoolColor(r),size:`42`}},' \
  't(k,{staticClass:`spool-icon`,class:window.b3dSpoolColours?.iconClass(e.$typedState.printer.printer,r),attrs:{color:e.getSpoolColor(r),size:`42`}},'

#     The Spoolman card's remaining-weight bar is drawn twice, under the header while the card is
#     open on a smaller screen and as all the card shows while it is collapsed, with the same text,
#     so this one patch reaches both. The bar asks for barClass only if the rule file has it: the
#     rule file is not precached, so a browser can still hold the copy from fluidd 0.1.8, which has
#     none.
# shellcheck disable=SC2016 # $typedState is a Vue property name, not shell
apply_patch "Spoolman bar colours" "$DASHBOARD_CHUNK" \
  't(Te,{attrs:{value:e.activeSpool.progress,height:6,color:e.getSpoolColor(e.activeSpool)}})' \
  't(Te,{class:window.b3dSpoolColours?.barClass?.(e.$typedState.printer.printer,e.activeSpool),attrs:{value:e.activeSpool.progress,height:6,color:e.getSpoolColor(e.activeSpool)}})'

# shellcheck disable=SC2016 # the backticks are JavaScript string literals in the bundle, not shell
apply_patch "AFC lane reel colours" "$DASHBOARD_CHUNK" \
  't(`afc-filament-reel`,{staticClass:`filamentSpool`,attrs:{percent:e.spoolPercent,color:e.spoolColor},' \
  't(`afc-filament-reel`,{staticClass:`filamentSpool`,attrs:{percent:e.spoolPercent,color:window.b3dSpoolColours?window.b3dSpoolColours.laneReelFill(e.spoolColor,e.spool,e.lane):e.spoolColor},'

# 9j. A power device while its switch is on its way. Fluidd keeps a wait named after the device
#     until Moonraker answers, and a switch the device has to confirm takes a second or two. This
#     Fluidd marks the Power menu's row as loading, which a list row does not draw, and the top bar's
#     power button shows nothing at all, so a click looked ignored and invited another. Upstream
#     fixed both in fluidd-core/fluidd#2048: the row's icon becomes a turning ring and the top bar's
#     button takes its loading state. The rule file below draws exactly that here. On a bundle where
#     the rule file never loaded, both are upstream's own.
#
#     A vendored Fluidd that already carries the fix is recognised and left alone, and the script
#     says so. One that carries only half of it stops the script: that is a shape nobody has looked
#     at, and it is re-derived by hand.
apply_power_switch_spinner() {
  install_file "Power switch rule" \
    "$PLUGIN_DIR/patches/power-toggle.js" \
    "$PLUGIN_DIR/files/fluidd/b3d-power-toggle.js"

  apply_patch "Power switch rule loaded" "$PLUGIN_DIR/files/fluidd/index.html" \
    '<script src="./b3d-spool-colours.js"></script>' \
    '<script src="./b3d-spool-colours.js"></script><script src="./b3d-power-toggle.js"></script>'

  # shellcheck disable=SC2016 # $waits is a Vue property name and the backticks are JavaScript
  apply_patch "Power menu row while switching" "$INDEX_CHUNK" \
    'attrs:{disabled:n.status===`error`||n.status===`init`||e.printerPrinting&&n.locked_while_printing,loading:e.hasWait(`${e.$waits.onDevicePowerToggle}/${n.device}`)},on:{click:function(t){return e.togglePowerDevice(n)}}},[t(A,[t(N,[e._v(e._s(e.getPowerButtonText(n)))])],1),t(ct,[t(k,[e._v(e._s(e.getPowerIcon(n)))])],1)],1)' \
    'attrs:{disabled:n.status===`error`||n.status===`init`||e.printerPrinting&&n.locked_while_printing,loading:e.hasWait(`${e.$waits.onDevicePowerToggle}/${n.device}`)},on:{click:function(t){return e.togglePowerDevice(n)}}},[t(A,[t(N,[e._v(e._s(e.getPowerButtonText(n)))])],1),t(ct,[window.b3dPowerToggle?.isSwitching(e,n.device)?window.b3dPowerToggle.spinnerIcon(t,e):t(k,[e._v(e._s(e.getPowerIcon(n)))])],1)],1)'

  # shellcheck disable=SC2016 # $powerOn and $powerOff are icon names and the backticks are JavaScript
  apply_patch "Top bar power button while switching" "$INDEX_CHUNK" \
    'attrs:{icon:``,text:``,disabled:e.topNavPowerDeviceDisabled},on:{click:function(t){return e.handlePowerToggle()}}},`app-btn`,r,!1),n),[t(k,[e._v(` `+e._s(e.topNavPowerDeviceOn?`$powerOn`:`$powerOff`)+` `)])],1)' \
    'attrs:{icon:``,text:``,disabled:e.topNavPowerDeviceDisabled,loading:!!window.b3dPowerToggle?.topBarIsSwitching(e)},on:{click:function(t){return e.handlePowerToggle()}}},`app-btn`,r,!1),n),[t(k,[e._v(` `+e._s(e.topNavPowerDeviceOn?`$powerOn`:`$powerOff`)+` `)])],1)'
}

case "$(power_loading_upstream_state "$INDEX_CHUNK")" in
  fixed)
    echo "  Power switch spinner: upstream Fluidd has it (fluidd-core/fluidd#2048), not patched"
    ;;
  absent)
    apply_power_switch_spinner
    ;;
  *)
    echo "ERROR: Power switch spinner: $(basename "$INDEX_CHUNK") carries only part of upstream's fix" >&2
    echo "  Upstream changed this code. Re-derive patch 9j by hand, then update this script." >&2
    exit 1
    ;;
esac

# 10. Fluidd's service worker serves index.html and the Dashboard chunk from its own cache, and only
#     refetches a file when the revision string next to it changes. The chunk is listed with a null
#     revision, which tells the worker its contents can never change; both of those files carry
#     Bespok3d patches, so a browser that already holds this build would go on serving the old ones.
#     Bump the revision strings whenever the patches above change.
apply_patch "Patched page served fresh" "$PLUGIN_DIR/files/fluidd/sw.js" \
  '{"revision":"d559f7a553da21fd94152ad78aa7e92e","url":"index.html"}' \
  '{"revision":"b3d-index-html-8","url":"index.html"}'

apply_patch "Patched tool row served fresh" "$PLUGIN_DIR/files/fluidd/sw.js" \
  "{\"revision\":null,\"url\":\"assets/$(basename "$DASHBOARD_CHUNK")\"}" \
  "{\"revision\":\"b3d-dashboard-11\",\"url\":\"assets/$(basename "$DASHBOARD_CHUNK")\"}"

# The index chunk carries patches 2, 3, 6, 7, 9b, 9f, 9i and 9j and is precached the same way, so it
# needs the same revision string or a browser that already holds this build keeps serving the
# unpatched one.
apply_patch "Patched app chunk served fresh" "$PLUGIN_DIR/files/fluidd/sw.js" \
  "{\"revision\":null,\"url\":\"assets/$(basename "$INDEX_CHUNK")\"}" \
  "{\"revision\":\"b3d-index-chunk-7\",\"url\":\"assets/$(basename "$INDEX_CHUNK")\"}"

echo "Done. All Bespok3d patches are present."
