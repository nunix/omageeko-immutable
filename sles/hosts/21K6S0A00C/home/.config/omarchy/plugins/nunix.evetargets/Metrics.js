// Parsers for /proc and /sys snapshots used by the EVE ship HUD.
// Kept pure so the QML side stays declarative.

function parseCpuLine(text) {
  var line = String(text || "").split("\n")[0] || ""
  var f = line.trim().split(/\s+/)
  if (f[0] !== "cpu" || f.length < 5) return null
  var total = 0
  for (var i = 1; i < f.length; i++) total += (Number(f[i]) || 0)
  var idle = (Number(f[4]) || 0) + (Number(f[5]) || 0)
  return { total: total, idle: idle }
}

function cpuUsage(prev, next) {
  if (!prev || !next) return -1
  var dt = next.total - prev.total
  var di = next.idle - prev.idle
  if (dt <= 0) return -1
  return Math.max(0, Math.min(1, 1 - di / dt)) * 100
}

function parseMemInfo(text) {
  var total = 0, avail = 0
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var m = lines[i].match(/^(MemTotal|MemAvailable|MemFree):\s+(\d+)/)
    if (!m) continue
    if (m[1] === "MemTotal") total = Number(m[2]) || 0
    else if (m[1] === "MemAvailable") avail = Number(m[2]) || 0
    else if (m[1] === "MemFree" && avail === 0) avail = Number(m[2]) || 0
  }
  return { totalKB: total, availKB: avail }
}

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

// Totals of whole disks in /proc/diskstats (sectors are 512 bytes).
function parseDiskTotals(text) {
  var read = 0, written = 0
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var f = lines[i].trim().split(/\s+/)
    if (f.length < 10) continue
    // nvme0n1, sda, vda, xvda; skip partitions and virtual devices.
    if (!/^(nvme\d+n\d+|sd[a-z]+|vd[a-z]+|xvd[a-z]+)$/.test(f[2])) continue
    read += (Number(f[5]) || 0) * 512
    written += (Number(f[9]) || 0) * 512
  }
  return { read: read, written: written }
}

function parseHwmon(text) {
  var map = {}
  var lines = String(text || "").trim().split("\n")
  for (var i = 0; i < lines.length; i++) {
    var idx = lines[i].indexOf("=")
    if (idx > 0) map[lines[i].slice(0, idx)] = lines[i].slice(idx + 1)
  }
  return map
}

function splitBytes(b) {
  b = Math.max(0, Number(b) || 0)
  if (b >= 1024 * 1024 * 1024) return [b / (1024 * 1024 * 1024), "G"]
  if (b >= 1024 * 1024) return [b / (1024 * 1024), "M"]
  if (b >= 1024) return [b / 1024, "K"]
  return [b, "B"]
}

function clampPercent(v) {
  if (!isFinite(v)) return 0
  return Math.max(0, Math.min(100, v))
}

if (typeof module !== "undefined") {
  module.exports = {
    parseCpuLine: parseCpuLine,
    cpuUsage: cpuUsage,
    parseMemInfo: parseMemInfo,
    parseNetDev: parseNetDev,
    parseDiskTotals: parseDiskTotals,
    parseHwmon: parseHwmon,
    splitBytes: splitBytes,
    clampPercent: clampPercent
  }
}
