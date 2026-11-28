#!/bin/sh
# Whether the vendored Fluidd already shows a power device switching, as fluidd-core/fluidd#2048
# made it do (expected in Fluidd 1.38.2). Sourced by patch-fluidd.sh, which applies patch 9j only
# to a Fluidd that does not.
#
# The fix leaves two marks in the app chunk whose names survive minification: the class AppIcon
# draws its loading ring with, and the top bar's getter for its loading state. Both together mean
# upstream has the fix; one without the other means the code changed shape in a way nobody has
# looked at yet, and that is never guessed past.
#
# Usage: power_loading_upstream_state <app chunk>   prints fixed, absent or partial

POWER_LOADING_ROW_MARK='app-icon--loading'
POWER_LOADING_TOP_BAR_MARK='topNavPowerDeviceLoading'

power_loading_upstream_state() {
  app_chunk="$1"
  marks_found=0
  if grep -qF "$POWER_LOADING_ROW_MARK" "$app_chunk"; then
    marks_found=$((marks_found + 1))
  fi
  if grep -qF "$POWER_LOADING_TOP_BAR_MARK" "$app_chunk"; then
    marks_found=$((marks_found + 1))
  fi
  case "$marks_found" in
    2) echo fixed ;;
    0) echo absent ;;
    *) echo partial ;;
  esac
}
