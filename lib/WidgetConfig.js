// Config load/save/merge helpers for the desktop widgets plugin.
// Config lives at ~/.config/omarchy/tammy-widgets.json and is hot-reloaded
// via FileView in Widgets.qml.

var CONFIG_PATH = Quickshell.env("HOME") + "/.config/omarchy/tammy-widgets.json"
// A normal settings file is a few KiB. This bound is deliberately generous,
// but prevents a corrupt or hostile multi-megabyte file from making every hot
// reload parse and retain an arbitrarily large object graph.
var MAX_CONFIG_CHARS = 256 * 1024

function defaultConfig() {
  return {
    version: 3,
    gpuLayoutRevision: 1,
    editor: { snapToGrid: true, snapToCards: true, gridSize: 8 },
    namedLayouts: {},
    monitorLayouts: {},
    monitorDisplays: {},
    activeMonitorLayout: "",
    themeMode: "theme",
    colors: {
      accent: "",
      cardBackground: "",
      cardOpacity: 0.55,
      borderColor: "",
      borderOpacity: 0.15,
      textColor: ""
    },
    global: {
      cardRadius: 18,
      gaugeDiameter: 110,
      cardSpacing: 12,
      cardStyle: "frosted",
      materialStrength: 55,
      gaugeColorMode: "semantic",
      readingAlerts: true,
      christmas: "auto"
    },
    widgets: {
      systemMonitor: {
        enabled: true,
        x: -1,
        y: -1,
        refreshInterval: 3000,
        showGpu: true,
        showCpu: true,
        showRam: true,
        showHistory: true,
        gpuDevice: "",
        gpuAliases: {},
        cardWidth: 0,
        cardHeight: 0,
        gaugeDiameter: 110
      },
      battery: {
        enabled: true,
        x: -1,
        y: -1,
        refreshInterval: 10000,
        showProfiles: true,
        showPower: true,
        cardWidth: 0,
        cardHeight: 0,
        gaugeDiameter: 94
      },
      media: {
        enabled: true,
        x: -1,
        y: -1,
        refreshInterval: 3000,
        showAlbumArt: true,
        showControls: true,
        cardWidth: 0,
        cardHeight: 0
      },
      topProcesses: {
        enabled: true,
        x: -1,
        y: -1,
        refreshInterval: 3000,
        processCount: 5,
        sortBy: "cpu",
        cardWidth: 0,
        cardHeight: 0
      },
      networkSpeed: {
        enabled: false,
        x: -1,
        y: -1,
        refreshInterval: 1000,
        interface: "auto",
        scaleMode: "auto",
        scaleLimitMbps: 5,
        showHistory: true,
        cardWidth: 0,
        cardHeight: 0,
        gaugeDiameter: 110
      },
      diskUsage: {
        enabled: false,
        x: -1,
        y: -1,
        refreshInterval: 30000,
        mounts: [],
        cardWidth: 0,
        cardHeight: 0
      },
      temperature: {
        enabled: false,
        x: -1,
        y: -1,
        refreshInterval: 5000,
        sensors: ["cpu", "gpu"],
        showFan: true,
        showHistory: true,
        unit: "celsius",
        fanMaxRpm: 5000,
        cardWidth: 0,
        cardHeight: 0
      }
    }
  }
}

function plainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value)
}

function deepMerge(base, override) {
  if (override === null || override === undefined) return base
  if (!plainObject(override)) return override
  var out = {}
  if (plainObject(base)) {
    for (var k in base) {
      if (Object.prototype.hasOwnProperty.call(base, k) && k !== "__proto__" && k !== "constructor" && k !== "prototype")
        out[k] = base[k]
    }
  }
  for (var key in override) {
    if (!Object.prototype.hasOwnProperty.call(override, key) || key === "__proto__" || key === "constructor" || key === "prototype") continue
    out[key] = plainObject(override[key]) ? deepMerge(out[key], override[key]) : override[key]
  }
  return out
}

function bounded(value, fallback, minimum, maximum) {
  if (value === null || value === undefined || String(value).trim() === "") return fallback
  var n = Number(value)
  return isFinite(n) ? Math.max(minimum, Math.min(maximum, n)) : fallback
}

function cardHeightOrAuto(value) {
  if (typeof value !== "number" && typeof value !== "string") return 0
  if (String(value).trim() === "") return 0
  var n = Number(value)
  return !isFinite(n) || n === 0 ? 0 : Math.max(56, Math.min(8192, Math.round(n)))
}

