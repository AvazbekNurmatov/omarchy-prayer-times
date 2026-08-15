// Pure helpers for the prayer-times widget. No QML types in here, so the same
// code can be exercised outside the shell (see bin/test-model.js).

// The backend prints one JSON object; anything else means it could not run.
function parsePayload(raw) {
  try {
    var data = JSON.parse(String(raw || ""))
    if (!data || typeof data !== "object" || !Array.isArray(data.entries)) return null
    return data
  } catch (e) {
    return null
  }
}

// Sunrise ends the time for Fajr, it is not itself a prayer, so it belongs on
// the list but not at the end of a countdown.
var NOT_A_PRAYER = { sunrise: true }

// "17:20" -> "5:20 PM" when the user wants a 12-hour clock.
function formatClock(hhmm, use12) {
  var text = String(hhmm || "")
  if (!use12) return text
  var parts = text.split(":")
  if (parts.length < 2) return text
  var hour = parseInt(parts[0], 10)
  if (isNaN(hour)) return text
  var suffix = hour >= 12 ? "PM" : "AM"
  var shown = hour % 12
  if (shown === 0) shown = 12
  return shown + ":" + parts[1] + " " + suffix
}

// First entry still ahead of us. The backend appends tomorrow's first prayer,
// so this keeps answering through the evening instead of falling off the end.
function nextEntry(entries, nowSec, includeSunrise) {
  if (!entries) return null
  for (var i = 0; i < entries.length; i++) {
    if (!includeSunrise && NOT_A_PRAYER[entries[i].key]) continue
    if (entries[i].epoch > nowSec) return entries[i]
  }
  // No tomorrow row (a remote source that only published today). Roll the first
  // prayer forward a day rather than showing nothing.
  var first = null
  for (var j = 0; j < entries.length; j++) {
    if (includeSunrise || !NOT_A_PRAYER[entries[j].key]) { first = entries[j]; break }
  }
  if (first) {
    return {
      key: first.key, label: first.label, time: first.time,
      epoch: first.epoch + 86400, tomorrow: true, rolled: true
    }
  }
  return null
}

// The period we are inside: the last entry that has already passed.
function currentEntry(entries, nowSec) {
  if (!entries) return null
  var found = null
  for (var i = 0; i < entries.length; i++) {
    if (entries[i].tomorrow) break
    if (entries[i].epoch <= nowSec) found = entries[i]
  }
  return found
}

function pad(n) {
  return (n < 10 ? "0" : "") + n
}

// "2h 39m" far out, "39m" within the hour, "4:12" in the last five minutes
// where seconds start to matter, "now" once it lands.
function formatCountdown(seconds) {
  if (seconds === null || seconds === undefined || seconds !== seconds) return ""
  if (seconds <= 0) return "now"

  var total = Math.floor(seconds)
  var hours = Math.floor(total / 3600)
  var minutes = Math.floor((total % 3600) / 60)

  if (hours > 0) return hours + "h " + pad(minutes) + "m"
  if (total >= 300) return minutes + "m"
  return minutes + ":" + pad(total % 60)
}

function secondsUntil(entry, nowSec) {
  return entry ? entry.epoch - nowSec : NaN
}

// What the bar pill reads. Close to the next prayer it switches to the
// countdown on its own, because that is the part worth glancing at then.
function pillLabel(payload, nowSec, display, icon, urgentSeconds, use12) {
  if (!payload) return ""
  var entry = nextEntry(payload.entries, nowSec)
  if (!entry) return ""

  var left = secondsUntil(entry, nowSec)
  var prefix = icon ? icon + " " : ""
  var countdown = formatCountdown(left)

  var shown = formatClock(entry.time, use12)
  if (display === "time") return prefix + shown
  if (display === "countdown") return prefix + entry.label + " " + countdown
  if (display === "both") return prefix + entry.label + " " + shown + " · " + countdown

  // "next", the default: name and clock time, swapping to the countdown as it
  // gets close.
  if (left <= urgentSeconds) return prefix + entry.label + " " + countdown
  return prefix + entry.label + " " + shown
}

function tooltipText(payload, nowSec, use12) {
  if (!payload) return "Prayer times unavailable"

  var entry = nextEntry(payload.entries, nowSec)
  var lines = []
  if (entry) {
    var clock = formatClock(entry.time, use12)
    var when = entry.tomorrow ? clock + " tomorrow" : clock
    lines.push(entry.label + " at " + when + " — in " + formatCountdown(secondsUntil(entry, nowSec)))
  }

  var where = payload.city || ""
  if (payload.country) where += ", " + payload.country
  if (where) lines.push(where)

  if (payload.source) lines.push("via " + payload.source + (payload.stale ? " (stale)" : ""))
  if (payload.stale && payload.error) lines.push(payload.error)
  return lines.join("\n")
}

// Rows for the popup, each marked so the current period and the next one can
// be picked out. Tomorrow's trailing row is dropped: the panel lists a day.
function panelRows(payload, nowSec, use12) {
  if (!payload || !payload.entries) return []
  var next = nextEntry(payload.entries, nowSec)
  var current = currentEntry(payload.entries, nowSec)

  var rows = []
  for (var i = 0; i < payload.entries.length; i++) {
    var entry = payload.entries[i]
    if (entry.tomorrow) continue
    rows.push({
      key: entry.key,
      label: entry.label,
      time: formatClock(entry.time, use12),
      passed: entry.epoch <= nowSec,
      current: !!current && current.epoch === entry.epoch,
      next: !!next && !next.tomorrow && next.epoch === entry.epoch
    })
  }
  return rows
}

function extraRows(payload, use12) {
  if (!payload || !payload.extras) return []
  return payload.extras.map(function (extra) {
    return { key: extra.key, label: extra.label, time: formatClock(extra.time, use12) }
  })
}

// Open-Meteo geocoding response -> rows for the city search. Only the name is
// kept: the backend resolves it again, so an Uzbek city still picks up
// islom.uz's own coordinates rather than Open-Meteo's.
function parseGeocodingResults(raw) {
  try {
    var data = JSON.parse(String(raw || "{}"))
    var results = data.results
    if (!results || !results.length) return []

    var rows = []
    for (var i = 0; i < results.length; i++) {
      var hit = results[i]
      if (!hit || !hit.name) continue
      var where = []
      if (hit.admin1) where.push(hit.admin1)
      if (hit.country) where.push(hit.country)
      rows.push({ name: String(hit.name), description: where.join(", ") })
    }
    return rows
  } catch (e) {
    return []
  }
}

// One line describing where the numbers came from, shown at the foot of the popup.
function sourceLine(payload) {
  if (!payload) return ""
  if (!payload.source) return payload.error ? "unavailable" : ""
  var text = payload.source
  if (payload.method_label) text += " · " + payload.method_label
  if (payload.stale) text += " · stale"
  return text
}
