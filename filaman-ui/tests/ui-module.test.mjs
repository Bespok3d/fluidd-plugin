// SPDX-FileCopyrightText: Copyright (C) 2026 unlucio and the Bespok3d contributors
// SPDX-License-Identifier: GPL-3.0-only
// The FilaMan ui-plugin against a stand-in printer. Vue cannot mount in node, so the card is run
// the way Vue runs it: its data on a plain object, its hooks called on it, and its render handed an
// element maker that keeps what it was asked to draw.

import { test, mock } from 'node:test'
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const UI_PLUGIN_URL = new URL('../files/ui-modules/filaman-ui.mjs', import.meta.url)
const { default: uiPlugin } = await import(UI_PLUGIN_URL)

const POLL_INTERVAL_MS = 5000

const PLA_SPOOL = {
  remaining_weight_g: 750.4,
  empty_spool_weight_g: 250,
  filament: { designation: 'PLA Basic Red', initial_total_weight_g: 1250, colors: [{ color: { hex_code: 'ff0000' } }] }
}

function moonrakerReply (result, status = 200) {
  return { ok: status < 400, status, json: async () => ({ result }) }
}

function proxyReply (spool) {
  return moonrakerReply({ response: spool, response_headers: {}, error: null })
}

// The switchboard api on a stand-in printer: each route answers a Moonraker path, and every request
// is kept so a test can see what was asked.
function fakeApi (routes) {
  const tiles = []
  const notices = []
  const requests = []
  return {
    tiles,
    notices,
    requests,
    addTile: tile => tiles.push(tile),
    notify: message => notices.push(message),
    moonrakerFetch: async function answerRoute (path, request = {}) {
      requests.push({ path, request })
      const route = routes[path.split('?')[0]]
      if (!route) return moonrakerReply(null, 404)
      return route(request)
    }
  }
}

function element (tag, data, children) {
  const childList = typeof data === 'string' || Array.isArray(data) ? data : children
  return { tag, data: typeof data === 'object' && !Array.isArray(data) ? data : {}, children: childList ?? [] }
}

function textOf (node) {
  if (typeof node === 'string') return node
  return [node.children].flat().map(textOf).filter(Boolean).join(' ')
}

function findButton (node, label) {
  if (typeof node === 'string') return undefined
  if (node.tag === 'button' && textOf(node).includes(label)) return node
  return [node.children].flat().map(child => findButton(child, label)).find(Boolean)
}

async function settle () {
  await new Promise(resolve => setImmediate(resolve))
  await new Promise(resolve => setImmediate(resolve))
}

async function cardOnPrinter (routes) {
  const api = fakeApi({ 'server/info': () => moonrakerReply({ components: ['filaman'] }), ...routes })
  await uiPlugin.onMount(api)
  const component = api.tiles[0].component
  const card = { ...component.data(), $options: component, $vuetify: { theme: { dark: true } } }
  component.created.call(card)
  await settle()
  return { api, card, requests: api.requests, drawn: () => component.render.call(card, element) }
}

function statusWith (extruderSpools) {
  return () => moonrakerReply({ extruder_spools: extruderSpools })
}

test.beforeEach(() => mock.timers.enable({ apis: ['setInterval'] }))
test.afterEach(() => mock.reset())

test('a printer without FilaMan gets no card and is asked nothing more', async () => {
  const api = fakeApi({ 'server/info': () => moonrakerReply({ components: ['spoolman', 'machine'] }) })
  await uiPlugin.onMount(api)
  assert.deepEqual(api.tiles, [])
  assert.deepEqual(api.requests.map(request => request.path), ['server/info'])
})

test('a printer that lists no components gets no card and no error', async () => {
  const api = fakeApi({ 'server/info': () => moonrakerReply({}) })
  await uiPlugin.onMount(api)
  assert.deepEqual(api.tiles, [])
})

test('a printer with FilaMan gets the FilaMan card', async () => {
  const api = fakeApi({ 'server/info': () => moonrakerReply({ components: ['filaman'] }) })
  await uiPlugin.onMount(api)
  assert.deepEqual(api.tiles.map(tile => [tile.name, tile.title]), [['filaman', 'FilaMan']])
})

