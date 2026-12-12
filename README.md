# fluidd-plugin

[![licence](https://img.shields.io/badge/licence-GPL--3.0-blue)](LICENSE)
[![release](https://img.shields.io/github/v/release/Bespok3d/fluidd-plugin)](https://github.com/Bespok3d/fluidd-plugin/releases)
![printer](https://img.shields.io/badge/printer-Snapmaker%20U1-informational)
![stock firmware](https://img.shields.io/badge/stock%20firmware-no%20flashing-brightgreen)

[Website](https://bespok3d.app/) · [Docs](https://bespok3d.app/docs/) · [Release announcements](https://bespok3d.app/docs/releases/)

Modern Fluidd v1.38.1: replaces the stock SM build.

A Bespok3d plugin repo: it ships two plugins and publishes an index atom for each into `Bespok3d/main-index/atoms/`.

| Plugin | What it is |
| --- | --- |
| `fluidd` | Fluidd, built with switchboard so ui-plugins can extend it |
| `filaman-ui` | A FilaMan card for Fluidd and Mainsail, as a switchboard ui-plugin |

## Layout

```text
fluidd-plugin/
  fluidd/                  # the plugin; its dir name is the manifest .name
    manifest.json
    VERSION             # the Fluidd release and the switchboard release it is built with
    files/              # payload the daemon places on the printer (the built Fluidd, committed)
    doc/README.md       # rendered in-app; not deployed
  filaman-ui/              # the FilaMan card ui-plugin
    manifest.json
    files/ui-modules/   # the ui-plugin the daemon places for switchboard to load
    tests/
  scripts/build-ui.sh   # rebuilds files/fluidd from the pins in VERSION, with its build stamp
  .github/workflows/release.yml
  dist/                 # build output (gitignored)
```

The plugin declares WHAT (destination classes + restart hooks), never paths or raw commands; the
printer-side adapter realizes it.

## Rebuilding Fluidd

`fluidd/files/fluidd` is switchboard's build of the Fluidd release pinned in `fluidd/VERSION`. To move a
pin, change `VERSION`, run `scripts/build-ui.sh` and commit the result. The build uses a local
switchboard checkout (https://github.com/Bespok3d/switchboard), at `../../switchboard`
from this repo's root or at `SWITCHBOARD_DIR`, and never downloads it. The checkout must sit on the
commit `VERSION` pins, tagged with the pinned version, with no local change in the files the build
reads. The build replaces `dist/fluidd` in that checkout. It needs git, Node.js and corepack. The gate
checks `files/fluidd/.switchboard-build` against `VERSION` and the built files, so a pin moved without a
rebuild, or a built file edited by hand, fails it.

## Build locally

Needs Node.js 20+. Builds run through the shared `@bespok3d/builder` tool:

```sh
npm install -g @bespok3d/builder
b3-builder build --source ./fluidd --atom-repo Bespok3d/fluidd-plugin
# -> dist/fluidd-<ver>.b3 + dist/fluidd.atom.json
b3-builder build --source ./filaman-ui --atom-repo Bespok3d/fluidd-plugin
# -> dist/filaman-ui-<ver>.b3 + dist/filaman-ui.atom.json
```

Writing a plugin of your own? Start at the plugin documentation:
[Bespok3d/b3-builder/doc](https://github.com/Bespok3d/b3-builder/tree/main/doc).

## Releasing

Bump the plugin's `manifest.json` `version` and push the tag `plugin-<name>-v<version>` naming that plugin
and that exact number. A push to `main` publishes nothing, and the run is refused if the tag and the
manifest disagree. CI runs the `Bespok3d/b3-builder` Action, which packs the `.b3` and cuts a
release; the `register-atoms` action from `Bespok3d/main-index` then registers the atom. This repo
contributes atoms only and publishes no list of its own. Secrets: `MAIN_INDEX_TOKEN` (contents:write on main-index) and
`REGISTRY_SIGNING_KEY` (the org registry key the `b3-builder` Action signs each `.b3` and atom
with).

## Maintainership

These plugins are published and maintained by the Bespok3d org, and several of them repackage or
build on upstream source material. If you own the source material a plugin is based on and would
rather manage it yourself, you are welcome to contact the org to claim it back. The one condition is
that it stays actively maintained: a claimed plugin left to rot will be reclaimed so users are never
stranded on an abandoned package.

## Licence

Copyright (C) 2026 unlucio and the Bespok3d contributors

This repo ships code from other projects offered under version 3 of the GNU General Public License,
with no option to use a later version, so version 3 of that licence covers every file in this repo.

This program is free software: you can redistribute it and/or modify it under the terms of version 3
of the GNU General Public License as published by the Free Software Foundation.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without
even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General
Public License for more details.

You should have received a copy of the GNU General Public License along with this program. If not,
see <https://www.gnu.org/licenses/>. The full text is in [LICENSE](LICENSE).

Bespok3d's own code elsewhere is AGPL-3.0-or-later. One licence covering this whole repo is a clarity
choice, so that nobody has to work out which file carries which terms. Version 3 of the GPL and
version 3 of the AGPL may be combined in a single work, and section 13 of each licence says so; what
cannot happen is code offered under version 3 of the GPL alone being re-offered under the AGPL.

Bespok3d is a project of the Bespok3d Organisation, which is not a legal entity. Copyright is held by
the individual authors named above.

## Questions and help

Talk about Bespok3d on the [Bespok3d Discord](https://discord.gg/ErHMzNCHrE).
Botspok3d is there: it knows all the docs, answers questions, helps sort issues and reports bugs.