// Workspace rules are an optional per-card list of Hyprland workspace ids.
// Same rules as WorkspaceRules.normalize (libs here stay standalone, so a test
// keeps the two in step): integers 1..99 only, de-duplicated, sorted.
function workspaceList(value) {
  // Lists that crossed a QML signal are sequence objects, not Arrays.
  var list = Array.isArray(value) ? value
    : (value !== null && typeof value === "object" && isFinite(Number(value.length)) && Number(value.length) >= 0
      ? Array.prototype.slice.call(value, 0, 256) : [])
  var seen = {}
  var out = []
  for (var i = 0; i < list.length && i < 256; i++) {
    var n = list[i]
    if (typeof n !== "number" || !isFinite(n) || Math.floor(n) !== n || n < 1 || n > 99 || seen[n]) continue
    seen[n] = true
    out.push(n)
  }
  return out.sort(function(a, b) { return a - b })
}

function parseConfigResult(raw) {
  try {
    var cfg = parseConfig(raw)
    return { ok: true, config: cfg, error: "" }
  } catch (error) {
    return { ok: false, config: null, error: "Invalid widget settings: " + error.message }
  }
}

function parseConfig(raw) {
  if (String(raw || "").length > MAX_CONFIG_CHARS) throw new Error("Settings file exceeds size limit")
  var trimmed = String(raw || "").trim()
  var saved = trimmed ? JSON.parse(trimmed) : {}
  if (!plainObject(saved)) throw new Error("Expected an object")
  var sections = ["global", "colors", "widgets"]
  for (var s = 0; s < sections.length; s++) {
    if (saved[sections[s]] !== undefined && !plainObject(saved[sections[s]]))
      throw new Error("Invalid " + sections[s] + " section")
  }
  if (saved.widgets) {
    for (var id in saved.widgets) {
      if (allWidgetIds().indexOf(id) !== -1 && !plainObject(saved.widgets[id]))
        throw new Error("Invalid widget " + id)
    }
  }
  var cfg = deepMerge({}, saved)

  // --- Migration: move stale top-level keys into config.global ---
  // Older versions of updateGlobalConfig wrote blurEnabled, blurIntensity,
  // and gaugeColorMode to the top level instead of config.global.
  // Migrate them so there's one source of truth.
  var migrateKeys = ["blurEnabled", "blurIntensity", "gaugeColorMode",
                     "cardRadius", "gaugeDiameter", "cardSpacing"]
  for (var i = 0; i < migrateKeys.length; i++) {
    var k = migrateKeys[i]
    if (cfg[k] !== undefined) {
      if (!cfg.global) cfg.global = {}
      if (cfg.global[k] === undefined) cfg.global[k] = cfg[k]
      delete cfg[k]
    }
  }

  // --- Migration: blur controls become card style + material strength ---
  // blurEnabled=false meant "do not use glass", so it becomes Flat unless a
  // newer explicit cardStyle is present. blurIntensity never controlled the
  // compositor; it controlled the material's opacity, so its saved value is
  // carried forward as materialStrength. Both legacy keys are then removed so
  // the next save has one source of truth.
  if (cfg.global) {
    if (cfg.global.cardStyle === undefined)
      cfg.global.cardStyle = cfg.global.blurEnabled === false ? "flat" : "frosted"
    if (cfg.global.materialStrength === undefined && cfg.global.blurIntensity !== undefined)
      cfg.global.materialStrength = cfg.global.blurIntensity
    delete cfg.global.blurEnabled
    delete cfg.global.blurIntensity
  }

  // --- Migration: remove widgets that no longer exist in code ---
  var validIds = allWidgetIds()
  if (cfg.widgets) {
    for (var wid in cfg.widgets) {
      if (validIds.indexOf(wid) === -1) delete cfg.widgets[wid]
    }
  }

  var defaults = defaultConfig()
  cfg = deepMerge(defaults, cfg)
  if (!plainObject(cfg.editor)) cfg.editor = defaults.editor
  cfg.editor.snapToGrid = cfg.editor.snapToGrid !== false
  cfg.editor.snapToCards = cfg.editor.snapToCards !== false
  cfg.editor.gridSize = bounded(cfg.editor.gridSize, 8, 4, 64)
  for (var mapKey of ["namedLayouts", "monitorLayouts", "monitorDisplays"]) {
    if (!plainObject(cfg[mapKey])) cfg[mapKey] = {}
  }
  cfg.activeMonitorLayout = typeof cfg.activeMonitorLayout === "string" ? cfg.activeMonitorLayout : ""
  // Older saved positions predate the extra GPU labels. Repair them once,
  // after the rendered card sizes are available, rather than guessing here.
  cfg.gpuLayoutRevision = !trimmed || saved.gpuLayoutRevision === 1 ? 1 : 0
  cfg.global.cardRadius = bounded(cfg.global.cardRadius, 18, 0, 30)
  cfg.global.cardSpacing = bounded(cfg.global.cardSpacing, 12, 0, 24)
  cfg.global.gaugeDiameter = bounded(cfg.global.gaugeDiameter, 110, 60, 160)
  cfg.global.cardStyle = ["flat", "frosted", "liquid"].indexOf(String(cfg.global.cardStyle)) !== -1
    ? String(cfg.global.cardStyle) : "frosted"
  cfg.global.materialStrength = bounded(cfg.global.materialStrength, 55, 0, 100)
  cfg.global.readingAlerts = cfg.global.readingAlerts !== false
  cfg.global.christmas = ["auto", "on", "off"].indexOf(String(cfg.global.christmas)) !== -1
    ? String(cfg.global.christmas) : "auto"
  cfg.global.gaugeColorMode = cfg.global.gaugeColorMode === "accent" ? "accent" : "semantic"
  cfg.themeMode = cfg.themeMode === "custom" ? "custom" : "theme"
  cfg.colors.cardOpacity = bounded(cfg.colors.cardOpacity, 0.55, 0, 1)
  cfg.colors.borderOpacity = bounded(cfg.colors.borderOpacity, 0.15, 0, 1)
  for (var w = 0; w < validIds.length; w++) {
    var wid = validIds[w]
    var widget = cfg.widgets[wid]
    var fallback = defaults.widgets[wid]
    for (var key in fallback) {
      if (typeof fallback[key] === "boolean" && typeof widget[key] !== "boolean") widget[key] = fallback[key]
    }
    widget.cardWidth = Number(widget.cardWidth) === 0 ? 0 : bounded(widget.cardWidth, 0, 120, 8192)
    widget.cardHeight = cardHeightOrAuto(widget.cardHeight)
    widget.refreshInterval = bounded(widget.refreshInterval, fallback.refreshInterval, 500, 30000)
    if (widget.gaugeDiameter !== undefined) {
      var maxGauge = wid === "battery" ? 100 : 160
      widget.gaugeDiameter = bounded(widget.gaugeDiameter, fallback.gaugeDiameter || 110, 60, maxGauge)
    }
    if (widget.cardOpacity !== undefined) widget.cardOpacity = bounded(widget.cardOpacity, 1, 0.1, 1)
    widget.clickThrough = widget.clickThrough === true
    if (widget.readingAlert !== undefined) widget.readingAlert = widget.readingAlert !== false
    if (widget.workspaces !== undefined) widget.workspaces = workspaceList(widget.workspaces)
    widget.x = coordinateOrAuto(widget.x)
    widget.y = coordinateOrAuto(widget.y)
    if (["auto", "semantic", "accent"].indexOf(widget.gaugeColorMode) === -1) widget.gaugeColorMode = "auto"
  }
  cfg.widgets.temperature.sensors = Array.isArray(cfg.widgets.temperature.sensors)
    ? cfg.widgets.temperature.sensors.filter(function(sensor) { return sensor === "cpu" || sensor === "gpu" }) : ["cpu", "gpu"]
  cfg.widgets.temperature.unit = cfg.widgets.temperature.unit === "fahrenheit"
    ? "fahrenheit" : "celsius"
  var monitor = cfg.widgets.systemMonitor
  monitor.gpuDevice = typeof monitor.gpuDevice === "string"
    && /^[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-7]$/i.test(monitor.gpuDevice)
      ? monitor.gpuDevice.toLowerCase() : ""
  var aliases = {}
  if (plainObject(monitor.gpuAliases)) {
    Object.keys(monitor.gpuAliases).slice(0, 64).forEach(function(id) {
      if (/^[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-7]$/i.test(id)
          && typeof monitor.gpuAliases[id] === "string")
        aliases[id.toLowerCase()] = monitor.gpuAliases[id].replace(/[\x00-\x1f\x7f]/g, "").trim().slice(0, 64)
    })
  }
  monitor.gpuAliases = aliases
  var mounts = []
  if (Array.isArray(cfg.widgets.diskUsage.mounts)) {
    var seenMounts = {}
    cfg.widgets.diskUsage.mounts.slice(0, 256).forEach(function(mount) {
      if (typeof mount !== "string") return
      var clean = mount.replace(/[\x00-\x1f\x7f]/g, "").trim()
      if (clean.charAt(0) !== "/" || clean.length > 512 || seenMounts[clean] || mounts.length >= 32) return
      seenMounts[clean] = true
      mounts.push(clean)
    })
  }
  cfg.widgets.diskUsage.mounts = mounts
  var iface = cfg.widgets.networkSpeed.interface
  cfg.widgets.networkSpeed.interface = iface === "auto" || (typeof iface === "string"
    && /^[^\x00-\x1f\x7f/]{1,15}$/.test(iface)) ? iface : "auto"
  cfg.widgets.networkSpeed.scaleMode = cfg.widgets.networkSpeed.scaleMode === "fixed" ? "fixed" : "auto"
  cfg.widgets.networkSpeed.scaleLimitMbps = bounded(cfg.widgets.networkSpeed.scaleLimitMbps, 5, 0.01, 100000)
  return cfg
}