test('the ui-plugin never looks for Moonraker from its own file address, which a ui-plugin run from its text does not have', async () => {
  const uiPluginSource = await readFile(UI_PLUGIN_URL, 'utf8')
  assert.doesNotMatch(uiPluginSource, /import\.meta|location\.|baseURI|\bfetch\(/)
})

test('a printer that refuses to tell its components fails the ui-plugin with the answer it gave', async () => {
  await assert.rejects(uiPlugin.onMount(fakeApi({ 'server/info': () => moonrakerReply(null, 401) })), /answered 401 to server\/info/)
})

test('each extruder shows its spool name, colour and filament left', async () => {
  const { card, drawn } = await cardOnPrinter({
    'server/filaman/status': statusWith({ extruder: 7, extruder1: null }),
    'server/filaman/proxy': () => proxyReply(PLA_SPOOL)
  })
  await settle()
  const text = textOf(drawn())
  assert.match(text, /extruder PLA Basic Red/)
  assert.match(text, /750 g \/ 1000 g/)
  assert.match(text, /extruder1 No spool/)
  assert.equal(card.spoolDetails[7].colorHex, '#ff0000')
})

test('the spool is looked up through FilaMan\'s proxy', async () => {
  const { requests } = await cardOnPrinter({
    'server/filaman/status': statusWith({ extruder: 7 }),
    'server/filaman/proxy': () => proxyReply(PLA_SPOOL)
  })
  const lookup = requests.find(request => request.path === 'server/filaman/proxy')
  assert.deepEqual(JSON.parse(lookup.request.body), { request_method: 'GET', path: '/api/v1/spools/7', use_v2_response: true })
})

test('a spool with no total weight falls back to the filament weight FilaMan keeps', async () => {
  const bareSpool = { remaining_weight_g: 100, filament: { raw_material_weight_g: 500 } }
  const { drawn } = await cardOnPrinter({
    'server/filaman/status': statusWith({ extruder: 3 }),
    'server/filaman/proxy': () => proxyReply(bareSpool)
  })
  await settle()
  assert.match(textOf(drawn()), /100 g \/ 500 g/)
})

test('a spool FilaMan cannot look up shows its number, and the next poll asks again', async (context) => {
  context.mock.method(console, 'warn', () => {})
  const proxyAnswers = [moonrakerReply({ response: null, error: { status_code: 502, message: 'down' } }), proxyReply(PLA_SPOOL)]
  const { drawn } = await cardOnPrinter({
    'server/filaman/status': statusWith({ extruder: 7 }),
    'server/filaman/proxy': () => proxyAnswers.shift()
  })
  await settle()
  assert.match(textOf(drawn()), /extruder #7/)
  mock.timers.tick(POLL_INTERVAL_MS)
  await settle()
  await settle()
  assert.match(textOf(drawn()), /extruder PLA Basic Red/)
})

test('the filament left follows the print: each poll reads the spool again', async () => {
  const usedSpool = { ...PLA_SPOOL, remaining_weight_g: 600 }
  const proxyAnswers = [proxyReply(PLA_SPOOL), proxyReply(usedSpool)]
  const { drawn } = await cardOnPrinter({
    'server/filaman/status': statusWith({ extruder: 7 }),
    'server/filaman/proxy': () => proxyAnswers.shift()
  })
  await settle()
  assert.match(textOf(drawn()), /750 g \/ 1000 g/)
  mock.timers.tick(POLL_INTERVAL_MS)
  await settle()
  await settle()
  assert.match(textOf(drawn()), /600 g \/ 1000 g/)
})

test('a spool lookup still waiting for FilaMan is not sent again by the next poll', async () => {
  const proxyCalls = []
  await cardOnPrinter({
    'server/filaman/status': statusWith({ extruder: 7 }),
    'server/filaman/proxy': function neverAnswer () {
      proxyCalls.push('lookup')
      return new Promise(function waitForever () {})
    }
  })
  await settle()
  mock.timers.tick(POLL_INTERVAL_MS)
  await settle()
  await settle()
  assert.deepEqual(proxyCalls, ['lookup'])
})

test('a spool lookup that keeps failing is logged once, not on every poll', async (context) => {
  const warn = context.mock.method(console, 'warn', () => {})
  await cardOnPrinter({
    'server/filaman/status': statusWith({ extruder: 7 }),
    'server/filaman/proxy': () => moonrakerReply({ response: null, error: { status_code: 502, message: 'down' } })
  })
  await settle()
  mock.timers.tick(POLL_INTERVAL_MS)
  await settle()
  await settle()
  mock.timers.tick(POLL_INTERVAL_MS)
  await settle()
  await settle()
  assert.equal(warn.mock.callCount(), 1)
})

test('a printer that reports no extruders says so', async () => {
  const { drawn } = await cardOnPrinter({ 'server/filaman/status': statusWith({}) })
  assert.match(textOf(drawn()), /The printer reports no extruders\./)
})

test('FilaMan not answering is said on the card', async (context) => {
  context.mock.method(console, 'warn', () => {})
  const { drawn } = await cardOnPrinter({ 'server/filaman/status': () => moonrakerReply(null, 500) })
  assert.match(textOf(drawn()), /FilaMan is not answering\./)
})

test('Clear takes the spool off that extruder only and reads the status again', async () => {
  const { drawn, requests } = await cardOnPrinter({
    'server/filaman/status': statusWith({ extruder2: 7 }),
    'server/filaman/proxy': () => proxyReply(PLA_SPOOL),
    'server/filaman/spool_id': () => moonrakerReply({})
  })
  findButton(drawn(), 'Clear').data.on.click()
  await settle()
  const clear = requests.find(request => request.path.startsWith('server/filaman/spool_id'))
  assert.equal(clear.path, 'server/filaman/spool_id?extruder=extruder2')
  assert.equal(clear.request.method, 'POST')
  const requestsAfterClear = requests.slice(requests.indexOf(clear) + 1)
  assert.ok(requestsAfterClear.some(request => request.path === 'server/filaman/status'))
})

test('a Repush FilaMan refuses is told to the user', async () => {
  const { api, drawn } = await cardOnPrinter({
    'server/filaman/status': statusWith({}),
    'server/filaman/repush': () => moonrakerReply(null, 503)
  })
  findButton(drawn(), 'Repush').data.on.click()
  await settle()
  assert.deepEqual(api.notices, ['The printer answered 503 to server/filaman/repush.'])
})

test('a card taken off the page stops polling', async () => {
  const { card, requests } = await cardOnPrinter({ 'server/filaman/status': statusWith({}) })
  card.$options.beforeDestroy.call(card)
  const asked = requests.length
  mock.timers.tick(POLL_INTERVAL_MS * 3)
  await settle()
  assert.equal(requests.length, asked)
  assert.equal(card.requests.signal.aborted, true)
})

test('a printer that cannot be reached is told to the user in plain words', async () => {
  const { api, drawn } = await cardOnPrinter({
    'server/filaman/status': statusWith({}),
    'server/filaman/repush': () => { throw new TypeError('Failed to fetch') }
  })
  findButton(drawn(), 'Repush').data.on.click()
  await settle()
  assert.deepEqual(api.notices, ['No answer from the printer.'])
})

test('an action cut short by leaving the page tells the user nothing', async () => {
  const { api, card, drawn } = await cardOnPrinter({
    'server/filaman/status': statusWith({}),
    'server/filaman/repush': () => Promise.reject(new DOMException('The request was cancelled.', 'AbortError'))
  })
  const repush = findButton(drawn(), 'Repush').data.on.click
  card.$options.beforeDestroy.call(card)
  repush()
  await settle()
  assert.deepEqual(api.notices, [])
})

test('a late answer to an older status request does not bring a cleared spool back', async () => {
  const statusAnswers = []
  const { drawn } = await cardOnPrinter({
    'server/filaman/status': () => new Promise(resolve => statusAnswers.push(resolve)),
    'server/filaman/proxy': () => proxyReply(PLA_SPOOL)
  })
  mock.timers.tick(POLL_INTERVAL_MS)
  statusAnswers[1](moonrakerReply({ extruder_spools: { extruder: null } }))
  await settle()
  statusAnswers[0](moonrakerReply({ extruder_spools: { extruder: 7 } }))
  await settle()
  assert.match(textOf(drawn()), /extruder No spool/)
})

test('FilaMan not answering is logged once, not on every poll', async (context) => {
  const warn = context.mock.method(console, 'warn', () => {})
  await cardOnPrinter({ 'server/filaman/status': () => moonrakerReply(null, 500) })
  mock.timers.tick(POLL_INTERVAL_MS * 2)
  await settle()
  assert.equal(warn.mock.callCount(), 1)
})

test('the ui-plugin names the oldest Switchboard it runs on', async () => {
  assert.equal((await uiPlugin).minSwitchboardVersion, '0.1.0-pre.6')
})
