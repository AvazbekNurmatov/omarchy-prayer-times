#!/usr/bin/env node
// Exercises Model.js outside the shell: node bin/test-model.js
// The QML file is plain ECMAScript, so it is evaluated here as-is.

const fs = require("fs")
const path = require("path")

const source = fs.readFileSync(path.join(__dirname, "..", "Model.js"), "utf8")
const Model = {}
new Function("exports", source + "\n;Object.assign(exports,{parsePayload,nextEntry,currentEntry,"
  + "formatCountdown,pillLabel,tooltipText,panelRows,extraRows,sourceLine,formatClock})")(Model)

let failures = 0
function check(name, actual, expected) {
  const ok = JSON.stringify(actual) === JSON.stringify(expected)
  if (!ok) failures++
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}`)
  if (!ok) console.log(`        expected ${JSON.stringify(expected)}\n        got      ${JSON.stringify(actual)}`)
}

// A day shaped like the real payload: 2026-08-15 in Tashkent.
const DAY = 1786748640 // Bomdod 04:04 +05
const payload = {
  ok: true, stale: false, source: "islom.uz", city: "Тошкент", country: "Uzbekistan",
  method_label: "Uzbekistan (islom.uz)",
  entries: [
    { key: "fajr", label: "Bomdod", time: "04:04", epoch: DAY, tomorrow: false },
    { key: "sunrise", label: "Quyosh", time: "05:32", epoch: DAY + 5280, tomorrow: false },
    { key: "dhuhr", label: "Peshin", time: "12:28", epoch: DAY + 30240, tomorrow: false },
    { key: "asr", label: "Asr", time: "17:20", epoch: DAY + 47760, tomorrow: false },
    { key: "maghrib", label: "Shom", time: "19:27", epoch: DAY + 55380, tomorrow: false },
    { key: "isha", label: "Xufton", time: "20:50", epoch: DAY + 60360, tomorrow: false },
    { key: "fajr", label: "Bomdod", time: "04:05", epoch: DAY + 86460, tomorrow: true }
  ],
  extras: [
    { key: "ishraq", label: "Ishroq", time: "05:52" },
    { key: "tahajjud", label: "Tahajjud", time: "01:11" }
  ]
}

console.log("-- countdown formatting")
check("hours and minutes", Model.formatCountdown(2 * 3600 + 39 * 60), "2h 39m")
check("pads the minutes", Model.formatCountdown(3600 + 5 * 60), "1h 05m")
check("under an hour", Model.formatCountdown(39 * 60), "39m")
check("last five minutes show seconds", Model.formatCountdown(4 * 60 + 12), "4:12")
check("zero reads as now", Model.formatCountdown(0), "now")
check("negative reads as now", Model.formatCountdown(-30), "now")

console.log("\n-- picking the next prayer")
check("before dawn", Model.nextEntry(payload.entries, DAY - 60).label, "Bomdod")
check("mid-afternoon", Model.nextEntry(payload.entries, DAY + 40000).label, "Asr")
check("exactly on a prayer moves on", Model.nextEntry(payload.entries, DAY + 47760).label, "Shom")
check("after the last prayer rolls to tomorrow",
  Model.nextEntry(payload.entries, DAY + 61000).tomorrow, true)

console.log("\n-- no tomorrow row (remote source published only today)")
const todayOnly = { entries: payload.entries.slice(0, 6) }
const rolled = Model.nextEntry(todayOnly.entries, DAY + 61000)
check("rolls the first entry forward", rolled.label, "Bomdod")
check("and marks it as rolled", rolled.rolled, true)
check("a day later", rolled.epoch - payload.entries[0].epoch, 86400)

console.log("\n-- the period we are inside")
check("between Peshin and Asr", Model.currentEntry(payload.entries, DAY + 40000).label, "Peshin")
check("before Bomdod there is none", Model.currentEntry(payload.entries, DAY - 60), null)

console.log("\n-- the bar pill")
const URGENT = 15 * 60
check("far out shows the clock time",
  Model.pillLabel(payload, DAY + 40000, "next", "", URGENT), "Asr 17:20")
check("close in switches to the countdown",
  Model.pillLabel(payload, DAY + 47760 - 600, "next", "", URGENT), "Asr 10m")
check("icon is prefixed",
  Model.pillLabel(payload, DAY + 40000, "next", "M", URGENT), "M Asr 17:20")
check("countdown mode",
  Model.pillLabel(payload, DAY + 40000, "countdown", "", URGENT), "Asr 2h 09m")
check("both mode",
  Model.pillLabel(payload, DAY + 40000, "both", "", URGENT), "Asr 17:20 · 2h 09m")
check("time mode", Model.pillLabel(payload, DAY + 40000, "time", "", URGENT), "17:20")
check("no payload is empty, not a crash", Model.pillLabel(null, DAY, "next", "", URGENT), "")

console.log("\n-- popup rows")
const rows = Model.panelRows(payload, DAY + 40000)
check("lists the day, without tomorrow", rows.length, 6)
check("Peshin is current", rows.find(r => r.label === "Peshin").current, true)
check("Asr is next", rows.find(r => r.label === "Asr").next, true)
check("Bomdod has passed", rows.find(r => r.label === "Bomdod").passed, true)
check("Shom has not", rows.find(r => r.label === "Shom").passed, false)
check("extras carry through", Model.extraRows(payload).map(r => r.label), ["Ishroq", "Tahajjud"])

console.log("\n-- source line and tooltip")
check("names source and method", Model.sourceLine(payload), "islom.uz · Uzbekistan (islom.uz)")
check("marks stale", Model.sourceLine(Object.assign({}, payload, { stale: true })),
  "islom.uz · Uzbekistan (islom.uz) · stale")
check("tooltip leads with the next prayer",
  Model.tooltipText(payload, DAY + 40000).split("\n")[0], "Asr at 17:20 — in 2h 09m")
check("tooltip survives no data", Model.tooltipText(null, DAY), "Prayer times unavailable")

console.log("\n-- malformed input")
check("garbage parses to null", Model.parsePayload("not json"), null)
check("empty parses to null", Model.parsePayload(""), null)
check("object without entries is rejected", Model.parsePayload('{"ok":true}'), null)
check("a real payload parses", Model.parsePayload(JSON.stringify(payload)).source, "islom.uz")
check("empty entry list yields no pill",
  Model.pillLabel({ entries: [] }, DAY, "next", "", URGENT), "")

console.log("\n-- 12-hour clock")
check("afternoon", Model.formatClock("17:20", true), "5:20 PM")
check("morning", Model.formatClock("04:04", true), "4:04 AM")
check("noon", Model.formatClock("12:28", true), "12:28 PM")
check("midnight", Model.formatClock("00:32", true), "12:32 AM")
check("24h passes through", Model.formatClock("17:20", false), "17:20")
check("garbage survives", Model.formatClock("--:--", true), "--:--")

console.log("\n-- Sunrise is listed but never counted down to")
check("skipped by the countdown before dawn",
  Model.nextEntry(payload.entries, DAY + 1).label, "Peshin")
check("included when asked",
  Model.nextEntry(payload.entries, DAY + 1, true).label, "Quyosh")
check("still shown in the popup",
  Model.panelRows(payload, DAY + 40000).map(r => r.label).includes("Quyosh"), true)
check("pill skips it too",
  Model.pillLabel(payload, DAY + 1, "next", "", URGENT), "Peshin 12:28")
check("popup rows honour 12h",
  Model.panelRows(payload, DAY + 40000, true).find(r => r.label === "Asr").time, "5:20 PM")
check("extras honour 12h",
  Model.extraRows(payload, true)[0].time, "5:52 AM")
check("pill honours 12h",
  Model.pillLabel(payload, DAY + 40000, "next", "", URGENT, true), "Asr 5:20 PM")

console.log(failures ? `\n${failures} FAILED` : "\nall passed")
process.exit(failures ? 1 : 0)