function widgetConfig(config, widgetId) {
  if (!config || !config.widgets || !config.widgets[widgetId]) return null
  return config.widgets[widgetId]
}

function widgetEnabled(config, widgetId) {
  var w = widgetConfig(config, widgetId)
  return !!(w && w.enabled)
}

function coordinateOrAuto(value) {
  if (value === null || value === undefined || String(value).trim() === "") return -1
  var n = Number(value)
  if (!isFinite(n) || n < 0) return -1
  // LayoutProfiles.apply already uses this same upper bound for restored layouts.
  return Math.min(100000, n)
}

function widgetX(config, widgetId) {
  var w = widgetConfig(config, widgetId)
  return w ? coordinateOrAuto(w.x) : -1
}

function widgetY(config, widgetId) {
  var w = widgetConfig(config, widgetId)
  return w ? coordinateOrAuto(w.y) : -1
}

function widgetRefreshInterval(config, widgetId) {
  var w = widgetConfig(config, widgetId)
  if (!w || w.refreshInterval === null || w.refreshInterval === undefined
      || w.refreshInterval === "") return 2000
  var value = Number(w.refreshInterval)
  return isFinite(value) ? Math.max(500, value) : 2000
}

function widgetCardOpacity(config, widgetId) {
  var w = widgetConfig(config, widgetId)
  if (!w) return 1.0
  var v = Number(w.cardOpacity)
  return isFinite(v) ? Math.max(0.1, Math.min(1.0, v)) : 1.0
}

