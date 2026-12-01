#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (C) 2026 unlucio and the Bespok3d contributors
# SPDX-License-Identifier: GPL-3.0-only
# Build the Fluidd this plugin ships: the local switchboard checkout's build of the pinned Fluidd
# release, at the switchboard commit pinned in fluidd/VERSION, put in fluidd/files/fluidd with its
# build stamp. The result is committed, so packing the plugin never needs a build. Switchboard's
# build replaces dist/fluidd in that checkout.
#
#   scripts/build-ui.sh
#   SWITCHBOARD_DIR=/path/to/switchboard scripts/build-ui.sh
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
. "$REPO_ROOT/scripts/build-stamp.sh"

UI=fluidd
VERSION_FILE="$REPO_ROOT/fluidd/VERSION"
UI_DIR="$REPO_ROOT/fluidd/files/fluidd"
# The workspace keeps switchboard next to plugins/.
SWITCHBOARD_DIR="${SWITCHBOARD_DIR:-$REPO_ROOT/../../switchboard}"
# shellcheck source=/dev/null
. "$VERSION_FILE"

# Files the switchboard build reads: a local change, even an ignored file, would ship unpinned code.
# Finder's .DS_Store is never packed.
SWITCHBOARD_BUILD_INPUTS=(core CHANGELOG.md package.json UPSTREAM fluidd scripts)

# Switchboard's build packs its working tree, so only the pinned commit, tagged with the pinned
# version, with no local change, gives the build VERSION names.
check_switchboard_checkout() {
    local checkout_commit tagged_commit
    if [ ! -x "$SWITCHBOARD_DIR/scripts/build.sh" ]; then
        echo "No switchboard checkout at $SWITCHBOARD_DIR: set SWITCHBOARD_DIR." >&2
        return 1
    fi
    checkout_commit="$(git -C "$SWITCHBOARD_DIR" rev-parse HEAD)"
    if [ "$checkout_commit" != "$SWITCHBOARD_SHA" ]; then
        echo "switchboard is at $checkout_commit, VERSION pins $SWITCHBOARD_SHA (v$SWITCHBOARD_VERSION)." >&2
        return 1
    fi
    if ! tagged_commit="$(git -C "$SWITCHBOARD_DIR" rev-parse --verify --quiet "v$SWITCHBOARD_VERSION^{commit}")"; then
        echo "switchboard has no tag v$SWITCHBOARD_VERSION: run git fetch --tags there." >&2
        return 1
    fi
    if [ "$tagged_commit" != "$SWITCHBOARD_SHA" ]; then
        echo "switchboard tag v$SWITCHBOARD_VERSION is not the pinned $SWITCHBOARD_SHA." >&2
        return 1
    fi
    if [ -n "$(git -C "$SWITCHBOARD_DIR" status --porcelain --untracked-files=all --ignored \
        --ignore-submodules=all -- "${SWITCHBOARD_BUILD_INPUTS[@]}" ':(exclude,glob)**/.DS_Store')" ]; then
        echo "switchboard at $SWITCHBOARD_DIR has local changes: commit or stash them first." >&2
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

check_switchboard_checkout
check_fluidd_release
"$SWITCHBOARD_DIR/scripts/build.sh" "$UI"
rm -rf "${UI_DIR:?}"
cp -R "$SWITCHBOARD_DIR/dist/$UI" "$UI_DIR"
expected_build_stamp "$VERSION_FILE" "$UI_DIR" > "$UI_DIR/$BUILD_STAMP_NAME"
echo "Built ${UI_DIR#"$REPO_ROOT"/}"
