# SPDX-FileCopyrightText: Copyright (C) 2026 unlucio and the Bespok3d contributors
# SPDX-License-Identifier: GPL-3.0-only
# The build stamp: what scripts/build-ui.sh writes next to the built UI, and what the gate expects to
# find there. It holds the pins the UI was built from and a hash of the built files, so a pin moved
# without a rebuild, or a built file edited by hand, fails the gate. Sourced, never run.
#
# shellcheck shell=bash

BUILD_STAMP_NAME=.switchboard-build

# Paths are hashed relative to the UI dir, so the same files give the same hash in any checkout.
# Finder's .DS_Store is never committed, so a Mac checkout would otherwise never match the stamp.
built_files_hash() {
    local ui_dir="$1"
    (
        cd "$ui_dir" || exit 1
        find . -type f ! -name "$BUILD_STAMP_NAME" ! -name .DS_Store -print0 | LC_ALL=C sort -z |
            xargs -0 shasum -a 256 | shasum -a 256 | cut -d ' ' -f 1
    )
}

# Args: <VERSION file> <UI dir>
expected_build_stamp() {
    local version_file="$1" ui_dir="$2" files_hash
    files_hash="$(built_files_hash "$ui_dir")" || return 1
    cat "$version_file"
    echo "BUILT_FILES_SHA256=$files_hash"
}
