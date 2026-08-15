import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Owns the data and the popup. The pill in the bar (BarWidget.qml) reads
// `label`, `urgent` and `tooltip` back off this.
Panel {
  id: root
  moduleName: "nurmatov.prayer-times"
  ipcTarget: "nurmatov.prayer-times"
  // manageIpc: false so this panel can own the single IpcHandler the target
  // permits, and add a refresh method to it.
  manageIpc: false

  property var anchorItem: null
  property bool openedFromHotkey: false

  // The bar tracks the widget mounted in its slot, not this nested panel, so
  // everything the bar identifies a panel by has to be that widget.
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  // ---- settings ----------------------------------------------------------
  readonly property string city: String(setting("city", ""))
  readonly property string method: String(setting("method", "auto"))
  readonly property string madhab: String(setting("madhab", "auto"))
  readonly property string names: String(setting("names", "auto"))
  readonly property string display: String(setting("display", "next"))
  readonly property string icon: String(setting("icon", ""))
  readonly property int urgentSeconds: Math.max(0, Number(setting("urgentMinutes", 15))) * 60
  readonly property int refreshMinutes: Math.max(5, Number(setting("refreshMinutes", 30)))
  // "auto" follows the names in use: a 12-hour clock reads naturally with
  // English names and oddly with Uzbek ones.
  readonly property string timeFormat: String(setting("timeFormat", "auto"))
  readonly property bool use12Hour: {
    if (timeFormat === "12") return true
    if (timeFormat === "24") return false
    return (payload && payload.names === "uz") ? false : names === "en"
  }

  // ---- location editing ---------------------------------------------------
  property bool editingLocation: false
  property var locationSuggestions: []
  property string pendingQuery: ""

  readonly property string locationSource: payload && payload.location_source
    ? payload.location_source : ""
  readonly property string locationNote: {
    if (locationSource === "ip") return "detected from your IP — click to correct"
    if (locationSource === "weather.json") return "from the weather widget — click to change"
    if (locationSource === "setting") return "click to change"
    return "click to set"
  }

  function startEditingLocation() {
    locationSuggestions = []
    editingLocation = true
    Qt.callLater(function() {
      locationField.text = ""
      locationField.forceActiveFocus()
    })
  }

  function cancelEditingLocation() {
    editingLocation = false
    locationSuggestions = []
    geocodeDebounce.stop()
  }

  // The city setting outranks every detected source, so writing it is what
  // makes a chosen city stick. Writing an empty string hands control back to
  // auto-detection.
  function commitCity(name) {
    if (root.bar)
      root.bar.run("omarchy bar set " + root.moduleName + " city " + Util.shellQuote(String(name)))
    cancelEditingLocation()
  }

  function requestGeocode() {
    var query = String(locationField.text || "").trim()
    if (query.length < 2) {
      locationSuggestions = []
      return
    }
    pendingQuery = query
    geocodeDebounce.restart()
  }

  // ---- state -------------------------------------------------------------
  // Last good reading. Kept across failures so a dropped network leaves the
  // times on screen rather than blanking the bar.
  property var payload: null
  property int nowSec: 0
  property bool everLoaded: false

  readonly property var rows: Model.panelRows(payload, nowSec, use12Hour)
  readonly property var extras: Model.extraRows(payload, use12Hour)
  readonly property string label: Model.pillLabel(payload, nowSec, display, icon, urgentSeconds, use12Hour)
  readonly property string tooltip: Model.tooltipText(payload, nowSec, use12Hour)
  readonly property string sourceLine: Model.sourceLine(payload)
  readonly property string sourceUrl: payload && payload.source_url ? payload.source_url : ""

  // Which asr rule is in force, and how well founded it is. Both are shown:
  // the rule because it is the single biggest source of disagreement between
  // prayer tables, and the provenance because "country default" is a guess
  // until bin/verify-prayer-times has checked it against the authority.
  readonly property string activeMadhab: payload && payload.madhab ? payload.madhab : madhab
  readonly property string confidence: payload && payload.confidence ? payload.confidence : ""
  readonly property string confidenceLabel: {
    if (confidence === "authority") return "matches the local authority"
    if (confidence === "user") return "your setting"
    if (confidence === "default") return "country default, unverified"
    if (confidence === "fallback") return "generic default, unverified"
    return ""
  }

  function toggleMadhab() {
    var next = activeMadhab === "hanafi" ? "shafi" : "hanafi"
    if (root.bar) root.bar.run("omarchy bar set " + root.moduleName + " madhab " + next)
  }

  readonly property var nextUp: Model.nextEntry(payload ? payload.entries : null, nowSec)
  readonly property string nextClock: nextUp ? Model.formatClock(nextUp.time, use12Hour) : "--:--"
  readonly property int secondsLeft: nextUp ? nextUp.epoch - nowSec : -1
  readonly property bool urgent: secondsLeft >= 0 && secondsLeft <= urgentSeconds
  readonly property string countdown: nextUp ? Model.formatCountdown(secondsLeft) : ""

  // The plugin carries its own backend; resolve it next to this file so the
  // directory stays relocatable.
  readonly property string scriptPath: {
    var url = String(Qt.resolvedUrl("bin/omarchy-prayer-times"))
    return url.indexOf("file://") === 0 ? url.substring(7) : url
  }

  // A settings change that lands while the first fetch is still in flight
  // must not be dropped: at shell startup the widget runs once before its
  // settings arrive, so that first reading is for the auto-detected location
  // rather than the configured one, and nothing else would correct it until
  // the refresh timer came round half an hour later.
  property bool refreshPending: false

  function refresh() {
    if (fetchProc.running) {
      refreshPending = true
      return
    }
    refreshPending = false
    fetchProc.command = [
      scriptPath,
      "--city", root.city,
      "--method", root.method,
      "--madhab", root.madhab,
      "--names", root.names
    ]
    fetchProc.running = true
  }

  function open() {
    openedFromHotkey = false
    setCenterHoverRevealSuppressed(false)
    root.controller.show()
    root.refresh()
  }

  function openFromHotkey() {
    openedFromHotkey = true
    root.controller.show()
    root.refresh()
    // Set after showing: showing hands the popout coordinator over, and that
    // handover clears the shared flag.
    Qt.callLater(function() {
      if (root.opened) setCenterHoverRevealSuppressed(true)
    })
  }

  function close() {
    setCenterHoverRevealSuppressed(false)
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.openFromHotkey()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function setCenterHoverRevealSuppressed(value) {
    if (root.bar && "centerHoverRevealSuppressed" in root.bar)
      root.bar.centerHoverRevealSuppressed = value
  }

  Component.onCompleted: {
    nowSec = Math.floor(Date.now() / 1000)
    refresh()
  }

  // Settings can change under a running shell (shell.json hot-reloads), and
  // a different city or method means the reading on screen is for the wrong
  // place. Re-fetch rather than waiting for the next scheduled refresh.
  onCityChanged: Qt.callLater(refresh)
  onMethodChanged: Qt.callLater(refresh)
  onMadhabChanged: Qt.callLater(refresh)
  onNamesChanged: Qt.callLater(refresh)

  Process {
    id: fetchProc
    // A run that never returns would freeze the pill until the shell restarts,
    // since a Process already running cannot be re-run.
    onRunningChanged: {
      if (running) {
        stallTimer.restart()
        return
      }
      stallTimer.stop()
      if (root.refreshPending) Qt.callLater(root.refresh)
    }
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parsePayload(text)
        // A failed run still prints a payload, but one with no entries. Keep
        // whatever is already on screen instead of replacing it with nothing.
        if (parsed && parsed.entries.length > 0) {
          root.payload = parsed
          root.everLoaded = true
        } else if (parsed && !root.everLoaded) {
          root.payload = parsed
        }
      }
    }
  }

  Timer {
    id: geocodeDebounce
    interval: 250
    onTriggered: {
      if (geocodeProc.running || root.pendingQuery.length < 2) return
      geocodeProc.command = ["curl", "-fsS", "--max-time", "5",
        "https://geocoding-api.open-meteo.com/v1/search?count=6&language=en&format=json&name="
          + encodeURIComponent(root.pendingQuery)]
      geocodeProc.running = true
    }
  }

  Process {
    id: geocodeProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.locationSuggestions = Model.parseGeocodingResults(text)
    }
    onExited: {
      // The field moved on while this lookup was in flight.
      if (root.editingLocation && root.pendingQuery.length >= 2
          && geocodeDebounce.running === false) geocodeDebounce.restart()
    }
  }

  Timer {
    id: stallTimer
    interval: 20000
    onTriggered: fetchProc.running = false
  }

  // Drives the countdown. One second while the next prayer is close enough for
  // seconds to be shown, otherwise once a minute: the label only changes by
  // the minute out there, and the bar is repainted for every tick.
  Timer {
    interval: root.secondsLeft >= 0 && root.secondsLeft < 300 ? 1000 : 20000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.nowSec = Math.floor(Date.now() / 1000)
  }

  Timer {
    interval: root.refreshMinutes * 60 * 1000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  // The day rolls over at midnight and the whole table changes; catch it soon
  // after rather than on the next scheduled refresh.
  property string loadedDate: payload && payload.date ? payload.date : ""
  Timer {
    interval: 60000
    running: true
    repeat: true
    onTriggered: {
      var today = Qt.formatDate(new Date(), "yyyy-MM-dd")
      if (root.loadedDate !== "" && root.loadedDate !== today) root.refresh()
    }
  }

  IpcHandler {
    target: root.ipcTarget

    function open(): void { root.openFromHotkey() }
    function close(): void { root.close() }
    function show(): void { root.openFromHotkey() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): void { root.refresh() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: true
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(310))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(10)

        // ---- hero: what is next, and how long there is ----
        Column {
          width: parent.width
          spacing: Style.space(2)

          Text {
            text: root.nextUp ? root.nextUp.label : "—"
            color: root.bar ? root.bar.foreground : Color.foreground
            font.family: root.bar ? root.bar.fontFamily : Style.font.family
            font.pixelSize: Style.font.title
            font.bold: true
          }

          Row {
            spacing: Style.space(8)

            Text {
              id: heroTime
              text: root.nextClock
              color: root.bar ? root.bar.foreground : Color.foreground
              font.family: root.bar ? root.bar.fontFamily : Style.font.family
              font.pixelSize: Style.font.display
            }

            Text {
              anchors.baseline: heroTime.baseline
              text: root.countdown ? "in " + root.countdown : ""
              color: root.urgent
                ? (root.bar ? root.bar.urgent : Color.urgent)
                : Qt.darker(root.bar ? root.bar.foreground : Color.foreground, 1.4)
              font.family: root.bar ? root.bar.fontFamily : Style.font.family
              font.pixelSize: Style.font.body
            }
          }
        }

        PanelSeparator { width: parent.width }

        // ---- the day ----
        Column {
          width: parent.width
          spacing: Style.space(1)

          Repeater {
            model: root.rows

            Item {
              required property var modelData
              width: column.width
              height: Math.round(Style.font.body * 1.9)

              // The period we are in gets a quiet fill, so the eye lands on
              // "where am I now" before reading any number.
              Rectangle {
                anchors.fill: parent
                anchors.leftMargin: -Style.space(4)
                anchors.rightMargin: -Style.space(4)
                radius: Style.cornerRadius
                visible: modelData.current
                color: Style.normalFill
              }

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: modelData.label
                color: root.bar ? root.bar.foreground : Color.foreground
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.body
                font.bold: modelData.current || modelData.next
                // Times already gone are dimmed so the upcoming ones read first.
                opacity: modelData.passed && !modelData.current ? 0.45 : 1.0
              }

              Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: modelData.time
                color: modelData.next
                  ? (root.urgent ? (root.bar ? root.bar.urgent : Color.urgent)
                                 : (root.bar ? root.bar.foreground : Color.foreground))
                  : (root.bar ? root.bar.foreground : Color.foreground)
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.body
                font.bold: modelData.current || modelData.next
                opacity: modelData.passed && !modelData.current ? 0.45 : 1.0
              }
            }
          }
        }

        // ---- Ishraq and Tahajjud, which are not points in the countdown ----
        Column {
          width: parent.width
          spacing: Style.space(1)
          visible: root.extras.length > 0

          PanelSeparator { width: parent.width }

          Repeater {
            model: root.extras

            Item {
              required property var modelData
              width: column.width
              height: Math.round(Style.font.bodySmall * 1.9)

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: modelData.label
                color: Qt.darker(root.bar ? root.bar.foreground : Color.foreground, 1.4)
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: modelData.time
                color: Qt.darker(root.bar ? root.bar.foreground : Color.foreground, 1.4)
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.bodySmall
              }
            }
          }
        }

        PanelSeparator { width: parent.width }

        // ---- where the numbers came from ----
        Column {
          width: parent.width
          spacing: Style.space(2)

          // Where we think you are. IP detection is often wrong, so this is a
          // control rather than a caption.
          Item {
            width: parent.width
            height: locationRow.implicitHeight
            visible: !root.editingLocation

            Column {
              id: locationRow
              width: parent.width
              spacing: Style.space(1)

              Text {
                width: parent.width
                text: {
                  var where = root.payload && root.payload.city ? root.payload.city : root.city
                  if (!where) where = "Set a location"
                  if (root.payload && root.payload.country) where += ", " + root.payload.country
                  return where
                }
                elide: Text.ElideRight
                color: Qt.darker(root.bar ? root.bar.foreground : Color.foreground, 1.3)
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                width: parent.width
                visible: text !== ""
                text: root.payload && root.payload.hijri
                  ? root.payload.hijri + (root.payload.hijri_exact ? "" : " (approx)") : ""
                elide: Text.ElideRight
                color: Qt.darker(root.bar ? root.bar.foreground : Color.foreground, 1.5)
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.caption
              }

              Text {
                width: parent.width
                text: root.locationNote
                elide: Text.ElideRight
                color: Qt.darker(root.bar ? root.bar.foreground : Color.foreground,
                                 root.locationSource === "ip" ? 1.1 : 1.8)
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.caption
              }
            }

            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: root.startEditingLocation() }
          }

          // Search-as-you-type. Picking a city writes it to this widget's own
          // `city` setting, which outranks detection, and leaves Omarchy's
          // weather location alone.
          Column {
            width: parent.width
            spacing: Style.space(4)
            visible: root.editingLocation

            TextField {
              id: locationField
              width: parent.width
              placeholderText: "City name, Enter to set, Esc to cancel"
              foreground: root.bar ? root.bar.foreground : Color.foreground
              onTextChanged: root.requestGeocode()
              Keys.onReturnPressed: {
                var pick = root.locationSuggestions.length > 0
                  ? root.locationSuggestions[0].name
                  : String(locationField.text || "").trim()
                if (pick) root.commitCity(pick)
              }
              Keys.onEscapePressed: root.cancelEditingLocation()
            }

            Repeater {
              model: root.locationSuggestions

              Item {
                required property var modelData
                width: parent.width
                height: Math.round(Style.font.bodySmall * 2.0)

                Rectangle {
                  anchors.fill: parent
                  anchors.leftMargin: -Style.space(4)
                  anchors.rightMargin: -Style.space(4)
                  radius: Style.cornerRadius
                  color: suggestionHover.hovered ? Style.hoverFill : "transparent"
                }
                HoverHandler { id: suggestionHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: root.commitCity(modelData.name) }

                Text {
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width
                  elide: Text.ElideRight
                  text: modelData.name + (modelData.description ? "  " + modelData.description : "")
                  color: root.bar ? root.bar.foreground : Color.foreground
                  font.family: root.bar ? root.bar.fontFamily : Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }
              }
            }

            Text {
              width: parent.width
              text: "Clear to detect automatically"
              color: Qt.darker(root.bar ? root.bar.foreground : Color.foreground, 1.6)
              font.family: root.bar ? root.bar.fontFamily : Style.font.family
              font.pixelSize: Style.font.caption

              HoverHandler { cursorShape: Qt.PointingHandCursor }
              TapHandler { onTapped: root.commitCity("") }
            }
          }

          Text {
            width: parent.width
            text: root.sourceLine
            elide: Text.ElideRight
            color: root.payload && root.payload.stale
              ? (root.bar ? root.bar.urgent : Color.urgent)
              : Qt.darker(root.bar ? root.bar.foreground : Color.foreground, 1.6)
            font.family: root.bar ? root.bar.fontFamily : Style.font.family
            font.pixelSize: Style.font.caption
          }

          // Asr moves by up to an hour between the two rules, so it is worth a
          // click rather than a trip to shell.json.
          Item {
            width: parent.width
            height: madhabText.implicitHeight + confidenceText.implicitHeight + Style.space(3)
            visible: root.activeMadhab !== ""

            Rectangle {
              anchors.fill: parent
              anchors.leftMargin: -Style.space(4)
              anchors.rightMargin: -Style.space(4)
              anchors.topMargin: -Style.space(2)
              anchors.bottomMargin: -Style.space(2)
              radius: Style.cornerRadius
              color: madhabHover.hovered ? Style.hoverFill : "transparent"
            }

            HoverHandler {
              id: madhabHover
              cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
              onTapped: root.toggleMadhab()
            }

            Text {
              id: madhabText
              anchors.left: parent.left
              anchors.top: parent.top
              text: "Asr: " + (root.activeMadhab === "hanafi" ? "Hanafi" : "Shafi")
              color: Qt.darker(root.bar ? root.bar.foreground : Color.foreground, 1.3)
              font.family: root.bar ? root.bar.fontFamily : Style.font.family
              font.pixelSize: Style.font.caption
            }

            Text {
              anchors.right: parent.right
              anchors.top: parent.top
              text: "⇄"
              color: Qt.darker(root.bar ? root.bar.foreground : Color.foreground, 1.3)
              font.family: root.bar ? root.bar.fontFamily : Style.font.family
              font.pixelSize: Style.font.caption
            }

            // On its own line: the provenance runs long in several languages
            // and must not push the toggle off the edge.
            Text {
              id: confidenceText
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: madhabText.bottom
              anchors.topMargin: Style.space(1)
              text: root.confidenceLabel
              elide: Text.ElideRight
              color: Qt.darker(root.bar ? root.bar.foreground : Color.foreground, 1.7)
              font.family: root.bar ? root.bar.fontFamily : Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
        }
      }
    }
  }
}
