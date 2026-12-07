// SPDX-FileCopyrightText: Copyright (C) 2026 ManuelW77, unlucio and the Bespok3d contributors
// SPDX-License-Identifier: GPL-3.0-only
// The FilaMan card, in Fluidd and in Mainsail alike: the spool FilaMan has on each extruder, a
// button to clear one, and a button to send the assigned spools again.
//
// FilaMan is an NFC filament tracker with its own Moonraker component, the filaman plugin. The card
// only shows and clears what FilaMan assigned: assigning a spool is FilaMan's own job, by an NFC
// tap or its own app, so there is deliberately no spool picker here.
//
// Ported from ManuelW77's FilaMan card for Fluidd, which was a floating card added by a script tag.

const FILAMAN_COMPONENT = 'filaman'
const POLL_INTERVAL_MS = 5000
const NO_ANSWER = 'No answer from the printer.'
const NOT_ANSWERING = 'FilaMan is not answering.'

export default {
  id: 'filaman-ui',
  title: 'FilaMan',
  capabilities: [],
  uis: ['fluidd', 'mainsail'],
  minSwitchboardVersion: '0.1.0-pre.6',
  async onMount (api) {
    const components = await moonrakerResult(api, 'server/info').then(listedComponents)
    if (!components.includes(FILAMAN_COMPONENT)) return
    api.addTile({ name: 'filaman', title: 'FilaMan', component: filamanCard(api) })
  }
}

// A Moonraker that lists no components has no FilaMan component either.
function listedComponents (info) {
  return info?.components ?? []
}

// The ui-plugin runs from its text and has no address of its own, so it asks Moonraker through the
// switchboard: at the UI's address and with the UI's login.
async function moonrakerResult (api, path, request = {}) {
  const response = await api.moonrakerFetch(path, request)
  if (!response.ok) throw new Error(`The printer answered ${response.status} to ${path}.`)
  const body = await response.json()
  return body.result
}

function postJson (body, signal) {
  return { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body), signal }
}

function cardApi (card) {
  return card.$options.filamanCard.api
}

function filamanCard (api) {
  return {
    name: 'FilamanCard',
    filamanCard: { api },
    data: () => ({ status: null, problem: null, spoolDetails: {} }),
    created: startPolling,
    beforeDestroy: stopPolling,
    render: renderCard
  }
}

// The requests of a card that is gone are cancelled, so no answer lands on it after it left.
function startPolling () {
  this.requests = new AbortController()
  this.spoolLookups = new Set()
  this.failingSpoolLookups = new Set()
  this.latestStatusRequest = 0
  this.pollTimer = setInterval(() => refreshStatus(this), POLL_INTERVAL_MS)
  refreshStatus(this)
}

function stopPolling () {
  clearInterval(this.pollTimer)
  this.requests.abort()
}

// Only the newest status request may draw: an older answer arriving late would undo a Clear.
function refreshStatus (card) {
  card.latestStatusRequest += 1
  const statusRequest = card.latestStatusRequest
  moonrakerResult(cardApi(card), 'server/filaman/status', { signal: card.requests.signal })
    .then(status => showStatus(card, status, statusRequest), error => showProblem(card, error, statusRequest))
}

function showStatus (card, status, statusRequest) {
  if (statusRequest !== card.latestStatusRequest) return
  card.status = status
  card.problem = null
  assignedSpoolIds(status).forEach(spoolId => lookUpSpool(card, spoolId))
}

// The warning is logged once when FilaMan stops answering, not on every poll after that.
function showProblem (card, error, statusRequest) {
  if (card.requests.signal.aborted || statusRequest !== card.latestStatusRequest) return
  if (card.problem == null) console.warn('FilaMan card: the status request failed.', error)
  card.problem = NOT_ANSWERING
}

function assignedSpoolIds (status) {
  return Object.values(status.extruder_spools ?? {}).filter(spoolId => spoolId != null)
}

// Every poll looks the spool up again, so the filament left follows the print. The card keeps the
// last details until the new ones come, and a spool never looked up shows its number instead.
function lookUpSpool (card, spoolId) {
  if (card.spoolLookups.has(spoolId)) return
  card.spoolLookups.add(spoolId)
  fetchSpoolDetail(cardApi(card), spoolId, card.requests.signal)
    .then(detail => keepSpoolDetail(card, spoolId, detail), error => reportFailedLookup(card, spoolId, error))
    .finally(() => card.spoolLookups.delete(spoolId))
}

function keepSpoolDetail (card, spoolId, detail) {
  card.failingSpoolLookups.delete(spoolId)
  card.spoolDetails = { ...card.spoolDetails, [spoolId]: detail }
}

// Like the status warning, a lookup that keeps failing is logged once, not on every poll.
function reportFailedLookup (card, spoolId, error) {
  if (card.requests.signal.aborted || card.failingSpoolLookups.has(spoolId)) return
  card.failingSpoolLookups.add(spoolId)
  console.warn(`FilaMan card: looking up spool ${spoolId} failed.`, error)
}

// FilaMan's own Moonraker proxy holds the FilaMan credentials the browser does not have.
async function fetchSpoolDetail (api, spoolId, signal) {
  const proxyRequest = { request_method: 'GET', path: `/api/v1/spools/${spoolId}`, use_v2_response: true }
  const proxied = await moonrakerResult(api, 'server/filaman/proxy', postJson(proxyRequest, signal))
  if (proxied.error) throw new Error(proxied.error.message ?? 'FilaMan refused the spool lookup.')
  return spoolDetail(proxied.response)
}

