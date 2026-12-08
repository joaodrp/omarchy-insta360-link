import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Insta360 Link: direct hardware control from the Omarchy bar via
// `open-360-link-ctl` (Rust). Talks over UVC/XU without opening or locking
// `/dev/videoN`, so every control works even mid-call.
Panel {
  id: root
  moduleName: "io.github.joaodrp.insta360-link"
  ipcTarget: "io.github.joaodrp.insta360-link"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // --------------------------------------------------------------- settings
  function sanitizeDeviceArg(raw) {
    var s = String(raw || "").trim()
    if (s === "" || s.length > 128) return ""
    return /^[A-Za-z0-9][A-Za-z0-9_.:-]*$/.test(s) ? s : ""
  }

  function isValidFraming(v) {
    return v === "head" || v === "half-body" || v === "whole-body"
  }

  function isValidAudioMode(v) {
    for (var i = 0; i < audioOptions.length; i++) {
      if (audioOptions[i].value === v) return true
    }
    return false
  }

  function modeOptionFor(apiOrCli) {
    for (var i = 0; i < modeOptions.length; i++) {
      if (modeOptions[i].api === apiOrCli || modeOptions[i].cli === apiOrCli) return modeOptions[i]
    }
    return null
  }

  function clampInt(v, minVal, maxVal) {
    if (typeof v !== "number" || !isFinite(v)) return null
    return Math.max(minVal, Math.min(maxVal, Math.round(v)))
  }

  function sanitizeText(raw, maxLen) {
    return String(raw || "").replace(/[\x00-\x1f\x7f]/g, "").trim().slice(0, maxLen)
  }

  function sanitizePresetName(raw) {
    return sanitizeText(raw, 32)
  }

  readonly property string deviceArg: sanitizeDeviceArg(root.setting("device", ""))
  readonly property int pollSeconds: Math.max(0, Math.min(60, Number(root.setting("pollSeconds", 10)) || 0))
  readonly property string stateScript: decodeURIComponent(String(Qt.resolvedUrl("state.sh")).replace(/^file:\/\//, ""))
  onDeviceArgChanged: refreshState()

  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property color fg: root.barForeground
  readonly property color bg: bar ? bar.background : Commons.Color.background
  readonly property color accent: Commons.Color.accent
  readonly property color dim: Qt.darker(fg, 1.4)

  // ------------------------------------------------------------------ state
  property bool connected: false
  property bool missingCtl: false
  property string errorMessage: ""

  // Hardware calibration constants (Link 2 / Link 2 Pro tenths of a degree)
  readonly property real maxPanTenths: 1450.0
  readonly property real maxTiltUpTenths: 450.0
  readonly property real maxTiltDownTenths: 850.0
  readonly property int standbyTiltThreshold: -800
  readonly property int centerDeadzoneTenths: 15

  property string cameraName: "Insta360 Link"
  property bool hasGimbal: true
  property bool supportsAudioModes: true
  property bool supportsAiDenoise: true
  property bool supportsPrivacy: true

  property string videoMode: "Normal"       // API enum: Normal, AutoTracking, DeskView, Overhead, Whiteboard, AutoFraming
  property string videoModeName: "Normal"
  readonly property string framingStyle: {
    var saved = String(root.setting("framingStyle", "") || "")
    if (isValidFraming(saved)) return saved
    var ap = root.activePreset >= 0 ? root.savedPresets[root.activePreset] : null
    if (ap && isValidFraming(ap.framing)) return ap.framing
    return "half-body"
  }
  property int zoomValue: 100               // 100..400 (1.0x..4.0x)
  property int panAngle: 0                  // live hardware tenths of a degree
  property int tiltAngle: 0                 // live hardware tenths of a degree (positive = up, negative = down)
  readonly property real hwDotX: Math.max(-1, Math.min(1, -panAngle / maxPanTenths))
  readonly property real hwDotY: Math.max(-1, Math.min(1, tiltAngle >= 0 ? (-tiltAngle / maxTiltUpTenths) : (-tiltAngle / maxTiltDownTenths)))

  property bool privacyMode: false
  property bool _sawPrivacySleepFlag: false
  property bool streaming: false
  property bool hdrEnabled: false
  property bool mirrorEnabled: false
  property bool gesturesEnabled: false
  property bool aiDenoiseEnabled: true
  property string audioMode: "voice-focus"  // voice-focus, voice-suppression, music-balance, original
  property int imgBrightness: 50
  property int imgContrast: 50
  property int imgSaturation: 50
  property int imgSharpness: 50
  property bool tuneExpanded: false
  readonly property bool imageTuned: imgBrightness !== 50 || imgContrast !== 50 || imgSaturation !== 50 || imgSharpness !== 50
  readonly property bool standby: connected && !privacyMode && !streaming && tiltAngle <= standbyTiltThreshold
  readonly property bool isLive: connected && !privacyMode && (streaming || tiltAngle > standbyTiltThreshold)

  property string statusBanner: ""
  property bool busy: false

  readonly property bool trackingActive: videoMode === "AutoTracking" || videoMode === "AutoFraming"
  function formatZoom(val) {
    return (val / 100).toFixed(val % 100 === 0 ? 1 : 2) + "×"
  }
  readonly property string zoomLabel: formatZoom(zoomValue)

  readonly property var modeOptions: [
    { key: "1", api: "Normal",       cli: "normal",        label: "Normal",     icon: "󰖠", requiresStream: false },
    { key: "2", api: "AutoTracking", cli: "auto-tracking", label: "AI Track",   icon: "󰀄", requiresStream: false },
    { key: "3", api: "DeskView",     cli: "deskview",      label: "DeskView",   icon: "󰍹", requiresStream: true },
    { key: "4", api: "Overhead",     cli: "overhead",      label: "Overhead",   icon: "󰁅", requiresStream: true },
    { key: "5", api: "Whiteboard",   cli: "whiteboard",    label: "Whiteboard", icon: "󰐨", requiresStream: true },
    { key: "6", api: "AutoFraming",  cli: "auto-framing",  label: "Auto Frame", icon: "󰆞", requiresStream: true }
  ]

  readonly property var framingOptions: [
    { value: "head",       label: "Head" },
    { value: "half-body",  label: "Half Body" },
    { value: "whole-body", label: "Whole Body" }
  ]

  readonly property var audioOptions: [
    { value: "voice-focus",       label: "Voice",    tooltip: "Voice Focus" },
    { value: "voice-suppression", label: "Suppress", tooltip: "Voice Suppression" },
    { value: "music-balance",     label: "Music",    tooltip: "Music Balance" },
    { value: "original",          label: "Raw",      tooltip: "Original Audio" }
  ]

  readonly property var zoomPresets: [100, 200, 300, 400]

  // ------------------------------------------------------- saved presets
  readonly property int activePreset: {
    var v = Number(root.setting("activePreset", -1))
    return (isNaN(v) || v < 0 || v >= 4) ? -1 : Math.round(v)
  }
  property int editingPreset: -1
  function sanitizePreset(raw) {
    if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null
    var modeOpt = modeOptionFor(raw.mode) || modeOptionFor(raw.cli) || modeOptions[0]
    var out = {
      name: sanitizePresetName(raw.name),
      mode: modeOpt.api,
      cli: modeOpt.cli,
      label: modeOpt.label,
      hasHwPreset: raw.hasHwPreset === true
    }
    if (isValidFraming(raw.framing)) out.framing = raw.framing
    var zoom = clampInt(raw.zoom, 100, 400)
    if (zoom !== null) out.zoom = zoom
    if (typeof raw.hdr === "boolean") out.hdr = raw.hdr
    if (typeof raw.mirror === "boolean") out.mirror = raw.mirror
    if (typeof raw.gestures === "boolean") out.gestures = raw.gestures
    var imgKeys = ["brightness", "contrast", "saturation", "sharpness"]
    for (var i = 0; i < imgKeys.length; i++) {
      var clamped = clampInt(raw[imgKeys[i]], 0, 100)
      if (clamped !== null) out[imgKeys[i]] = clamped
    }
    if (isValidAudioMode(raw.audioMode)) out.audioMode = raw.audioMode
    if (typeof raw.aiDenoise === "boolean") out.aiDenoise = raw.aiDenoise
    return out
  }

  readonly property var savedPresets: {
    var raw = String(root.setting("presets", "") || "")
    if (!raw) return [null, null, null, null]
    try {
      var parsed = JSON.parse(raw)
      if (Array.isArray(parsed)) {
        var out = [null, null, null, null]
        for (var i = 0; i < 4 && i < parsed.length; i++) out[i] = sanitizePreset(parsed[i])
        return out
      }
    } catch (e) {}
    return [null, null, null, null]
  }

  function persistSettings(values) {
    var entry = { id: root.moduleName }
    for (var existing in root.settings) if (existing !== "id") entry[existing] = root.settings[existing]
    for (var key in values) entry[key] = values[key]
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
      root.bar.shell.updateEntryInline(root.moduleName, entry)
    }
  }

  function persistSetting(key, value) {
    var obj = {}
    obj[key] = value
    persistSettings(obj)
  }

  function clearActivePreset() {
    if (root.activePreset !== -1) persistSetting("activePreset", -1)
  }

  function modeCliFor(apiName) {
    for (var i = 0; i < modeOptions.length; i++) {
      if (modeOptions[i].api === apiName) return modeOptions[i].cli
    }
    return "normal"
  }

  function presetDisplayName(slot) {
    var p = savedPresets[slot]
    if (p && p.name && String(p.name).trim() !== "") return String(p.name).trim()
    return "P" + (slot + 1)
  }

  function openPresetEditor(slot) {
    if (editingPreset === slot) {
      editingPreset = -1
      keyCatcher.forceActiveFocus()
      return
    }
    editingPreset = slot
    var existing = savedPresets[slot]
    presetNameInput.text = (existing && existing.name) ? String(existing.name) : ""
    Qt.callLater(function() {
      presetNameInput.forceActiveFocus()
      presetNameInput.selectAll()
    })
  }

  function clearPreset(slot) {
    if (slot < 0 || slot >= 4) return
    var list = savedPresets.slice()
    list[slot] = null
    root.editingPreset = -1
    var updates = { presets: JSON.stringify(list) }
    if (root.activePreset === slot) updates.activePreset = -1
    persistSettings(updates)
    if (root.connected && !root.privacyMode && root.hasGimbal) {
      runCtl(["preset", "delete", String(slot)], "", "preset:" + slot)
    }
    flashBanner("Cleared P" + (slot + 1))
    keyCatcher.forceActiveFocus()
  }

  function savePreset(slot, customName) {
    if (slot < 0 || slot >= 4) return
    if (!root.connected || root.privacyMode) {
      root.editingPreset = -1
      flashBanner(!root.connected ? "Camera disconnected" : "Unlock privacy first")
      keyCatcher.forceActiveFocus()
      return
    }
    var list = savedPresets.slice()
    var prev = list[slot]
    var finalName = customName !== undefined
      ? sanitizePresetName(customName)
      : ((prev && prev.name) ? sanitizePresetName(prev.name) : "")
    var saveHwGimbal = root.hasGimbal && root.videoMode === "Normal"
    if (saveHwGimbal) {
      runCtl(["preset", "save", String(slot)], "", "preset:" + slot)
    }
    var modeOpt = modeOptionFor(root.videoMode) || modeOptions[0]
    list[slot] = {
      name: finalName,
      mode: modeOpt.api,
      cli: modeOpt.cli,
      label: modeOpt.label,
      framing: isValidFraming(root.framingStyle) ? root.framingStyle : "half-body",
      zoom: clampInt(root.zoomValue, 100, 400) || 100,
      hasHwPreset: saveHwGimbal,
      hdr: root.hdrEnabled,
      mirror: root.mirrorEnabled,
      gestures: root.gesturesEnabled,
      brightness: clampInt(root.imgBrightness, 0, 100),
      contrast: clampInt(root.imgContrast, 0, 100),
      saturation: clampInt(root.imgSaturation, 0, 100),
      sharpness: clampInt(root.imgSharpness, 0, 100),
      audioMode: isValidAudioMode(root.audioMode) ? root.audioMode : "voice-focus",
      aiDenoise: root.aiDenoiseEnabled
    }
    root.editingPreset = -1
    persistSettings({ presets: JSON.stringify(list), activePreset: slot })
    flashBanner("Saved " + (finalName !== "" ? finalName : ("P" + (slot + 1))))
    keyCatcher.forceActiveFocus()
  }

  function recallPreset(slot) {
    if (!root.connected || root.privacyMode || slot < 0 || slot >= 4) return
    var p = savedPresets[slot]
    if (!p) {
      openPresetEditor(slot)
      return
    }
    root.editingPreset = -1
    var recallUpdates = { activePreset: slot }
    if (isValidFraming(p.framing)) recallUpdates.framingStyle = p.framing
    persistSettings(recallUpdates)
    var modeOpt = modeOptionFor(p.mode) || modeOptionFor(p.cli) || modeOptions[0]
    var targetMode = modeOpt.api
    root.videoMode = targetMode
    root.videoModeName = modeOpt.label
    runCtl(["system", "feature", "auto-tracking", targetMode === "AutoTracking" ? "true" : "false"], "", "mode:track")
    runCtl(["mode", "set", modeOpt.cli], "", "mode:set")
    if ((targetMode === "AutoTracking" || targetMode === "AutoFraming") && isValidFraming(p.framing)) {
      runCtl(["tracking", "style", p.framing], "", "tracking:style")
    } else if (targetMode === "Normal" && root.hasGimbal && p.hasHwPreset) {
      // Recall onboard hardware slot (restores physical gimbal pan/tilt natively)
      runCtl(["preset", "recall", String(slot)], "", "preset:recall")
    }
    var zoom = clampInt(p.zoom, 100, 400)
    if (zoom !== null) {
      root.zoomValue = zoom
      runCtl(["ptz", "zoom", String(zoom)], "", "ptz:zoom")
    }
    if (typeof p.hdr === "boolean" && p.hdr !== root.hdrEnabled) {
      root.hdrEnabled = p.hdr
      runCtl(["system", "feature", "hdr", p.hdr ? "true" : "false"], "", "feature:hdr")
    }
    if (typeof p.mirror === "boolean" && p.mirror !== root.mirrorEnabled) {
      root.mirrorEnabled = p.mirror
      runCtl(["system", "feature", "horizontal-mirror", p.mirror ? "true" : "false"], "", "feature:horizontal-mirror")
    }
    if (typeof p.gestures === "boolean" && p.gestures !== root.gesturesEnabled) {
      root.gesturesEnabled = p.gestures
      runCtl(["system", "feature", "all-gestures", p.gestures ? "true" : "false"], "", "feature:all-gestures")
    }
    var imgArgs = ["image", "set"]
    var imgChanged = false
    var imgFields = [
      ["brightness", "imgBrightness", "--brightness"],
      ["contrast",   "imgContrast",   "--contrast"],
      ["saturation", "imgSaturation", "--saturation"],
      ["sharpness",  "imgSharpness",  "--sharpness"]
    ]
    for (var fi = 0; fi < imgFields.length; fi++) {
      var spec = imgFields[fi]
      var val = clampInt(p[spec[0]], 0, 100)
      if (val !== null && val !== root[spec[1]]) {
        root[spec[1]] = val
        imgArgs.push(spec[2], String(val))
        imgChanged = true
      }
    }
    if (imgChanged) runCtl(imgArgs, "", "img:batch")
    if (isValidAudioMode(p.audioMode) && root.supportsAudioModes && p.audioMode !== root.audioMode) {
      root.audioMode = p.audioMode
      runCtl(["audio", "mode", p.audioMode], "", "audio:mode")
    }
    if (typeof p.aiDenoise === "boolean" && root.supportsAiDenoise && p.aiDenoise !== root.aiDenoiseEnabled) {
      root.aiDenoiseEnabled = p.aiDenoise
      runCtl(["audio", "denoise", p.aiDenoise ? "true" : "false"], "", "audio:denoise")
    }
    flashBanner(presetDisplayName(slot))
  }

  function mapAudioMode(apiMode) {
    if (apiMode === "VoiceFocus") return "voice-focus"
    if (apiMode === "VoiceSuppression") return "voice-suppression"
    if (apiMode === "MusicBalance") return "music-balance"
    if (apiMode === "Original") return "original"
    return "voice-focus"
  }

  function flashBanner(msg) {
    statusBanner = msg
    bannerClearTimer.restart()
  }

  Timer {
    id: bannerClearTimer
    interval: 2200
    onTriggered: root.statusBanner = ""
  }

  // ------------------------------------------------------------- state sync
  property int _stateGen: 0

  function refreshState() {
    if (stateProc.running) return
    stateProc._launchGen = root._stateGen
    stateProc.command = ["bash", "--", root.stateScript, root.deviceArg]
    stateProc.running = true
  }

  Process {
    id: stateProc
    property int _launchGen: 0
    stdout: StdioCollector { id: stateOut }
    onExited: function(exitCode, exitStatus) {
      // Discard stale state reads that started before a newer user command
      if (stateProc._launchGen !== root._stateGen) {
        if (!cmdProc.running && !ptzProc.running) settleRefresh.restart()
        return
      }
      var raw = stateOut.text.trim()
      if (!raw) {
        root.connected = false
        root.privacyMode = false
        root._sawPrivacySleepFlag = false
        root.errorMessage = "Could not query camera state"
        return
      }
      try {
        var data = JSON.parse(raw)
        if (!data.ok) {
          root.connected = false
          root.privacyMode = false
          root._sawPrivacySleepFlag = false
          root.missingCtl = data.missingCtl === true
          root.errorMessage = data.error || "No Insta360 Link camera detected"
          return
        }
        root.connected = true
        root.missingCtl = false
        root.errorMessage = ""
        root.streaming = data.streaming === true

        var info = data.info || {}
        var cam = info.camera || {}
        var caps = cam.capabilities || {}
        var ptz = info.ptz_version || {}

        root.cameraName = root.sanitizeText(cam.name, 64) || "Insta360 Link"
        root.hasGimbal = caps.has_physical_gimbal !== false
        root.supportsAudioModes = caps.support_audio_capture_mode !== false
        root.supportsAiDenoise = caps.support_ai_denoise !== false
        root.supportsPrivacy = caps.support_privacy_mode !== false

        if (info.video_mode) root.videoMode = String(info.video_mode)
        if (info.video_mode_name) root.videoModeName = String(info.video_mode_name)

        if (typeof ptz.zoom === "number" && ptz.zoom >= 100 && ptz.zoom <= 400 && !zoomSlider.dragging) {
          root.zoomValue = ptz.zoom
        }
        if (typeof ptz.pan === "number") root.panAngle = ptz.pan
        if (typeof ptz.tilt === "number") root.tiltAngle = ptz.tilt

        var exts = Array.isArray(info.extend_functions) ? info.extend_functions : null
        var autoTrackBit = false
        if (exts) {
          for (var i = 0; i < exts.length; i++) {
            var pair = exts[i]
            if (!pair || pair.length < 2) continue
            if (pair[0] === "Hdr") root.hdrEnabled = pair[1] === true
            else if (pair[0] === "HorizontalMirror") root.mirrorEnabled = pair[1] === true
            else if (pair[0] === "AllGestures") root.gesturesEnabled = pair[1] === true
            else if (pair[0] === "AutoTracking") autoTrackBit = pair[1] === true
          }
        }

        // UltimatePrivacyMode is a persistent hardware preference, not live sleep state.
        // Infer active privacy sleep from DeviceStatus::PRIVACY_SLEEP when firmware reports
        // it, and clear local lock state whenever a gimbal camera physically wakes up.
        var statusFlags = Array.isArray(info.status_flags) ? info.status_flags : []
        var privacySleepFlag = statusFlags.indexOf("PRIVACY_SLEEP") !== -1
        if (privacySleepFlag) {
          root._sawPrivacySleepFlag = true
          root.privacyMode = true
        } else if (root._sawPrivacySleepFlag) {
          root.privacyMode = false
        } else if (root.hasGimbal && typeof ptz.tilt === "number" && ptz.tilt > root.standbyTiltThreshold) {
          root.privacyMode = false
        }

        // Link 2 Pro reports video_mode="Normal" when idle even with AutoTracking enabled.
        if (root.videoMode === "Normal" && autoTrackBit) {
          root.videoMode = "AutoTracking"
          root.videoModeName = "AI Tracking"
        }

        var audio = data.audio
        if (audio) {
          if (audio.mode) root.audioMode = root.mapAudioMode(String(audio.mode))
          if (typeof audio.denoise === "boolean") root.aiDenoiseEnabled = audio.denoise
        }

        var img = data.image
        if (img) {
          if (typeof img.brightness === "number" && !brightSlider.dragging) root.imgBrightness = img.brightness
          if (typeof img.contrast === "number" && !contrastSlider.dragging) root.imgContrast = img.contrast
          if (typeof img.saturation === "number" && !satSlider.dragging) root.imgSaturation = img.saturation
          if (typeof img.sharpness === "number" && !sharpSlider.dragging) root.imgSharpness = img.sharpness
        }
      } catch (e) {
        root.connected = false
        root.errorMessage = "Invalid response from open-360-link-ctl"
      }
    }
  }

  Component.onCompleted: refreshState()
  onOpenedChanged: {
    if (opened) {
      refreshState()
    } else {
      root.editingPreset = -1
      root.tuneExpanded = false
      stopGimbal()
    }
  }

  Timer {
    id: pollTimer
    interval: root.opened ? 3000 : Math.max(5000, root.pollSeconds * 1000)
    repeat: true
    running: root.opened || root.pollSeconds > 0
    onTriggered: {
      if (!cmdProc.running && !ptzProc.running && !ptzPollProc.running && !zoomSlider.dragging) {
        root.refreshState()
      }
    }
  }

  // Fast lightweight pan/tilt poller while panel is open and camera is live
  Timer {
    id: ptzPollTimer
    interval: 200
    repeat: true
    running: root.opened && root.isLive && root.hasGimbal
    onTriggered: {
      if (!ptzPollProc.running && !cmdProc.running && !stateProc.running && !ptzProc.running) {
        ptzPollProc.command = root.ctlCommand(["info"])
        ptzPollProc.running = true
      }
    }
  }

  Process {
    id: ptzPollProc
    stdout: StdioCollector { id: ptzPollOut }
    onExited: function(exitCode, exitStatus) {
      if (exitCode !== 0) return
      var raw = ptzPollOut.text.trim()
      if (!raw) return
      try {
        var info = JSON.parse(raw)
        var ptz = info.ptz_version
        if (ptz) {
          if (typeof ptz.pan === "number") root.panAngle = ptz.pan
          if (typeof ptz.tilt === "number") {
            root.tiltAngle = ptz.tilt
            if (root.hasGimbal && ptz.tilt > root.standbyTiltThreshold && root.privacyMode) {
              root.privacyMode = false
            }
          }
        }
      } catch (e) {}
    }
  }

  // -------------------------------------------------------- command queue
  readonly property int maxCmdQueue: 16
  property var _cmdQueue: []
  property bool _privacyPending: false

  function ctlCommand(subArgs) {
    var cmd = ["timeout", "5", "open-360-link-ctl", "--json"]
    if (root.deviceArg !== "") {
      cmd.push("--device=" + root.deviceArg)
    }
    for (var i = 0; i < subArgs.length; i++) cmd.push(String(subArgs[i]))
    return cmd
  }

  function runCtl(subArgs, bannerText, coalesceKey, onDone) {
    root._stateGen += 1
    var entry = {
      cmd: ctlCommand(subArgs),
      banner: bannerText || "",
      key: coalesceKey || "",
      onDone: typeof onDone === "function" ? onDone : null
    }
    if (entry.key !== "") {
      for (var i = _cmdQueue.length - 1; i >= 0; i--) {
        if (_cmdQueue[i].key === entry.key) {
          _cmdQueue[i] = entry
          _drainQueue()
          return
        }
      }
    }
    while (_cmdQueue.length >= maxCmdQueue) {
      var dropIdx = 0
      for (var j = 0; j < _cmdQueue.length; j++) {
        if (_cmdQueue[j].key !== "privacy:set") {
          dropIdx = j
          break
        }
      }
      var dropped = _cmdQueue.splice(dropIdx, 1)[0]
      if (dropped && dropped.onDone) dropped.onDone(false)
    }
    _cmdQueue.push(entry)
    _drainQueue()
  }

  function _drainQueue() {
    if (cmdProc.running || _cmdQueue.length === 0) return
    var next = _cmdQueue.shift()
    root.busy = true
    cmdProc._banner = next.banner
    cmdProc._onDone = next.onDone
    cmdProc.command = next.cmd
    cmdProc.running = true
  }

  Process {
    id: cmdProc
    property string _banner: ""
    property var _onDone: null
    stdout: StdioCollector { id: cmdOut }
    onExited: function(exitCode, exitStatus) {
      root.busy = false
      var ok = exitCode === 0
      var cb = cmdProc._onDone
      cmdProc._onDone = null
      if (!ok) {
        root.flashBanner("Command failed")
      } else if (cmdProc._banner !== "") {
        root.flashBanner(cmdProc._banner)
      }
      if (typeof cb === "function") cb(ok)
      if (root._cmdQueue.length > 0) {
        root._drainQueue()
      } else {
        settleRefresh.restart()
      }
    }
  }

  Timer {
    id: settleRefresh
    interval: 280
    onTriggered: {
      if (!cmdProc.running && !ptzProc.running) root.refreshState()
      else settleRefresh.restart()
    }
  }

  // ------------------------------------------------------- gimbal joystick
  property bool _ptzMoving: false
  property var _pendingPtz: null

  function sendGimbalMove(panDir, panSpeed, tiltDir, tiltSpeed) {
    if (!root.connected || root.privacyMode || !root.hasGimbal || root.standby) return
    if (panSpeed > 0 || tiltSpeed > 0) root.clearActivePreset()
    var args = [
      "ptz", "move",
      "--pan-dir", String(panDir),
      "--pan-speed", String(panSpeed),
      "--tilt-dir", String(tiltDir),
      "--tilt-speed", String(tiltSpeed)
    ]
    _ptzMoving = (panSpeed > 0 || tiltSpeed > 0)
    _dispatchPtz(args)
  }

  function stopGimbal() {
    if (!_ptzMoving && !_pendingPtz) return
    _ptzMoving = false
    _pendingPtz = null
    _dispatchPtz(["ptz", "stop"])
    settleRefresh.restart()
  }

  function _dispatchPtz(args) {
    if (ptzProc.running) {
      _pendingPtz = args
      return
    }
    ptzProc.command = ctlCommand(args)
    ptzProc.running = true
  }

  Process {
    id: ptzProc
    onExited: function(exitCode, exitStatus) {
      if (root._pendingPtz !== null) {
        var next = root._pendingPtz
        root._pendingPtz = null
        ptzProc.command = root.ctlCommand(next)
        ptzProc.running = true
      }
    }
  }

  function nudgeGimbal(dx, dy) {
    if (root.standby) {
      flashBanner("Start a video stream to move gimbal")
      return
    }
    // Normal: aim lens (pan -dx, tilt +dy). AI Track: move face in frame (opposite of lens).
    var pDir = root.trackingActive ? dx : -dx
    var tDir = root.trackingActive ? -dy : dy
    sendGimbalMove(pDir, dx !== 0 ? 5 : 0, tDir, dy !== 0 ? 5 : 0)
    nudgeStopTimer.restart()
  }

  Timer {
    id: nudgeStopTimer
    interval: 220
    onTriggered: root.stopGimbal()
  }

  // --------------------------------------------------------------- actions
  function reengageAutoFraming(bannerText) {
    // Manual UVC zoom overrides Auto Framing's automatic crop; bouncing through
    // Normal and resetting manual zoom hands framing zoom back to firmware.
    root.zoomValue = 100
    runCtl(["mode", "set", "normal"], "", "mode:bounce")
    runCtl(["ptz", "zoom", "100"], "", "ptz:zoom")
    runCtl(["mode", "set", "auto-framing"], bannerText || "Auto Frame reset", "mode:set")
  }

  function setMode(opt) {
    if (!root.connected || root.privacyMode) return
    if (root.standby && opt.requiresStream) {
      flashBanner("Start a video stream to use " + opt.label)
      return
    }
    if (root.videoMode === opt.api) {
      if (opt.api === "AutoFraming") reengageAutoFraming("Auto Frame reset")
      return
    }
    root.clearActivePreset()
    root.videoMode = opt.api
    root.videoModeName = opt.label
    runCtl(["system", "feature", "auto-tracking", opt.api === "AutoTracking" ? "true" : "false"], "", "mode:track")
    runCtl(["mode", "set", opt.cli], opt.label, "mode:set")
  }

  function toggleDeskView() {
    if (!root.connected || root.privacyMode) return
    var target = root.videoMode === "DeskView" ? modeOptions[0] : modeOptions[2]
    setMode(target)
  }

  function setFraming(style) {
    if (!root.connected || root.privacyMode || !isValidFraming(style)) return
    if (root.framingStyle !== style) {
      persistSettings({ framingStyle: style, activePreset: -1 })
    }
    runCtl(["tracking", "style", style], "Framing: " + style.replace("-", " "), "tracking:style")
  }

  // Live throttled zoom while dragging the slider
  property int _pendingZoom: -1

  function queueLiveZoom(val) {
    if (!root.connected || root.privacyMode) return
    var clamped = Math.max(100, Math.min(400, Math.round(val)))
    if (clamped === root.zoomValue && _pendingZoom < 0) return
    root.clearActivePreset()
    root.zoomValue = clamped
    _pendingZoom = clamped
    if (!zoomThrottle.running) zoomThrottle.start()
  }

  Timer {
    id: zoomThrottle
    interval: 60
    onTriggered: {
      if (root._pendingZoom >= 100 && !cmdProc.running) {
        var v = root._pendingZoom
        root._pendingZoom = -1
        root.runCtl(["ptz", "zoom", String(v)], "", "ptz:zoom")
      } else if (root._pendingZoom >= 100) {
        zoomThrottle.restart()
      }
    }
  }

  function setZoom(val) {
    if (!root.connected || root.privacyMode) return
    var clamped = Math.max(100, Math.min(400, Math.round(val)))
    var hadPending = _pendingZoom >= 100
    _pendingZoom = -1
    zoomThrottle.stop()
    if (clamped === root.zoomValue && !hadPending) return
    root.clearActivePreset()
    root.zoomValue = clamped
    runCtl(["ptz", "zoom", String(clamped)], "", "ptz:zoom")
  }

  function stepZoom(delta) {
    setZoom(root.zoomValue + delta)
  }

  function centerGimbal() {
    if (!root.connected || root.privacyMode || !root.hasGimbal) return
    if (root.standby) {
      flashBanner("Start a video stream to move gimbal")
      return
    }
    if (root.trackingActive) {
      runCtl(["ptz", "reset-bias"], root.videoMode === "AutoFraming" ? "" : "Framing centered", "ptz:center")
      if (root.videoMode === "AutoFraming") {
        reengageAutoFraming("Framing reset")
      }
    } else {
      if (Math.abs(root.panAngle) > root.centerDeadzoneTenths || Math.abs(root.tiltAngle) > root.centerDeadzoneTenths) {
        root.clearActivePreset()
      }
      runCtl(["ptz", "set", "--pan", "0", "--tilt", "0"], "Gimbal centered", "ptz:center")
    }
  }

  function togglePrivacy() {
    if (!root.connected || !root.supportsPrivacy || root._privacyPending) return
    var next = !root.privacyMode
    var val = next ? "true" : "false"
    root._privacyPending = true
    runCtl(
      ["system", "privacy", val],
      next ? "Privacy lock" : "Privacy unlocked",
      "privacy:set",
      function(ok) {
        root._privacyPending = false
        if (!ok) return
        root.privacyMode = next
        if (!next && root.videoMode !== "Normal") {
          if (root.videoMode === "AutoTracking") {
            runCtl(["system", "feature", "auto-tracking", "true"], "", "mode:track")
          }
          runCtl(["mode", "set", modeCliFor(root.videoMode)], "", "mode:set")
          if (root.trackingActive && isValidFraming(root.framingStyle)) {
            runCtl(["tracking", "style", root.framingStyle], "", "tracking:style")
          }
        }
      }
    )
  }

  function toggleFeature(cliName, propName, label) {
    if (!root.connected || root.privacyMode) return
    root.clearActivePreset()
    var next = !root[propName]
    root[propName] = next
    runCtl(["system", "feature", cliName, next ? "true" : "false"], label + (next ? " on" : " off"), "feature:" + cliName)
  }

  function toggleAiDenoise() {
    if (!root.connected || root.privacyMode || !root.supportsAiDenoise) return
    root.clearActivePreset()
    var next = !root.aiDenoiseEnabled
    root.aiDenoiseEnabled = next
    runCtl(["audio", "denoise", next ? "true" : "false"], "AI denoise " + (next ? "on" : "off"), "audio:denoise")
  }

  function setAudioMode(mode) {
    if (!root.connected || root.privacyMode || !root.supportsAudioModes || !isValidAudioMode(mode)) return
    if (root.standby) {
      flashBanner("Start a video stream to change audio mode")
      return
    }
    if (root.audioMode === mode) return
    root.clearActivePreset()
    root.audioMode = mode
    runCtl(["audio", "mode", mode], "Mic: " + mode.replace("-", " "), "audio:mode")
  }

  function resetImageTuning() {
    if (!root.connected || root.privacyMode || !root.imageTuned) return
    root.clearActivePreset()
    root.imgBrightness = 50
    root.imgContrast = 50
    root.imgSaturation = 50
    root.imgSharpness = 50
    runCtl([
      "image", "set",
      "--filter", "none",
      "--brightness", "50",
      "--contrast", "50",
      "--saturation", "50",
      "--sharpness", "50"
    ], "Image reset", "img:reset")
  }

  // Live throttled image parameter tuning
  property var _pendingImg: null

  function queueLiveImageParam(flag, propName, val) {
    if (!root.connected || root.privacyMode) return
    var clamped = Math.max(0, Math.min(100, Math.round(val)))
    if (root[propName] === clamped && (_pendingImg === null || _pendingImg.flag !== flag)) return
    root.clearActivePreset()
    root[propName] = clamped
    _pendingImg = { flag: flag, value: clamped }
    if (!imgThrottle.running) imgThrottle.start()
  }

  Timer {
    id: imgThrottle
    interval: 70
    onTriggered: {
      if (root._pendingImg !== null && !cmdProc.running) {
        var req = root._pendingImg
        root._pendingImg = null
        root.runCtl(["image", "set", req.flag, String(req.value)], "", "img:" + req.flag)
      } else if (root._pendingImg !== null) {
        imgThrottle.restart()
      }
    }
  }

  function setImageParam(flag, propName, val) {
    if (!root.connected || root.privacyMode) return
    var clamped = Math.max(0, Math.min(100, Math.round(val)))
    var hadPending = _pendingImg !== null && _pendingImg.flag === flag
    _pendingImg = null
    imgThrottle.stop()
    if (root[propName] === clamped && !hadPending) return
    root.clearActivePreset()
    root[propName] = clamped
    runCtl(["image", "set", flag, String(clamped)], "", "img:" + flag)
  }

  // ------------------------------------------------------------------- bar
  readonly property string barGlyph: {
    if (!root.connected || root.privacyMode) return "󰗟"
    for (var i = 0; i < root.modeOptions.length; i++) {
      if (root.modeOptions[i].api === root.videoMode) return root.modeOptions[i].icon
    }
    return "󰖠"
  }

  readonly property string barTooltip: {
    if (root.missingCtl) return "Insta360 Link · open-360-link-ctl missing"
    if (!root.connected) return "Insta360 Link · disconnected"
    if (root.privacyMode) return root.cameraName + " · Privacy lock"
    if (root.standby) return root.cameraName + " · Standby (" + root.videoModeName + ")"
    return root.cameraName + " · Live · " + root.videoModeName + " · " + root.zoomLabel
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barGlyph
    active: root.isLive
    tooltipText: root.barTooltip
    opacity: !root.connected ? 0.4 : (root.privacyMode ? 0.5 : (root.standby ? 0.72 : 1.0))
    Behavior on opacity { NumberAnimation { duration: 150 } }
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) root.toggle()
      else if (mouseButton === Qt.MiddleButton) root.togglePrivacy()
      else if (mouseButton === Qt.RightButton) root.toggleDeskView()
    }
  }

  // ----------------------------------------------------------------- panel
  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(376))
    contentHeight: panel.fittedContentHeight(contentCol.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: presetNameInput.activeFocus
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        if (root.connected && !root.privacyMode && root.hasGimbal && (dx !== 0 || dy !== 0)) {
          root.nudgeGimbal(dx, dy)
        }
      }
      onTextKey: function(t) {
        if (t === "p") {
          root.togglePrivacy()
          return
        }
        if (root.privacyMode) return
        if (t >= "1" && t <= "6") {
          var idx = parseInt(t, 10) - 1
          if (idx >= 0 && idx < root.modeOptions.length) root.setMode(root.modeOptions[idx])
        } else if (t === "c" || t === "r") root.centerGimbal()
        else if (t === "d") root.toggleFeature("hdr", "hdrEnabled", "HDR")
        else if (t === "m") root.toggleFeature("horizontal-mirror", "mirrorEnabled", "Mirror")
        else if (t === "g") root.toggleFeature("all-gestures", "gesturesEnabled", "Gestures")
        else if (t === "n") root.toggleAiDenoise()
        else if (t === "+" || t === "=") root.stepZoom(5)
        else if (t === "-") root.stepZoom(-5)
      }

      Column {
        id: contentCol
        width: parent.width
        spacing: Style.space(12)

        // ------------------------------------------------------------- hero
        PanelHero {
          width: parent.width
          foreground: root.fg
          fontFamily: root.fontFamily
          title: root.cameraName
          meta: {
            if (root.statusBanner !== "") return root.statusBanner
            if (root.missingCtl) return "Backend missing"
            if (!root.connected) return "Disconnected"
            if (root.privacyMode) return "Privacy lock"
            if (root.standby) return "Standby · " + root.videoModeName
            return "Live · " + root.videoModeName
          }
          iconOpacity: root.isLive ? 1.0 : 0.45
          iconComponent: Component {
            Text {
              text: root.barGlyph
              textFormat: Text.PlainText
              color: root.isLive ? root.accent : root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
            }
          }
          trailingControl: Component {
            ToggleSwitch {
              id: privacySwitch
              visible: root.connected && root.supportsPrivacy
              checked: !root.privacyMode
              busy: root.busy || root._privacyPending
              foreground: root.fg
              accent: root.accent
              onToggled: root.togglePrivacy()

              PanelToolTip {
                visible: privacySwitch.containsMouse
                text: root.privacyMode ? "Unlock privacy sleep (p)" : "Lock privacy sleep (p)"
                fontFamily: root.fontFamily
              }
            }
          }
        }

        // ------------------------------------------------ disconnected view
        BorderSurface {
          visible: !root.connected
          width: parent.width
          implicitHeight: emptyCol.implicitHeight + Style.space(24)
          radius: Style.cornerRadius
          color: Style.normalFillFor(root.fg, root.accent)
          borderSpec: Border.controlSpec("normal", root.fg, root.accent)

          Column {
            id: emptyCol
            anchors.centerIn: parent
            width: parent.width - Style.space(24)
            spacing: Style.space(8)

            Text {
              width: parent.width
              text: root.errorMessage !== "" ? root.errorMessage : "Connect an Insta360 Link webcam to begin."
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              horizontalAlignment: Text.AlignHCenter
              wrapMode: Text.WordWrap
            }

            Button {
              anchors.horizontalCenter: parent.horizontalCenter
              text: "Retry"
              iconText: "󰑐"
              bordered: true
              foreground: root.fg
              accent: root.accent
              fontFamily: root.fontFamily
              onClicked: root.refreshState()
            }
          }
        }

        // --------------------------------------------------- active controls
        Column {
          visible: root.connected
          enabled: !root.privacyMode
          width: parent.width
          spacing: Style.space(12)
          opacity: root.privacyMode ? 0.55 : 1.0
          Behavior on opacity { NumberAnimation { duration: 150 } }

          PanelSeparator { foreground: root.fg }

          // ---------------------------------------------------------- modes
          Column {
            width: parent.width
            spacing: Style.space(8)

            PanelSectionHeader {
              text: "Mode"
              foreground: root.fg
              fontFamily: root.fontFamily
            }

            Grid {
              width: parent.width
              columns: 3
              columnSpacing: Style.space(6)
              rowSpacing: Style.space(6)

              Repeater {
                model: root.modeOptions

                Button {
                  required property var modelData
                  readonly property bool standbyLocked: root.standby && modelData.requiresStream
                  width: Math.floor((parent.width - parent.columnSpacing * 2) / 3)
                  text: modelData.label
                  iconText: modelData.icon
                  tooltipText: standbyLocked
                    ? (modelData.label + " · Requires an active video stream")
                    : (modelData.label + " (" + modelData.key + ")")
                  selected: !root.privacyMode && root.videoMode === modelData.api
                  opacity: standbyLocked ? 0.45 : 1.0
                  bordered: true
                  foreground: root.fg
                  accent: root.accent
                  fontFamily: root.fontFamily
                  fontSize: Style.font.caption
                  iconSize: Style.font.body
                  horizontalPadding: Style.space(6)
                  verticalPadding: Style.space(6)
                  onClicked: root.setMode(modelData)
                }
              }
            }

            // Framing row appears when AI Tracking / Auto Framing is active
            Column {
              visible: root.trackingActive
              width: parent.width
              spacing: Style.space(4)
              topPadding: Style.space(2)

              Text {
                text: "Framing"
                textFormat: Text.PlainText
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }

              ButtonGroup {
                options: root.framingOptions
                value: root.framingStyle
                foreground: root.fg
                background: root.bg
                accent: root.accent
                fontFamily: root.fontFamily
                fontSize: Style.font.caption
                focusable: false
                onChanged: function(v) { root.setFraming(v) }
              }
            }
          }

          PanelSeparator { foreground: root.fg }

          // -------------------------------------------------- gimbal & zoom
          Column {
            width: parent.width
            spacing: Style.space(8)

            Row {
              width: parent.width

              PanelSectionHeader {
                id: gimbalSectionHdr
                text: !root.hasGimbal ? "Zoom" : (root.trackingActive ? "Framing bias & zoom" : "Gimbal & zoom")
                foreground: root.fg
                fontFamily: root.fontFamily
                anchors.verticalCenter: parent.verticalCenter
              }

              Item { width: Math.max(0, parent.width - gimbalSectionHdr.implicitWidth - zoomReadout.implicitWidth); height: 1 }

              Text {
                id: zoomReadout
                text: root.formatZoom(zoomSlider.liveValue)
                textFormat: Text.PlainText
                color: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Row {
              width: parent.width
              spacing: Style.space(12)

              // 2D gimbal joystick (with sticky framing bias indicator in AI Track / Auto Frame)
              BorderSurface {
                id: joyPad
                visible: root.hasGimbal
                width: Style.space(104)
                height: Style.space(104)
                radius: Style.cornerRadius
                opacity: root.standby ? 0.45 : 1.0
                color: Style.normalFillFor(root.fg, root.accent)
                borderSpec: Border.controlSpec((!root.standby && joyArea.pressed) ? "selected" : (joyArea.containsMouse ? "hover-cursor" : "normal"), root.fg, root.accent)

                property real normX: 0
                property real normY: 0
                readonly property bool hasHwOffset: root.isLive
                  && (Math.abs(root.panAngle) > root.centerDeadzoneTenths || Math.abs(root.tiltAngle) > root.centerDeadzoneTenths)

                // Subtle crosshair lines (Normal) / rule-of-thirds grid (AI Track / Auto Frame)
                Rectangle {
                  visible: !root.trackingActive
                  anchors.centerIn: parent
                  width: parent.width - Style.space(38)
                  height: 1
                  color: Util.alpha(root.fg, 0.14)
                }
                Rectangle {
                  visible: !root.trackingActive
                  anchors.centerIn: parent
                  width: 1
                  height: parent.height - Style.space(38)
                  color: Util.alpha(root.fg, 0.14)
                }
                Repeater {
                  model: root.trackingActive ? 4 : 0
                  Rectangle {
                    required property int index
                    readonly property bool vertical: index < 2
                    readonly property real at: (index % 2 + 1) / 3
                    x: vertical ? Math.round(joyPad.width * at) : Style.space(16)
                    y: vertical ? Style.space(16) : Math.round(joyPad.height * at)
                    width: vertical ? 1 : (joyPad.width - Style.space(32))
                    height: vertical ? (joyPad.height - Style.space(32)) : 1
                    color: Util.alpha(root.fg, 0.12)
                  }
                }

                // Directional chevrons
                Text { anchors.top: parent.top; anchors.topMargin: Style.space(4); anchors.horizontalCenter: parent.horizontalCenter; text: "󰅃"; color: Util.alpha(root.fg, 0.32); font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                Text { anchors.bottom: parent.bottom; anchors.bottomMargin: Style.space(4); anchors.horizontalCenter: parent.horizontalCenter; text: "󰅀"; color: Util.alpha(root.fg, 0.32); font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                Text { anchors.left: parent.left; anchors.leftMargin: Style.space(4); anchors.verticalCenter: parent.verticalCenter; text: "󰅁"; color: Util.alpha(root.fg, 0.32); font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                Text { anchors.right: parent.right; anchors.rightMargin: Style.space(4); anchors.verticalCenter: parent.verticalCenter; text: "󰅂"; color: Util.alpha(root.fg, 0.32); font.family: root.fontFamily; font.pixelSize: Style.font.caption }

                // Draggable velocity puck
                Rectangle {
                  id: puck
                  width: Style.space(20)
                  height: width
                  radius: width / 2
                  color: joyArea.pressed ? root.accent : Util.alpha(root.fg, 0.9)
                  border.width: 2
                  border.color: joyArea.pressed ? Util.alpha(root.fg, 0.35) : Util.alpha(root.bg, 0.6)
                  x: (joyPad.width - width) / 2 + joyPad.normX * (joyPad.width / 2 - width / 2 - Style.space(8))
                  y: (joyPad.height - height) / 2 + joyPad.normY * (joyPad.height / 2 - height / 2 - Style.space(8))
                  scale: joyArea.pressed ? 1.15 : 1.0

                  Behavior on x { enabled: !joyArea.pressed; NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
                  Behavior on y { enabled: !joyArea.pressed; NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
                  Behavior on scale { NumberAnimation { duration: 100 } }
                  Behavior on color { ColorAnimation { duration: 100 } }
                }

                // Live hardware gimbal angle indicator (drawn above puck so small offsets stay visible)
                Rectangle {
                  id: biasDot
                  visible: joyPad.hasHwOffset
                  width: Style.space(9)
                  height: width
                  radius: width / 2
                  color: root.accent
                  border.width: 1.5
                  border.color: root.bg
                  x: (joyPad.width - width) / 2 + root.hwDotX * (joyPad.width / 2 - width / 2 - Style.space(12))
                  y: (joyPad.height - height) / 2 + root.hwDotY * (joyPad.height / 2 - height / 2 - Style.space(12))
                  Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.Linear } }
                  Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.Linear } }
                }

                Timer {
                  id: joyThrottle
                  interval: 85
                  repeat: true
                  running: joyArea.pressed && !root.standby
                  onTriggered: joyArea.emitVector()
                }

                MouseArea {
                  id: joyArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: root.standby ? Qt.ArrowCursor : (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor)

                  function updateFromPoint(mx, my) {
                    var cx = joyPad.width / 2
                    var cy = joyPad.height / 2
                    var maxR = Math.max(1, cx - puck.width / 2 - Style.space(8))
                    var dx = (mx - cx) / maxR
                    var dy = (my - cy) / maxR
                    var dist = Math.sqrt(dx * dx + dy * dy)
                    if (dist > 1) { dx /= dist; dy /= dist }
                    joyPad.normX = dx
                    joyPad.normY = dy
                  }

                  function emitVector() {
                    var dead = 0.18
                    // Normal: aim the lens. AI Track: move your face in the frame (opposite lens direction).
                    var panDir = Math.abs(joyPad.normX) < dead ? 0 : (joyPad.normX > 0 ? (root.trackingActive ? 1 : -1) : (root.trackingActive ? -1 : 1))
                    var tiltDir = Math.abs(joyPad.normY) < dead ? 0 : (joyPad.normY > 0 ? (root.trackingActive ? -1 : 1) : (root.trackingActive ? 1 : -1))
                    var panSpeed = panDir === 0 ? 0 : Math.max(1, Math.min(10, Math.round(Math.abs(joyPad.normX) * 9)))
                    var tiltSpeed = tiltDir === 0 ? 0 : Math.max(1, Math.min(10, Math.round(Math.abs(joyPad.normY) * 9)))
                    root.sendGimbalMove(panDir, panSpeed, tiltDir, tiltSpeed)
                  }

                  onPressed: function(mouse) {
                    if (root.standby) {
                      root.flashBanner("Start a video stream to move gimbal")
                      return
                    }
                    updateFromPoint(mouse.x, mouse.y)
                    emitVector()
                  }
                  onPositionChanged: function(mouse) {
                    if (!pressed || root.standby) return
                    updateFromPoint(mouse.x, mouse.y)
                  }
                  onReleased: {
                    joyPad.normX = 0
                    joyPad.normY = 0
                    root.stopGimbal()
                  }
                  onDoubleClicked: root.centerGimbal()
                }

                PanelToolTip {
                  visible: joyArea.containsMouse && !joyArea.pressed
                  text: root.standby
                    ? "Gimbal parked in standby · Start a video stream to move"
                    : (root.trackingActive
                      ? ("Pan " + (-root.panAngle / 10).toFixed(0) + "° · Tilt " + (root.tiltAngle / 10).toFixed(0) + "° · Drag to shift tracking bias · Double-click to reset")
                      : ("Pan " + (-root.panAngle / 10).toFixed(0) + "° · Tilt " + (root.tiltAngle / 10).toFixed(0) + "° · Drag to move · Double-click to center"))
                  fontFamily: root.fontFamily
                }
              }

              // Right column: Zoom slider + quick stops + Center button
              Column {
                width: root.hasGimbal ? (parent.width - joyPad.width - parent.spacing) : parent.width
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(8)

                PanelSlider {
                  id: zoomSlider
                  width: parent.width
                  bar: root.bar
                  minimum: 100
                  maximum: 400
                  step: 5
                  integer: true
                  tickCount: 4
                  value: root.zoomValue
                  fillColor: root.accent
                  onMoved: function(v) { root.queueLiveZoom(v) }
                  onReleased: function(v) { root.setZoom(v) }
                  onRightClicked: root.setZoom(100)
                }

                Row {
                  width: parent.width
                  spacing: Style.space(4)

                  Repeater {
                    model: root.zoomPresets

                    Button {
                      required property int modelData
                      width: Math.floor((parent.width - parent.spacing * 3) / 4)
                      text: (modelData / 100).toFixed(modelData % 100 === 0 ? 0 : 1) + "×"
                      selected: Math.abs(root.zoomValue - modelData) <= 2
                      bordered: true
                      foreground: root.fg
                      accent: root.accent
                      fontFamily: root.fontFamily
                      fontSize: Style.font.caption
                      horizontalPadding: Style.space(4)
                      verticalPadding: Style.space(4)
                      onClicked: root.setZoom(modelData)
                    }
                  }
                }

                Button {
                  visible: root.hasGimbal
                  width: parent.width
                  text: root.trackingActive ? "Reset Bias" : "Center Gimbal"
                  iconText: "󰆤"
                  tooltipText: root.standby
                    ? "Gimbal parked in standby · Start a video stream to move"
                    : (root.trackingActive ? "Reset AI tracking bias to center (c)" : "Reset gimbal to home (c)")
                  opacity: root.standby ? 0.45 : 1.0
                  bordered: true
                  foreground: root.fg
                  accent: root.accent
                  fontFamily: root.fontFamily
                  fontSize: Style.font.caption
                  iconSize: Style.font.body
                  verticalPadding: Style.space(5)
                  onClicked: root.centerGimbal()
                }
              }
            }
          }

          PanelSeparator { foreground: root.fg }

          // -------------------------------------------------------- presets
          Column {
            width: parent.width
            spacing: Style.space(8)

            Row {
              width: parent.width

              PanelSectionHeader {
                id: presetsSectionHdr
                text: "Presets"
                foreground: root.fg
                fontFamily: root.fontFamily
                anchors.verticalCenter: parent.verticalCenter
              }

              Item { width: Math.max(0, parent.width - presetsSectionHdr.implicitWidth - presetHint.implicitWidth); height: 1 }

              Text {
                id: presetHint
                text: "Right-click to edit"
                textFormat: Text.PlainText
                color: Util.alpha(root.fg, 0.42)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Row {
              width: parent.width
              spacing: Style.space(6)

              Repeater {
                model: 4

                Button {
                  required property int index
                  readonly property var presetData: root.savedPresets[index]
                  readonly property bool hasData: presetData !== null && presetData !== undefined
                  width: Math.floor((parent.width - parent.spacing * 3) / 4)
                  text: root.presetDisplayName(index)
                  tooltipText: hasData
                    ? (presetData.label + " · " + ((presetData.zoom || 100) / 100).toFixed(1) + "×")
                    : ("Empty · Click to save")
                  selected: (hasData && root.activePreset === index) || root.editingPreset === index
                  opacity: hasData || root.editingPreset === index ? 1.0 : 0.55
                  bordered: true
                  foreground: root.fg
                  accent: root.accent
                  fontFamily: root.fontFamily
                  fontSize: Style.font.caption
                  horizontalPadding: Style.space(4)
                  verticalPadding: Style.space(5)
                  onClicked: root.recallPreset(index)
                  onRightClicked: root.openPresetEditor(index)
                }
              }
            }

            // Inline rename / save / clear bar on right-click
            Row {
              visible: root.editingPreset >= 0
              width: parent.width
              spacing: Style.space(6)

              TextField {
                id: presetNameInput
                width: parent.width - savePresetBtn.implicitWidth - clearPresetBtn.implicitWidth - parent.spacing * 2
                maximumLength: 32
                placeholderText: root.editingPreset >= 0 ? ("Name P" + (root.editingPreset + 1) + "...") : ""
                foreground: root.fg
                accent: root.accent
                font.pixelSize: Style.font.caption
                verticalPadding: Style.space(4)
                Keys.onReturnPressed: root.savePreset(root.editingPreset, text)
                Keys.onEnterPressed: root.savePreset(root.editingPreset, text)
                Keys.onEscapePressed: {
                  root.editingPreset = -1
                  keyCatcher.forceActiveFocus()
                }
              }

              Button {
                id: savePresetBtn
                text: "Save"
                bordered: true
                selected: true
                foreground: root.fg
                accent: root.accent
                fontFamily: root.fontFamily
                fontSize: Style.font.caption
                verticalPadding: Style.space(5)
                onClicked: root.savePreset(root.editingPreset, presetNameInput.text)
              }

              PanelActionButton {
                id: clearPresetBtn
                anchors.verticalCenter: parent.verticalCenter
                iconText: "󰆴"
                tooltipText: "Clear preset slot"
                foreground: root.fg
                hoverColor: Commons.Color.urgent
                fontFamily: root.fontFamily
                enabled: root.editingPreset >= 0 && root.savedPresets[root.editingPreset] !== null
                onClicked: root.clearPreset(root.editingPreset)
              }
            }
          }

          PanelSeparator { foreground: root.fg }

          // ---------------------------------------------------------- image
          Column {
            width: parent.width
            spacing: Style.space(8)

            Row {
              width: parent.width
              spacing: Style.space(6)

              PanelSectionHeader {
                id: imgSectionHdr
                text: "Image"
                foreground: root.fg
                fontFamily: root.fontFamily
                anchors.verticalCenter: parent.verticalCenter
              }

              Item {
                width: Math.max(0, parent.width - imgSectionHdr.implicitWidth - (resetImgBtn.visible ? resetImgBtn.implicitWidth + parent.spacing : 0) - tuneBtn.implicitWidth - parent.spacing)
                height: 1
              }

              PanelActionButton {
                id: resetImgBtn
                visible: root.tuneExpanded && root.imageTuned
                anchors.verticalCenter: parent.verticalCenter
                iconText: "󰑐"
                tooltipText: "Reset brightness, contrast, saturation & sharpness to 50"
                foreground: root.fg
                fontFamily: root.fontFamily
                fontSize: Style.font.caption
                size: Style.space(22)
                onClicked: root.resetImageTuning()
              }

              PanelActionButton {
                id: tuneBtn
                anchors.verticalCenter: parent.verticalCenter
                iconText: "󰘮"
                tooltipText: root.tuneExpanded ? "Hide image sliders" : "Tune brightness, contrast, saturation & sharpness"
                foreground: root.tuneExpanded || root.imageTuned ? root.accent : root.fg
                fontFamily: root.fontFamily
                fontSize: Style.font.body
                size: Style.space(22)
                onClicked: root.tuneExpanded = !root.tuneExpanded
              }
            }

            Row {
              width: parent.width
              spacing: Style.space(6)

              Repeater {
                model: [
                  { label: "HDR",      cli: "hdr",               prop: "hdrEnabled",      tip: "Toggle HDR (d)" },
                  { label: "Mirror",   cli: "horizontal-mirror", prop: "mirrorEnabled",   tip: "Horizontal mirror (m)" },
                  { label: "Gestures", cli: "all-gestures",      prop: "gesturesEnabled", tip: "Hand gestures (g)" }
                ]

                Button {
                  required property var modelData
                  width: Math.floor((parent.width - parent.spacing * 2) / 3)
                  text: modelData.label
                  tooltipText: modelData.tip
                  selected: root[modelData.prop] === true
                  bordered: true
                  foreground: root.fg
                  accent: root.accent
                  fontFamily: root.fontFamily
                  fontSize: Style.font.caption
                  horizontalPadding: Style.space(4)
                  verticalPadding: Style.space(5)
                  onClicked: root.toggleFeature(modelData.cli, modelData.prop, modelData.label)
                }
              }
            }

            // Collapsible neutral hardware image sliders
            Column {
              visible: root.tuneExpanded
              width: parent.width
              spacing: Style.space(4)
              topPadding: Style.space(2)

              ImageSliderRow { id: brightSlider;   label: "Brightness"; flag: "--brightness"; propName: "imgBrightness"; value: root.imgBrightness }
              ImageSliderRow { id: contrastSlider; label: "Contrast";   flag: "--contrast";   propName: "imgContrast";   value: root.imgContrast }
              ImageSliderRow { id: satSlider;      label: "Saturation"; flag: "--saturation"; propName: "imgSaturation"; value: root.imgSaturation }
              ImageSliderRow { id: sharpSlider;    label: "Sharpness";  flag: "--sharpness";  propName: "imgSharpness";  value: root.imgSharpness }
            }
          }

          PanelSeparator {
            visible: root.supportsAudioModes || root.supportsAiDenoise
            foreground: root.fg
          }

          // ---------------------------------------------------------- audio
          Column {
            visible: root.supportsAudioModes || root.supportsAiDenoise
            width: parent.width
            spacing: Style.space(8)

            Row {
              width: parent.width

              PanelSectionHeader {
                id: audioSectionHdr
                text: "Audio"
                foreground: root.fg
                fontFamily: root.fontFamily
                anchors.verticalCenter: parent.verticalCenter
              }

              Item {
                width: Math.max(0, parent.width - audioSectionHdr.implicitWidth - (denoiseRow.visible ? denoiseRow.implicitWidth : 0))
                height: 1
              }

              Row {
                id: denoiseRow
                visible: root.supportsAiDenoise
                spacing: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter

                Text {
                  text: "AI Denoise"
                  textFormat: Text.PlainText
                  color: root.aiDenoiseEnabled ? root.fg : root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  anchors.verticalCenter: parent.verticalCenter
                }

                ToggleSwitch {
                  id: denoiseSwitch
                  checked: root.aiDenoiseEnabled
                  busy: root.busy
                  trackHeight: Style.space(18)
                  cursorRing: false
                  foreground: root.fg
                  accent: root.accent
                  anchors.verticalCenter: parent.verticalCenter
                  onToggled: root.toggleAiDenoise()

                  PanelToolTip {
                    visible: denoiseSwitch.containsMouse
                    text: root.aiDenoiseEnabled ? "AI mic noise reduction on (n)" : "AI mic noise reduction off (n)"
                    fontFamily: root.fontFamily
                  }
                }
              }
            }

            Row {
              visible: root.supportsAudioModes
              width: parent.width
              spacing: Style.space(6)

              Repeater {
                model: root.audioOptions

                Button {
                  required property var modelData
                  width: Math.floor((parent.width - parent.spacing * 3) / 4)
                  text: modelData.label
                  tooltipText: root.standby
                    ? (modelData.tooltip + " · Requires an active video stream")
                    : modelData.tooltip
                  selected: root.audioMode === modelData.value
                  opacity: root.standby ? 0.45 : 1.0
                  bordered: true
                  foreground: root.fg
                  accent: root.accent
                  fontFamily: root.fontFamily
                  fontSize: Style.font.caption
                  horizontalPadding: Style.space(4)
                  verticalPadding: Style.space(5)
                  onClicked: root.setAudioMode(modelData.value)
                }
              }
            }
          }
        }
      }
    }
  }

  component ImageSliderRow: Row {
    id: sliderRow

    required property string label
    required property string flag
    required property string propName
    required property int value
    readonly property alias dragging: slider.dragging

    width: parent.width
    spacing: Style.space(8)

    Text {
      width: Style.space(68)
      text: sliderRow.label
      textFormat: Text.PlainText
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      anchors.verticalCenter: parent.verticalCenter
    }

    PanelSlider {
      id: slider
      width: parent.width - Style.space(68) - Style.space(28) - parent.spacing * 2
      bar: root.bar
      minimum: 0
      maximum: 100
      step: 2
      integer: true
      value: sliderRow.value
      fillColor: root.accent
      onMoved: function(v) { root.queueLiveImageParam(sliderRow.flag, sliderRow.propName, v) }
      onReleased: function(v) { root.setImageParam(sliderRow.flag, sliderRow.propName, v) }
      onRightClicked: root.setImageParam(sliderRow.flag, sliderRow.propName, 50)
    }

    Text {
      width: Style.space(28)
      text: Math.round(slider.liveValue)
      textFormat: Text.PlainText
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      horizontalAlignment: Text.AlignRight
      anchors.verticalCenter: parent.verticalCenter
    }
  }
}
