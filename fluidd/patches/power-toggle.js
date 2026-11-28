// A power device while its switch is on its way. Fluidd asks Moonraker to switch a power device and
// keeps a wait named after the device until Moonraker answers, which for a switch that has to be
// confirmed by the device (a Panda PWR's USB port, say) is a second or two. In this Fluidd the Power
// menu's row marks itself as loading, which its list row does not draw, and the top bar's power
// button shows nothing at all.
//
// Upstream fixed both in fluidd-core/fluidd#2048 (milestone 1.38.2): the row's icon becomes a turning
// ring, drawn by its AppIcon, and the top bar's button takes its own loading state. This file draws
// exactly that on the Fluidd this plugin vendors, and nothing more: clicks are handled as upstream
// handles them, and the ring lasts as long as the wait does. patch-fluidd.sh stops applying it once
// the vendored Fluidd carries the fix.
//
// The waits are read through Fluidd's own names for them, which patch-fluidd.sh never sees: a
// Fluidd that renamed them would still take the patches. So a page without them reads every device
// as idle, and the controls are drawn as upstream draws them, rather than failing while drawn.
(function attachPowerToggle() {
  var MOONRAKER_DEVICE = 'moonraker'

  // AppIcon's sizes for an icon of the default size: a 24px box holding a 20px ring with a 2px
  // stroke, the ring of $radioOff.
  var ICON_SIZE_PX = 24
  var RING_SIZE_PX = 20
  var RING_STROKE_PX = 2

  // Vuetify 2.7's VProgressCircular draws its circle with this radius and sizes the rest from it.
  var RING_RADIUS = 20

  // The scoped style AppIcon gives its loading box upstream, which this Fluidd's stylesheet lacks.
  var LOADING_BOX_LAYOUT = {
    display: 'inline-flex',
    alignItems: 'center',
    justifyContent: 'center',
    flexShrink: '0',
    verticalAlign: 'middle'
  }

  function waitNameFor(component, deviceName) {
    var waitNames = component.$waits
    if (!waitNames || !waitNames.onDevicePowerToggle) return null
    return waitNames.onDevicePowerToggle + '/' + deviceName
  }

  function waitIsOpen(component, waitName) {
    var getters = component.$typedGetters
    var hasWait = getters && getters['wait/hasWait']
    return typeof hasWait === 'function' && hasWait(waitName) === true
  }

  function isSwitching(component, deviceName) {
    if (!deviceName) return false
    var waitName = waitNameFor(component, deviceName)
    return waitName !== null && waitIsOpen(component, waitName)
  }

  // The top bar's button can be a Klipper pin instead, which Fluidd switches without a wait.
  function topBarDeviceName(component) {
    var topBarToggle = component.topNavPowerToggle
    if (!topBarToggle || topBarToggle.type !== MOONRAKER_DEVICE || !topBarToggle.device) return null
    return topBarToggle.device.device
  }

  function topBarIsSwitching(component) {
    return isSwitching(component, topBarDeviceName(component))
  }

  // The markup VProgressCircular renders when indeterminate, so Vuetify's own stylesheet turns it.
  function ring(createElement) {
    var viewBoxSize = RING_RADIUS / (1 - RING_STROKE_PX / RING_SIZE_PX)
    var circumference = 2 * Math.PI * RING_RADIUS
    var overlay = createElement('circle', {
      class: 'v-progress-circular__overlay',
      attrs: {
        fill: 'transparent',
        cx: 2 * viewBoxSize,
        cy: 2 * viewBoxSize,
        r: RING_RADIUS,
        'stroke-width': (RING_STROKE_PX / RING_SIZE_PX) * viewBoxSize * 2,
        'stroke-dasharray': Math.round(circumference * 1000) / 1000,
        'stroke-dashoffset': circumference + 'px'
      }
    })
    var svg = createElement('svg', {
      style: { transform: 'rotate(0deg)' },
      attrs: {
        xmlns: 'http://www.w3.org/2000/svg',
        viewBox: [viewBoxSize, viewBoxSize, 2 * viewBoxSize, 2 * viewBoxSize].join(' ')
      }
    }, [overlay])
    return createElement('div', {
      staticClass: 'v-progress-circular v-progress-circular--visible v-progress-circular--indeterminate app-icon__spinner',
      attrs: { role: 'progressbar', 'aria-valuemin': 0, 'aria-valuemax': 100 },
      style: { height: RING_SIZE_PX + 'px', width: RING_SIZE_PX + 'px' }
    }, [svg, createElement('div', { staticClass: 'v-progress-circular__info' })])
  }

  // AppIcon's loading box: where the icon would be, the same size, the same theme.
  function spinnerIcon(createElement, component) {
    var isDark = Boolean(component.$vuetify && component.$vuetify.theme && component.$vuetify.theme.dark)
    var boxSize = { width: ICON_SIZE_PX + 'px', height: ICON_SIZE_PX + 'px' }
    return createElement('span', {
      staticClass: 'v-icon app-icon app-icon--loading',
      class: { 'theme--dark': isDark, 'theme--light': !isDark },
      style: Object.assign({}, LOADING_BOX_LAYOUT, boxSize)
    }, [ring(createElement)])
  }

  window.b3dPowerToggle = {
    isSwitching: isSwitching,
    topBarIsSwitching: topBarIsSwitching,
    spinnerIcon: spinnerIcon
  }
})()