function spoolDetail (filamanSpool) {
  const filament = filamanSpool.filament ?? {}
  return {
    name: filament.designation ?? null,
    colorHex: spoolColorHex(filament),
    remainingWeightG: filamanSpool.remaining_weight_g ?? null,
    initialWeightG: initialFilamentWeightG(filamanSpool, filament)
  }
}

function spoolColorHex (filament) {
  const hexCode = filament.colors?.[0]?.color?.hex_code
  if (!hexCode) return null
  return hexCode.startsWith('#') ? hexCode : `#${hexCode}`
}

// FilaMan keeps the full spool weight, so the filament on a new spool is that minus the empty spool.
function initialFilamentWeightG (filamanSpool, filament) {
  const initialTotalWeightG = filament.initial_total_weight_g ?? filamanSpool.initial_total_weight_g
  const emptySpoolWeightG = filamanSpool.empty_spool_weight_g
  if (initialTotalWeightG == null || emptySpoolWeightG == null) return filament.raw_material_weight_g ?? null
  return Math.max(initialTotalWeightG - emptySpoolWeightG, 0)
}

function runFilamanAction (card, path, request) {
  const api = cardApi(card)
  moonrakerResult(api, path, { ...request, signal: card.requests.signal })
    .catch(error => notifyFailedAction(card, api, error))
    .finally(() => refreshStatus(card))
}

function notifyFailedAction (card, api, error) {
  if (card.requests.signal.aborted) return
  api.notify(errorText(error))
}

function repushSpools (card) {
  runFilamanAction(card, 'server/filaman/repush', { method: 'POST' })
}

function clearExtruderSpool (card, extruderName) {
  runFilamanAction(card, `server/filaman/spool_id?extruder=${encodeURIComponent(extruderName)}`, { method: 'POST' })
}

// fetch rejects with a TypeError only when the printer could not be reached at all.
function errorText (error) {
  if (error instanceof TypeError) return NO_ANSWER
  return error?.message ?? String(error)
}

function renderCard (createElement) {
  return createElement('div', { class: 'py-2' }, [cardHeader(createElement, this), ...cardBody(createElement, this)])
}

function cardHeader (createElement, card) {
  return createElement('div', { class: 'd-flex justify-end align-center px-4' }, [
    cardButton(createElement, card, 'Repush', () => repushSpools(card))
  ])
}

function cardBody (createElement, card) {
  if (card.problem) return [quietLine(createElement, card.problem)]
  if (!card.status) return []
  const extruderSpools = Object.entries(card.status.extruder_spools ?? {})
  if (extruderSpools.length === 0) return [quietLine(createElement, 'The printer reports no extruders.')]
  return extruderSpools.map(([extruderName, spoolId]) => extruderRow(createElement, card, extruderName, spoolId))
}

function quietLine (createElement, text) {
  return createElement('div', { class: 'px-4 py-1 text--secondary' }, text)
}

function extruderRow (createElement, card, extruderName, spoolId) {
  const detail = spoolId == null ? null : card.spoolDetails[spoolId] ?? null
  const clearButton = spoolId == null ? [] : [cardButton(createElement, card, 'Clear', () => clearExtruderSpool(card, extruderName))]
  return createElement('div', { class: 'px-4 py-1' }, [
    createElement('div', { class: 'd-flex align-center' }, [
      createElement('span', { class: 'font-weight-bold mr-2' }, extruderName),
      ...colorDot(createElement, detail),
      spoolName(createElement, spoolId, detail),
      ...clearButton
    ]),
    ...weightLine(createElement, detail)
  ])
}

function colorDot (createElement, detail) {
  if (!detail?.colorHex) return []
  return [createElement('span', {
    style: { display: 'inline-block', width: '9px', height: '9px', borderRadius: '50%', marginRight: '6px', flexShrink: 0, background: detail.colorHex, border: '1px solid rgba(128, 128, 128, .5)' }
  })]
}

function spoolName (createElement, spoolId, detail) {
  if (spoolId == null) return createElement('span', { class: 'flex-grow-1 text--secondary' }, 'No spool')
  return createElement('span', { class: 'flex-grow-1 text-truncate' }, detail?.name ?? `#${spoolId}`)
}

function weightLine (createElement, detail) {
  if (detail?.remainingWeightG == null || detail.initialWeightG == null) return []
  const weightText = `${Math.round(detail.remainingWeightG)} g / ${Math.round(detail.initialWeightG)} g`
  return [createElement('div', { class: 'text-caption text--secondary' }, weightText)]
}

// Vuetify's button is not registered by name in both UIs, so the button is drawn as the plain
// element Vuetify itself draws.
function cardButton (createElement, card, label, onClick) {
  const theme = card.$vuetify.theme.dark ? 'theme--dark' : 'theme--light'
  return createElement('button', {
    class: `v-btn v-btn--text v-btn--rounded v-size--small ml-2 ${theme}`,
    attrs: { type: 'button' },
    on: { click: onClick }
  }, [createElement('span', { class: 'v-btn__content' }, label)])
}
