// SPDX-FileCopyrightText: Copyright (C) 2026 unlucio and the Bespok3d contributors
// SPDX-License-Identifier: GPL-3.0-only
// A power device while its switch is on its way, as upstream Fluidd draws it since
// fluidd-core/fluidd#2048: the Power menu's row shows a turning ring in place of its icon, and the
// top bar's power button takes its loading state, for as long as Moonraker has not answered. Clicks
// are left to upstream. This runs the rule file the plugin ships against a stand-in page and checks
// that the bundle draws both controls with it.
import { readdirSync, readFileSync } from 'node:fs'
import { join } from 'node:path'
import vm from 'node:vm'

const pluginDir = process.argv[2]
if (!pluginDir) {
  console.error('usage: test-power-toggle.mjs <plugin-dir>')
  process.exit(2)
}

const DEVICE = 'panda_pwr_usb_a'
const WAIT_NAME = `onDevicePowerToggle/${DEVICE}`

// What upstream's AppIcon and Vuetify 2.7's VProgressCircular draw for a 24px icon: a 20px ring
// with a 2px stroke, whose view box and stroke Vuetify sizes from a radius of 20.
const UPSTREAM_RING = {
  boxStyle: { width: '24px', height: '24px' },
  ringStyle: { height: '20px', width: '20px' },
  viewBox: '22.22222222222222 22.22222222222222 44.44444444444444 44.44444444444444',
  strokeWidth: 2 / 20 * (20 / (1 - 2 / 20)) * 2,
  dashArray: 125.664
}

const failures = []

function expect(holds, reason) {
  if (!holds) failures.push(reason)
}

function shipped(relativePath) {
  return readFileSync(join(pluginDir, 'files/fluidd', relativePath), 'utf8')
}

function loadRule() {
  const page = { window: {} }
  vm.runInNewContext(shipped('b3d-power-toggle.js'), page)
  return page.window.b3dPowerToggle
}

function standInComponent(openWaits, topNavPowerToggle) {
  return {
    $waits: { onDevicePowerToggle: 'onDevicePowerToggle' },
    $typedGetters: { 'wait/hasWait': (waitName) => openWaits.has(waitName) },
    $vuetify: { theme: { dark: true } },
    topNavPowerToggle
  }
}

// Vue's createElement, reduced to the tree it would be asked to build.
function createElement(tag, options, children) {
  return { tag, options: options || {}, children: children || [] }
}

function checkSwitchingFollowsTheWait(rule) {
  const openWaits = new Set()
  const component = standInComponent(openWaits, null)
  expect(!rule.isSwitching(component, DEVICE), 'a device with no switch on its way reads as switching')
  openWaits.add(WAIT_NAME)
  expect(rule.isSwitching(component, DEVICE), 'a device whose switch is on its way reads as idle')
  openWaits.delete(WAIT_NAME)
  expect(!rule.isSwitching(component, DEVICE), 'a device still reads as switching after Moonraker answered')
}

function checkSpinnerIsUpstreamsRing(rule) {
  const box = rule.spinnerIcon(createElement, standInComponent(new Set(), null))
  expect(box.tag === 'span' && box.options.staticClass === 'v-icon app-icon app-icon--loading',
    'the spinner is not drawn in an icon box like upstream AppIcon')
  expect(box.options.class['theme--dark'] === true, 'the spinner does not follow the dark theme')
  expect(box.options.style.width === UPSTREAM_RING.boxStyle.width && box.options.style.height === UPSTREAM_RING.boxStyle.height,
    'the spinner box is not the size of the icon it replaces')
  const ring = box.children[0]
  expect(ring.options.staticClass.includes('v-progress-circular--indeterminate')
    && ring.options.staticClass.includes('v-progress-circular--visible'),
    'the ring would not turn with Vuetify\'s own stylesheet')
  expect(ring.options.style.width === UPSTREAM_RING.ringStyle.width, 'the ring is not upstream\'s 20px')
  const svg = ring.children[0]
  expect(svg.options.attrs.viewBox === UPSTREAM_RING.viewBox, 'the ring\'s view box is not Vuetify\'s')
  const circle = svg.children[0]
  expect(circle.options.attrs['stroke-width'] === UPSTREAM_RING.strokeWidth, 'the ring\'s stroke is not upstream\'s 2px')
  expect(circle.options.attrs['stroke-dasharray'] === UPSTREAM_RING.dashArray, 'the ring\'s dash is not Vuetify\'s')
}

