// SPDX-FileCopyrightText: Copyright (C) 2026 unlucio and the Bespok3d contributors
// SPDX-License-Identifier: GPL-3.0-only
// Bespok3d's Fluidd ui-plugin against stand-ins for Fluidd's tool card. Vue cannot mount in node,
// so each stand-in carries what the ui-plugin reads: its options and its extend, merged the way
// Vue 2.7 merges them. The ui-plugin is loaded the way the daemon places it, with the setting
// written in.

import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

const TEMPLATE = readFileSync(new URL('../files/ui-modules/fluidd.mjs.tmpl', import.meta.url), 'utf8')
const SETTING_PLACEHOLDER = '$FLUIDD_HIDE_VIRTUAL_TOOLS'
const PLACEHOLDER = /\$([A-Z][A-Z0-9_]*)/g

const FOUR_LANES = { extruder: {}, extruder1: {}, extruder2: {}, extruder3: {}, heater_bed: {} }
const U1_TOOLS = Array.from({ length: 32 }, (unused, toolNumber) => ({ name: `T${toolNumber}` }))

async function uiPluginWithSetting (hideUnusedTools) {
  const placed = TEMPLATE.replace(SETTING_PLACEHOLDER, hideUnusedTools)
  const loaded = await import(`data:text/javascript,${encodeURIComponent(placed)}`)
  return loaded.default
}

function fakeComponent (options) {
  function FakeComponent () {}
  FakeComponent.options = options
  FakeComponent.extend = extension => fakeComponent({
    ...options,
    ...extension,
    computed: { ...options.computed, ...extension.computed },
    components: Object.assign(Object.create(options.components ?? null), extension.components)
  })
  return FakeComponent
}

function fakeApi (printer) {
  const patches = []
  return {
    patches,
    printer,
    vue: { extend: options => fakeComponent(options) },
    patchTile: (sharedName, patcher) => patches.push({ sharedName, patcher })
  }
}

function fluiddToolCard (tools) {
  const toolRow = fakeComponent({ name: 'ToolChangeCommands', computed: { toolChangeCommands: { get: () => tools } } })
  const extruderSelection = fakeComponent({ name: 'ExtruderSelection' })
  const toolhead = fakeComponent({ name: 'Toolhead', components: { ToolChangeCommands: toolRow, ExtruderSelection: extruderSelection } })
  return fakeComponent({ name: 'ToolheadCard', components: { Toolhead: toolhead } })
}

async function patchedToolCard (printer, ownCard) {
  const api = fakeApi(printer)
  ;(await uiPluginWithSetting('on')).onMount(api)
  return api.patches[0].patcher(ownCard)
}

function toolRowOf (toolCard) {
  return toolCard.options.components.Toolhead.options.components.ToolChangeCommands
}

function toolNamesShownBy (toolRow) {
  const instance = { $options: toolRow.options }
  return toolRow.options.computed.toolChangeCommands.call(instance).map(tool => tool.name)
}

test('the setting off leaves the tool card as Fluidd draws it', async () => {
  const api = fakeApi(FOUR_LANES)
  ;(await uiPluginWithSetting('off')).onMount(api)
  assert.deepEqual(api.patches, [])
})

test('the setting on patches the tool card', async () => {
  const api = fakeApi(FOUR_LANES)
  ;(await uiPluginWithSetting('on')).onMount(api)
  assert.deepEqual(api.patches.map(patch => patch.sharedName), ['extruder'])
})

test('a printer with four lanes keeps the tool buttons T0 to T3', async () => {
  const toolCard = await patchedToolCard(FOUR_LANES, fluiddToolCard(U1_TOOLS))
  assert.deepEqual(toolNamesShownBy(toolRowOf(toolCard)), ['T0', 'T1', 'T2', 'T3'])
})

test('a printer that reports no extruder keeps every tool button', async () => {
  const toolCard = await patchedToolCard({ heater_bed: {} }, fluiddToolCard(U1_TOOLS))
  assert.equal(toolNamesShownBy(toolRowOf(toolCard)).length, 32)
})

test('the tool buttons follow the lanes the printer reports at the time', async () => {
  const printer = { extruder: {} }
  const toolCard = await patchedToolCard(printer, fluiddToolCard(U1_TOOLS))
  printer.extruder1 = {}
  assert.deepEqual(toolNamesShownBy(toolRowOf(toolCard)), ['T0', 'T1'])
})

test('the toolhead still draws its other parts', async () => {
  const ownCard = fluiddToolCard(U1_TOOLS)
  const toolCard = await patchedToolCard(FOUR_LANES, ownCard)
  const ownToolhead = ownCard.options.components.Toolhead
  const keptToolhead = toolCard.options.components.Toolhead
  assert.equal(keptToolhead.options.components.ExtruderSelection, ownToolhead.options.components.ExtruderSelection)
})

test('a tool card Fluidd passes as options is patched too', async () => {
  const toolCard = await patchedToolCard(FOUR_LANES, fluiddToolCard(U1_TOOLS).options)
  assert.deepEqual(toolNamesShownBy(toolRowOf(toolCard)), ['T0', 'T1', 'T2', 'T3'])
})

test('a Fluidd whose toolhead no longer draws the tool row fails the patch', async () => {
  const toolhead = fakeComponent({ name: 'Toolhead', components: {} })
  const ownCard = fakeComponent({ name: 'ToolheadCard', components: { Toolhead: toolhead } })
  await assert.rejects(patchedToolCard(FOUR_LANES, ownCard), /no longer draws ToolChangeCommands/)
})

test('a Fluidd whose tool row no longer computes its tools fails the patch', async () => {
  const toolRow = fakeComponent({ name: 'ToolChangeCommands', computed: {} })
  const toolhead = fakeComponent({ name: 'Toolhead', components: { ToolChangeCommands: toolRow } })
  const ownCard = fakeComponent({ name: 'ToolheadCard', components: { Toolhead: toolhead } })
  await assert.rejects(patchedToolCard(FOUR_LANES, ownCard), /no longer computes toolChangeCommands/)
})

test('the setting is the only value the daemon writes into the ui-plugin', () => {
  const placeholders = [...TEMPLATE.matchAll(PLACEHOLDER)].map(match => match[0])
  assert.deepEqual(placeholders, [SETTING_PLACEHOLDER])
})

test('the ui-plugin names the oldest Switchboard it runs on', async () => {
  assert.equal((await uiPluginWithSetting('off')).minSwitchboardVersion, '0.1.0-pre.6')
})
