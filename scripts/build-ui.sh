#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (C) 2026 unlucio and the Bespok3d contributors
# SPDX-License-Identifier: GPL-3.0-only
# Build the Fluidd this plugin ships: switchboard's build of the pinned Fluidd release, from the
# switchboard release pinned in fluidd/VERSION, put in fluidd/files/fluidd with its build stamp.
# The result is committed, so packing the plugin never needs a build.
#
#   scripts/build-ui.sh
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
. "$REPO_ROOT/scripts/build-stamp.sh"

UI=fluidd
VERSION_FILE="$REPO_ROOT/fluidd/VERSION"
UI_DIR="$REPO_ROOT/fluidd/files/fluidd"
# shellcheck source=/dev/null
. "$VERSION_FILE"

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/fluidd-build-ui.XXXXXX")"
trap 'rm -rf "${WORK_DIR:?}"' EXIT
SWITCHBOARD_DIR="$WORK_DIR/switchboard"

# A tag can be moved, so the clone is refused unless it is the commit VERSION pins.
clone_switchboard() {
    local cloned_commit
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "v$SWITCHBOARD_VERSION" \
        "$SWITCHBOARD_REPO" "$SWITCHBOARD_DIR" || return 1
    cloned_commit="$(git -C "$SWITCHBOARD_DIR" rev-parse HEAD)"
    if [ "$cloned_commit" != "$SWITCHBOARD_SHA" ]; then
        echo "switchboard v$SWITCHBOARD_VERSION is now $cloned_commit, not the pinned $SWITCHBOARD_SHA." >&2
        return 1
    fi
}

# Switchboard builds the Fluidd release its own UPSTREAM file names; it has to be the one VERSION says
# this plugin ships.
check_fluidd_release() {
    local switchboard_release
    switchboard_release="$(awk -v ui="$UI" '$1 == ui { print $3; exit }' "$SWITCHBOARD_DIR/UPSTREAM")"
    if [ "$switchboard_release" != "$FLUIDD_VERSION" ]; then
        echo "switchboard v$SWITCHBOARD_VERSION builds Fluidd $switchboard_release, VERSION pins $FLUIDD_VERSION." >&2
        return 1
    fi
}

echo "Cloning switchboard v$SWITCHBOARD_VERSION"
clone_switchboard
check_fluidd_release
"$SWITCHBOARD_DIR/scripts/build.sh" "$UI"
rm -rf "${UI_DIR:?}"
cp -R "$SWITCHBOARD_DIR/dist/$UI" "$UI_DIR"
expected_build_stamp "$VERSION_FILE" "$UI_DIR" > "$UI_DIR/$BUILD_STAMP_NAME"
echo "Built ${UI_DIR#"$REPO_ROOT"/}"