function checkTopBarFollowsOnlyAMoonrakerDevice(rule) {
  const switching = new Set([WAIT_NAME])
  const pin = standInComponent(switching, { type: 'klipper', device: { name: DEVICE } })
  const moonraker = standInComponent(switching, { type: 'moonraker', device: { device: DEVICE } })
  expect(!rule.topBarIsSwitching(pin), 'a Klipper pin in the top bar is treated as a power device')
  expect(rule.topBarIsSwitching(moonraker), 'the top bar does not follow its power device')
  expect(!rule.topBarIsSwitching(standInComponent(switching, null)), 'an empty top bar setting reads as switching')
}

// A Fluidd that renamed its waits still takes the bundle patches, which never mention them, so the
// rule must read such a page as idle and leave the controls as upstream draws them.
function checkRenamedWaitsFallBackToUpstream(rule) {
  const withoutTheGetter = { ...standInComponent(new Set([WAIT_NAME]), null), $typedGetters: {} }
  const withoutTheWaitNames = { ...standInComponent(new Set([WAIT_NAME]), null), $waits: {} }
  ;[withoutTheGetter, withoutTheWaitNames].forEach((renamedPage) => {
    try {
      expect(!rule.isSwitching(renamedPage, DEVICE), 'a page with renamed waits shows a spinner')
    } catch (failure) {
      failures.push(`a page with renamed waits fails while drawing the control: ${failure.message}`)
    }
  })
}

function checkBundleDrawsBothControlsWithTheRule() {
  const assetsDir = join(pluginDir, 'files/fluidd/assets')
  const appChunk = readdirSync(assetsDir).find((fileName) => fileName.startsWith('index-') && fileName.endsWith('.js'))
  const appCode = readFileSync(join(assetsDir, appChunk), 'utf8')
  expect(appCode.includes('t(ct,[window.b3dPowerToggle?.isSwitching(e,n.device)?window.b3dPowerToggle.spinnerIcon(t,e):t(k,[e._v(e._s(e.getPowerIcon(n)))])],1)'),
    'the Power menu row does not show the ring while switching')
  expect(appCode.includes('disabled:n.status===`error`||n.status===`init`||e.printerPrinting&&n.locked_while_printing,loading:'),
    'the Power menu row is no longer enabled as upstream enables it')
  expect(appCode.includes('disabled:e.topNavPowerDeviceDisabled,loading:!!window.b3dPowerToggle?.topBarIsSwitching(e)},'),
    'the top bar power button does not take its loading state while switching')
  expect(shipped('index.html').includes('<script src="./b3d-power-toggle.js"></script>'),
    'the page never loads the rule file')
  const serviceWorker = shipped('sw.js')
  expect(!serviceWorker.includes(`{"revision":null,"url":"assets/${appChunk}"}`),
    'a browser holding the old app chunk would keep serving it')
}

const rule = loadRule()
checkSwitchingFollowsTheWait(rule)
checkSpinnerIsUpstreamsRing(rule)
checkTopBarFollowsOnlyAMoonrakerDevice(rule)
checkRenamedWaitsFallBackToUpstream(rule)
checkBundleDrawsBothControlsWithTheRule()

failures.forEach((reason) => console.error(`  FAIL: ${reason}`))
process.exit(failures.length === 0 ? 0 : 1)
