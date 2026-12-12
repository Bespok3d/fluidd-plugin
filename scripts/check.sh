#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (C) 2026 unlucio and the Bespok3d contributors
# SPDX-License-Identifier: GPL-3.0-only
# This plugin's own gate: it must pass from this repo's root, with no sibling repo cloned
# (the shared tooling comes from npm). This repo ships config, assets, shell and its own ui-plugins, so its gate is the
# shared detectors plus the ui-plugins' node tests.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# The shared gate helpers and the detectors that enforce a workspace-wide rule come from the
# @bespok3d/tooling dev dependency pinned in package.json. This is the only line that knows where they are.
B3D_TOOLING="${B3D_TOOLING:-$(cd "$REPO_ROOT" && npx --no-install b3d-tooling-path 2> /dev/null)}"
if [ ! -f "$B3D_TOOLING/gate-lib.sh" ]; then
    echo "The shared gate helpers are missing: @bespok3d/tooling is not installed." >&2
    echo "Run this once from the repo root, then try again:" >&2
    echo "  npm ci" >&2
    echo "See CONTRIBUTING.md for the full environment setup." >&2
    exit 1
fi

# shellcheck source=/dev/null
. "$B3D_TOOLING/gate-lib.sh"

cd "$REPO_ROOT" || exit 1

echo ""
echo "fluidd-plugin gate"

release_trigger_check "$REPO_ROOT"
manifest_origin_check "$REPO_ROOT"
workflow_pinning_check "$REPO_ROOT"
em_dash_check "$REPO_ROOT"
shellcheck_repo "$REPO_ROOT"
# The committed Fluidd is switchboard's build of the pins in fluidd/VERSION, untouched since.
run_check "Fluidd matches its build stamp" \
    bash "$REPO_ROOT/scripts/check-build-stamp.sh"

run_check "Bespok3d ui-plugin" node --test "$REPO_ROOT/fluidd/tests/ui-module.test.mjs"
run_check "permission list" node --test "$REPO_ROOT/fluidd/tests/permissions.test.mjs"
run_check "FilaMan ui-plugin" node --test "$REPO_ROOT/filaman-ui/tests/ui-module.test.mjs"

gate_summary || exit 1
