// Pure parsers for /proc and /sys snapshots plus number formatting helpers.
// Every function returns plain primitives so the QML side stays declarative
// and this file stays testable without a Quickshell context.

// First line of /proc/stat: "cpu  user nice system idle iowait irq softirq ..."
function parseCpuLine(text) {
  var line = String(text || "").split("\n")[0] || ""
  var f = line.trim().split(/\s+/)
  if (f[0] !== "cpu" || f.length < 5) return null
  var total = 0
  for (var i = 1; i < f.length; i++) total += (Number(f[i]) || 0)
  // Idle means idle + iowait, the standard delta formula.
  var idle = (Number(f[4]) || 0) + (Number(f[5]) || 0)
  return { total: total, idle: idle }
}

// Percent busy between two /proc/stat samples, or -1 when unknown.
function cpuUsage(prev, next) {
  if (!prev || !next) return -1
  var dt = next.total - prev.total
  var di = next.idle - prev.idle
  if (dt <= 0) return -1
  return Math.max(0, Math.min(1, 1 - di / dt)) * 100
}

function parseMemInfo(text) {
  var map = {}
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var m = lines[i].match(/^(\w+):\s+(\d+)/)
    if (m) map[m[1]] = Number(m[2])
  }
  return {
    totalKB: map["MemTotal"] || 0,
    availKB: map["MemAvailable"] !== undefined ? map["MemAvailable"] : (map["MemFree"] || 0),
    swapTotalKB: map["SwapTotal"] || 0,
    swapFreeKB: map["SwapFree"] || 0
  }
}

// /proc/net/dev — every interface except lo, as {name, rx, tx} byte totals.
function parseNetDev(text) {
  var out = []
  var lines = String(text || "").split("\n")
  for (var i = 2; i < lines.length; i++) {
    var line = lines[i].trim()
    if (!line) continue
    var parts = line.split(/\s+/)
    var name = (parts[0] || "").replace(/:$/, "")
    if (!name || name === "lo") continue
    out.push({ name: name, rx: Number(parts[1]) || 0, tx: Number(parts[9]) || 0 })
  }
  return out
}

// "1.24 0.98 0.76 3/1234 12345" → [1.24, 0.98, 0.76]
function parseLoadavg(text) {
  var f = String(text || "").trim().split(/\s+/)
  return [Number(f[0]) || 0, Number(f[1]) || 0, Number(f[2]) || 0]
}

function parseUptime(text) {
  return Number(String(text || "").trim().split(/\s+/)[0]) || 0
}

// Last line of `df -P -k <path>`: Filesystem blocks used avail cap% mount.
function parseDf(text) {
  var lines = String(text || "").trim().split("\n")
  if (lines.length < 2) return null
  var f = lines[lines.length - 1].trim().split(/\s+/)
  if (f.length < 6) return null
  var blocks = (Number(f[1]) || 0) * 1024
  var used = (Number(f[2]) || 0) * 1024
  return {
    device: f[0],
    total: blocks,
    used: used,
    pct: blocks > 0 ? Math.round(used / blocks * 100) : -1
  }
}

// "/dev/nvme0n1p2" → "nvme0n1", "/dev/sda1" → "sda" — the whole-disk
// name to look up in /proc/diskstats.
function diskNameFor(device) {
  var n = String(device || "").replace(/^\/dev\//, "")
  n = n.replace(/\d+$/, "")
  if (/p$/.test(n)) n = n.slice(0, -1)
  return n
}

// Whole-disk sector counters for read/write rate deltas.
function parseDiskstats(text, disk) {
  if (!disk) return null
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var f = lines[i].trim().split(/\s+/)
    if (f.length > 9 && f[2] === disk) {
      return { read: (Number(f[5]) || 0) * 512, written: (Number(f[9]) || 0) * 512 }
    }
  }
  return null
}

// hwmon resolver output "name=path" lines → { name: path }.
function parseHwmon(text) {
  var map = {}
  var lines = String(text || "").trim().split("\n")
  for (var i = 0; i < lines.length; i++) {
    var idx = lines[i].indexOf("=")
    if (idx > 0) map[lines[i].slice(0, idx)] = lines[i].slice(idx + 1)
  }
  return map
}

// Bytes → compact [number, unit] so the caller formats the number for the
// user's locale. Below 10 keeps one decimal, above reads clean as integer.
function splitBytes(b) {
  b = Math.max(0, b)
  if (b >= 1024 * 1024 * 1024) return [b / (1024 * 1024 * 1024), "G"]
  if (b >= 1024 * 1024) return [b / (1024 * 1024), "M"]
  if (b >= 1024) return [b / 1024, "K"]
  return [b, "B"]
}

// "3d 4h" / "5h 12m" / "42m" for the hero line.
function fmtUptime(secs) {
  if (!isFinite(secs) || secs <= 0) return ""
  var d = Math.floor(secs / 86400)
  var h = Math.floor((secs % 86400) / 3600)
  var m = Math.floor((secs % 3600) / 60)
  if (d > 0) return d + "d " + h + "h"
  if (h > 0) return h + "h " + m + "m"
  return m + "m"
}
