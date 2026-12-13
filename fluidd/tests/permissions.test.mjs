// SPDX-FileCopyrightText: Copyright (C) 2026 unlucio and the Bespok3d contributors
// SPDX-License-Identifier: GPL-3.0-only
// The printer refuses a plugin whose permission list leaves out something its install does.

import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

const MANIFEST = JSON.parse(readFileSync(new URL('../manifest.json', import.meta.url), 'utf8'))
const WEB_INTERFACE_LINK = '/home/$RUNTIME_USER/fluidd'
const NEEDED_PERMISSIONS = ['ui-module', 'web-asset']

test('the web interface link in the printer user\'s home is on the permission list', () => {
  assert.ok(MANIFEST.install.symlinks.some(link => link.to === WEB_INTERFACE_LINK))
  assert.ok(MANIFEST.permissions.includes('web-asset'))
})

test('the permission list holds only what the plugin does', () => {
  assert.deepEqual(MANIFEST.permissions, NEEDED_PERMISSIONS)
})