// Empty means every workspace.
function widgetWorkspaces(config, widgetId) {
  var w = widgetConfig(config, widgetId)
  return w ? workspaceList(w.workspaces) : []
}

function widgetClickThrough(config, widgetId) {
  var w = widgetConfig(config, widgetId)
  return !!(w && w.clickThrough)
}

function allWidgetIds() {
  return ["systemMonitor", "battery", "media", "topProcesses",
          "networkSpeed", "diskUsage", "temperature"]
}

function widgetDisplayName(id) {
  var names = {
    systemMonitor: "System Monitor",
    battery: "Battery & Power",
    media: "Media Player",
    topProcesses: "Top Processes",
    networkSpeed: "Network Speed",
    diskUsage: "Disk Usage",
    temperature: "Temperature"
  }
  return names[id] || id
}

function enabledWidgetIds(config) {
  var ids = allWidgetIds()
  var out = []
  for (var i = 0; i < ids.length; i++) {
    if (widgetEnabled(config, ids[i])) out.push(ids[i])
  }
  return out
}

if (typeof module !== "undefined") {
  module.exports = {
    CONFIG_PATH: CONFIG_PATH,
    defaultConfig: defaultConfig,
    deepMerge: deepMerge,
    parseConfig: parseConfig,
    parseConfigResult: parseConfigResult,
    widgetConfig: widgetConfig,
    widgetEnabled: widgetEnabled,
    widgetX: widgetX,
    widgetY: widgetY,
    widgetRefreshInterval: widgetRefreshInterval,
    widgetCardOpacity: widgetCardOpacity,
    widgetClickThrough: widgetClickThrough,
    widgetWorkspaces: widgetWorkspaces,
    allWidgetIds: allWidgetIds,
    widgetDisplayName: widgetDisplayName,
    enabledWidgetIds: enabledWidgetIds
  }
}
