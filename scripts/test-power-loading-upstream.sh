#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (C) 2026 unlucio and the Bespok3d contributors
# SPDX-License-Identifier: GPL-3.0-only
# Upstream Fluidd took the power switch spinner (fluidd-core/fluidd#2048). Once the vendored Fluidd
# carries it, patch 9j must step aside and say so, instead of failing on text that is gone or
# drawing a second spinner; and a Fluidd carrying only half of the fix must stop the script. This
# turns a copy of the plugin's own bundle into each of those Fluidds, using the shapes upstream's
# build gives the fix, and runs patch-fluidd.sh on it.
set -uo pipefail

PLUGIN_DIR="${1:?usage: test-power-loading-upstream.sh <plugin-dir>}"

# What patch 9j leaves in this plugin's bundle, and what upstream's own build of the fix has in
# their place (Fluidd develop with #2048, built 2026-11-28).
# shellcheck disable=SC2016 # the backticks and dollars are JavaScript in the bundle, not shell
OUR_ROW_ICON='window.b3dPowerToggle?.isSwitching(e,n.device)?window.b3dPowerToggle.spinnerIcon(t,e):t(k,[e._v(e._s(e.getPowerIcon(n)))])'
# shellcheck disable=SC2016 # as above
UPSTREAM_ROW_ICON='t(Vb,{attrs:{loading:e.hasWait(`${e.$waits.onDevicePowerToggle}/${n.device}`)}},[e._v(` `+e._s(e.getPowerIcon(n))+` `)])'
OUR_TOP_BAR_LOADING='loading:!!window.b3dPowerToggle?.topBarIsSwitching(e)'
UPSTREAM_TOP_BAR_LOADING='loading:e.topNavPowerDeviceLoading'
# shellcheck disable=SC2016 # as above
UPSTREAM_APP_ICON='e.loading?t(`span`,{staticClass:`v-icon app-icon app-icon--loading`})'

failures=0
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

fail() {
    echo "  FAIL: $1" >&2
    failures=$((failures + 1))
}

replace_in() {
    FROM_TEXT="$2" TO_TEXT="$3" perl -0777 -i -pe 's/\Q$ENV{FROM_TEXT}\E/$ENV{TO_TEXT}/g' "$1"
}

# A copy of the plugin as it would be after re-vendoring a Fluidd that has the fix: no rule file,
# no script tag for it, and upstream's shapes where patch 9j's would be.
vendor_fixed_fluidd() {
    copy="$scratch/$1"
    cp -R "$PLUGIN_DIR" "$copy"
    app_chunk="$(echo "$copy"/files/fluidd/assets/index-*.js)"
    mv "$copy/files/fluidd/b3d-power-toggle.js" "$scratch/$1-rule-file.js"
    replace_in "$copy/files/fluidd/index.html" '<script src="./b3d-power-toggle.js"></script>' ''
    replace_in "$app_chunk" "$OUR_ROW_ICON" "$UPSTREAM_ROW_ICON"
    replace_in "$app_chunk" "$OUR_TOP_BAR_LOADING" "$UPSTREAM_TOP_BAR_LOADING"
    echo "$UPSTREAM_APP_ICON" >> "$app_chunk"
    echo "$copy"
}

check_fixed_fluidd_is_left_alone() {
    copy="$(vendor_fixed_fluidd fixed)"
    for mode in --verify ""; do
        output="$(sh "$copy/scripts/patch-fluidd.sh" ${mode:+"$mode"} 2>&1)" \
            || fail "patch-fluidd.sh ${mode:-(apply)} refuses a Fluidd that already has the fix: $output"
        echo "$output" | grep -qF 'upstream Fluidd has it' \
            || fail "patch-fluidd.sh ${mode:-(apply)} does not say it left the spinner to upstream"
    done
    [ ! -e "$copy/files/fluidd/b3d-power-toggle.js" ] \
        || fail "the rule file is installed into a Fluidd that already has the fix"
    ! grep -qF 'b3dPowerToggle' "$copy/files/fluidd/index.html" "$copy"/files/fluidd/assets/index-*.js \
        || fail "a Fluidd that already has the fix is patched with a second spinner"
}

check_half_fixed_fluidd_stops_the_script() {
    copy="$(vendor_fixed_fluidd half)"
    replace_in "$(echo "$copy"/files/fluidd/assets/index-*.js)" 'app-icon--loading' 'app-icon--waiting'
    if output="$(sh "$copy/scripts/patch-fluidd.sh" 2>&1)"; then
        fail "patch-fluidd.sh carries on over a Fluidd with only half of the fix"
    fi
    echo "$output" | grep -qF 'only part of upstream' \
        || fail "patch-fluidd.sh does not say why it stopped on half of the fix"
}

check_this_fluidd_still_needs_the_patch() {
    # shellcheck source=/dev/null # read from the plugin dir under test, which is only known at run time
    . "$PLUGIN_DIR/scripts/power-loading-upstream.sh"
    state="$(power_loading_upstream_state "$(echo "$PLUGIN_DIR"/files/fluidd/assets/index-*.js)")"
    [ "$state" = absent ] || fail "the vendored Fluidd reads as '$state', but it predates the fix"
}

check_fixed_fluidd_is_left_alone
check_half_fixed_fluidd_stops_the_script
check_this_fluidd_still_needs_the_patch

exit $((failures == 0 ? 0 : 1))
