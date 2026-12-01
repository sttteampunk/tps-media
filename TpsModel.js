.pragma library

var BROWSER_TOKENS = [
  "zen", "firefox", "chromium", "chrome", "brave",
  "vivaldi", "librewolf", "floorp", "opera", "edge", "waterfox"
]

var GENERIC_WORDS = {
  mozilla: true, media: true, player: true, browser: true, web: true, app: true
}

var NON_ALNUM_RE = (function() {
  try {
    return new RegExp("[^\\p{L}\\p{N}]+", "gu")
  } catch (e) {
    return /[^a-z0-9\u00c0-\u024f\u0400-\u052f\u3040-\u30ff\u4e00-\u9fff]+/g
  }
})()

function isTpsZenPlayer(player) {
  var dbusName = String(player && player.dbusName || "").toLowerCase()
  return dbusName.indexOf("org.mpris.mediaplayer2.tps_zen.") === 0
}

function isNativeZenPlayer(player) {
  if (!player || isTpsZenPlayer(player)) return false
  var dbusName = String(player.dbusName || "").toLowerCase()
  var desktopEntry = String(player.desktopEntry || "").toLowerCase()
  var identity = String(player.identity || "").toLowerCase()
  return dbusName.indexOf(".zen") !== -1
    || desktopEntry === "zen"
    || desktopEntry === "zen-browser"
    || identity.indexOf("zen") !== -1
}

function isProxyPlayer(player) {
  var dbusName = String(player && player.dbusName || "").toLowerCase()
  var desktopEntry = String(player && player.desktopEntry || "").toLowerCase()
  return dbusName.indexOf("playerctld") !== -1 || desktopEntry === "playerctld"
}

function hasMetadata(player) {
  return !!(player && (player.trackTitle || player.trackArtist || player.identity || player.desktopEntry))
}

function hasShownTrack(player) {
  return !!(player && (player.trackTitle || player.trackArtist))
}

function playerKey(player) {
  if (!player) return ""
  return String(player.dbusName || player.desktopEntry || player.identity || "")
}

function playerAppLabel(player) {
  if (!player) return ""
  var dbus = String(player.dbusName || "")
  dbus = dbus.replace(/^org\.mpris\.MediaPlayer2\./, "")
  dbus = dbus.replace(/\.instance[_0-9]+$/, "")
  return player.identity || player.desktopEntry || dbus
}

function shortDiscLabel(player) {
  if (isTpsZenPlayer(player)) {
    var site = String(player.identity || "ZEN").trim()
    if (site.length > 14) site = site.slice(0, 14)
    return site.toUpperCase()
  }
  var raw = String(playerAppLabel(player) || "").trim()
  if (!raw) return "TP-S"
  raw = raw.replace(/^mozilla\s+/i, "")
  raw = raw.replace(/\s+web\s+browser$/i, "")
  raw = raw.replace(/\s+browser$/i, "")
  if (raw.length > 14) raw = raw.slice(0, 14)
  return raw.toUpperCase()
}

function isBrowserPlayer(player) {
  if (!player) return false
  var blob = [
    player.identity || "",
    player.desktopEntry || "",
    player.dbusName || ""
  ].join(" ").toLowerCase()
  for (var i = 0; i < BROWSER_TOKENS.length; i++) {
    if (blob.indexOf(BROWSER_TOKENS[i]) !== -1) return true
  }
  return false
}

function stablePlayers(players) {
  var src = players || []
  var hasBridgedZen = false
  for (var b = 0; b < src.length; b++) {
    if (isTpsZenPlayer(src[b]) && hasMetadata(src[b])) {
      hasBridgedZen = true
      break
    }
  }

  var list = []
  for (var i = 0; i < src.length; i++) {
    var p = src[i]
    if (!hasMetadata(p)) continue
    if (hasBridgedZen && isNativeZenPlayer(p)) continue
    list.push(p)
  }

  list.sort(function(a, b) {
    if (isProxyPlayer(a) !== isProxyPlayer(b)) return isProxyPlayer(a) ? 1 : -1
    var ka = playerAppLabel(a).toLowerCase() + "\u001f" + playerKey(a)
    var kb = playerAppLabel(b).toLowerCase() + "\u001f" + playerKey(b)
    return ka.localeCompare(kb)
  })
  return list
}

function nodeProps(node) {
  return node && node.ready && node.properties ? node.properties : {}
}

function isPlaybackStream(node) {
  if (!node || !node.isStream) return false
  if (node.isSink === true) return true
  var mediaClass = String(node.type || "")
  return mediaClass.indexOf("Stream/Output/Audio") !== -1
    || mediaClass.indexOf("AudioOutStream") !== -1
    || mediaClass.indexOf("Output") !== -1
}

function normalizeKey(label) {
  var key = String(label || "").toLowerCase()
  key = key.replace(/^pipewire alsa \[/, "")
  key = key.replace(/^alsa playback \[/, "")
  key = key.replace(/\]$/, "")
  key = key.replace(/\s+browser$/, "")
  key = key.replace(NON_ALNUM_RE, "")
  return key
}

function rawStreamLabel(node) {
  if (!node) return ""
  var p = nodeProps(node)
  return p["application.name"]
    || node.description
    || p["media.name"]
    || p["node.name"]
    || node.name
    || ""
}

function streamLabelIsGeneric(label) {
  return String(label || "").trim().toLowerCase() === "audio-src"
}

function streamMatchesPlayer(node, player) {
  if (!node || !player) return false
  var pKey = normalizeKey(playerAppLabel(player))
  var dKey = normalizeKey(player.desktopEntry || "")
  var sKey = normalizeKey(rawStreamLabel(node))
  if (!sKey) return false
  if (pKey && (sKey === pKey || sKey.indexOf(pKey) !== -1 || pKey.indexOf(sKey) !== -1)) return true
  if (dKey && (sKey === dKey || sKey.indexOf(dKey) !== -1 || dKey.indexOf(sKey) !== -1)) return true
  return false
}

function matchingStreamsFor(player, streams, players) {
  if (!player) return []
  var list = Array.isArray(streams) ? streams : []
  var direct = []
  var generic = []

  for (var i = 0; i < list.length; i++) {
    var node = list[i]
    if (!node || !node.audio) continue
    var raw = rawStreamLabel(node)
    if (streamLabelIsGeneric(raw)) generic.push(node)
    else if (streamMatchesPlayer(node, player)) direct.push(node)
  }

  if (direct.length > 1 && player.trackTitle) {
    var titleKey = normalizeKey(player.trackTitle)
    if (titleKey.length >= 3) {
      var titleMatched = []
      for (var j = 0; j < direct.length; j++) {
        var props = nodeProps(direct[j])
        var mediaKey = normalizeKey(props["media.name"] || "")
        if (mediaKey && (mediaKey.indexOf(titleKey) !== -1 || titleKey.indexOf(mediaKey) !== -1)) {
          titleMatched.push(direct[j])
        }
      }
      if (titleMatched.length > 0) return titleMatched
    }
  }

  if (direct.length > 0) return direct

  if (generic.length > 0) {
    var allPlayers = Array.isArray(players) ? players : []
    var otherUnmatched = false
    for (var k = 0; k < allPlayers.length; k++) {
      var other = allPlayers[k]
      if (!other || playerKey(other) === playerKey(player)) continue
      if (!other.isPlaying) continue
      var matchedOther = false
      for (var m = 0; m < list.length; m++) {
        if (!streamLabelIsGeneric(rawStreamLabel(list[m])) && streamMatchesPlayer(list[m], other)) {
          matchedOther = true
          break
        }
      }
      if (!matchedOther) { otherUnmatched = true; break }
    }
    if (!otherUnmatched || generic.length === 1) return generic
  }

  return []
}

// Expects an already filtered & sorted player list from stablePlayers().
function selectActivePlayer(stableList, preferredKey, startedAt, streams) {
  var list = Array.isArray(stableList) ? stableList : []
  if (list.length === 0) return null

  var preferred = null
  for (var i = 0; i < list.length; i++) {
    if (preferredKey && playerKey(list[i]) === preferredKey) {
      preferred = list[i]
      break
    }
  }
  if (preferred && preferred.isPlaying) return preferred

  var bestPlaying = null
  var bestSerial = -1
  for (var j = 0; j < list.length; j++) {
    var p = list[j]
    if (!p.isPlaying) continue
    var serial = startedAt && startedAt[playerKey(p)] !== undefined ? startedAt[playerKey(p)] : 0
    var pProxy = isProxyPlayer(p)
    var bProxy = bestPlaying ? isProxyPlayer(bestPlaying) : true
    if (!bestPlaying || (!pProxy && bProxy) || (pProxy === bProxy && serial >= bestSerial)) {
      bestPlaying = p
      bestSerial = serial
    }
  }
  if (bestPlaying) return bestPlaying

  if (preferred) return preferred

  for (var s = 0; s < list.length; s++) {
    if (matchingStreamsFor(list[s], streams, list).length > 0 && hasShownTrack(list[s])) return list[s]
  }
  for (var t = 0; t < list.length; t++) {
    if (hasShownTrack(list[t])) return list[t]
  }
  return list[0]
}

function findHyprlandAddressFromClients(clients, snapshot) {
  if (!snapshot || !Array.isArray(clients)) return ""
  var tokens = []
  function addToken(v) {
    var full = normalizeKey(v)
    if (full && !GENERIC_WORDS[full] && tokens.indexOf(full) === -1) tokens.push(full)
    var words = String(v || "").toLowerCase().split(NON_ALNUM_RE)
    for (var w = 0; w < words.length; w++) {
      var part = words[w]
      if (part.length >= 3 && !GENERIC_WORDS[part] && tokens.indexOf(part) === -1) tokens.push(part)
    }
  }
  addToken(snapshot.desktopEntry)
  addToken(snapshot.identity)
  var dbus = String(snapshot.dbusName || "")
    .replace(/^org\.mpris\.MediaPlayer2\./, "")
    .replace(/\.instance[_0-9]+$/, "")
  addToken(dbus)

  var titleNeedle = normalizeKey(snapshot.trackTitle || "")
  var bestAddr = ""
  var bestScore = -1

  for (var i = 0; i < clients.length; i++) {
    var c = clients[i]
    if (!c || !c.address) continue

    var cls = normalizeKey(c["class"] || "")
    var initCls = normalizeKey(c.initialClass || "")
    var winTitle = normalizeKey(c.title || "")
    var score = 0

    for (var j = 0; j < tokens.length; j++) {
      var tok = tokens[j]
      if (cls === tok || initCls === tok) {
        score = Math.max(score, 100)
      } else if (cls.length >= 3 && (cls.indexOf(tok) !== -1 || tok.indexOf(cls) !== -1)) {
        score = Math.max(score, 75)
      } else if (initCls.length >= 3 && (initCls.indexOf(tok) !== -1 || tok.indexOf(initCls) !== -1)) {
        score = Math.max(score, 65)
      }
    }

    if (score > 0 && titleNeedle.length >= 3 && winTitle.indexOf(titleNeedle) !== -1) {
      score += 35
    } else if (score === 0 && titleNeedle.length >= 5 && winTitle.indexOf(titleNeedle) !== -1) {
      score = 40
    }

    if (score > bestScore) {
      bestScore = score
      bestAddr = String(c.address)
    }
  }

  if (bestScore <= 0 || !bestAddr) return ""
  return bestAddr.indexOf("0x") === 0 ? bestAddr : ("0x" + bestAddr)
}

function formatTime(seconds) {
  var total = Math.max(0, Math.floor(Number(seconds) || 0))
  var hours = Math.floor(total / 3600)
  var mins = Math.floor((total % 3600) / 60)
  var secs = total % 60
  var mStr = mins < 10 ? "0" + mins : String(mins)
  var sStr = secs < 10 ? "0" + secs : String(secs)
  return hours > 0 ? (hours + ":" + mStr + ":" + sStr) : (mStr + ":" + sStr)
}

function tooltipLabel(player) {
  if (!player) return ""
  var artist = String(player.trackArtist || "").trim()
  var title = String(player.trackTitle || "").trim()
  if (artist && title) return artist + " — " + title
  return title || artist || ""
}

function isDisallowedArtHost(host) {
  var h = String(host || "").trim().toLowerCase()
  if (!h) return true
  if (h.charAt(0) === "[" && h.charAt(h.length - 1) === "]") {
    h = h.slice(1, -1)
  }
  while (h.length > 0 && h.charAt(h.length - 1) === ".") {
    h = h.slice(0, -1)
  }
  if (!h || h === "localhost" || h.indexOf("%") !== -1) return true
  if (/(\.localhost|\.local|\.internal|\.home\.arpa)$/.test(h)) return true
  if (h.indexOf(":") !== -1) return true

  var m = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.exec(h)
  if (m) {
    var a = Number(m[1]), b = Number(m[2]), c = Number(m[3]), d = Number(m[4])
    if (a > 255 || b > 255 || c > 255 || d > 255) return true
    if (a === 0 || a === 10 || a === 127) return true
    if (a === 100 && b >= 64 && b <= 127) return true
    if (a === 169 && b === 254) return true
    if (a === 172 && b >= 16 && b <= 31) return true
    if (a === 192 && b === 168) return true
    if (a === 192 && b === 0 && (c === 0 || c === 2)) return true
    if (a === 198 && (b === 18 || b === 19)) return true
    if (a === 198 && b === 51 && c === 100) return true
    if (a === 203 && b === 0 && c === 113) return true
    if (a >= 224) return true
  }
  return false
}

function isSafeLocalArtFile(url, zenCacheOnly) {
  if (url.indexOf("file:///") !== 0) return false
  if (url.indexOf("?") !== -1 || url.indexOf("#") !== -1) return false
  if (url.indexOf("..") !== -1 || url.indexOf("\\") !== -1 || /%2e/i.test(url)) return false
  if (zenCacheOnly) {
    return /\/tps-zen-art-[A-Za-z0-9_-]+\/[a-f0-9]{24}\.(jpg|png|webp|gif|avif)$/.test(url)
  }
  return true
}

function safeArtUrl(player) {
  if (!player || !player.trackArtUrl) return ""
  var url = String(player.trackArtUrl).trim()
  if (!url || /[\r\n\x00-\x1f]/.test(url)) return ""

  // Bridged Zen tabs may only load local files validated & fetched by tps-zen-host.py
  if (isTpsZenPlayer(player)) {
    return url.length <= 2048 && isSafeLocalArtFile(url, true) ? url : ""
  }

  // Unbridged browser MPRIS players must never trigger native QML network fetches
  if (isBrowserPlayer(player)) {
    if (url.length <= 2048 && isSafeLocalArtFile(url, false)) return url
    if (url.length <= 524288 && /^data:image\/(png|jpeg|jpg|webp|gif|avif);base64,[A-Za-z0-9+/=]+$/.test(url)) {
      return url
    }
    return ""
  }

  // Native desktop players (Spotify, VLC, mpv, etc.): local files or public HTTPS:443
  if (url.length > 2048) return ""
  if (isSafeLocalArtFile(url, false)) return url

  var m = /^https:\/\/([^\/?#]+)(\/[^#]*)?$/i.exec(url)
  if (!m) return ""
  var authority = m[1]
  if (authority.indexOf("@") !== -1 || authority.charAt(0) === "[") return ""

  var host = authority
  var colonIdx = authority.lastIndexOf(":")
  if (colonIdx !== -1) {
    host = authority.slice(0, colonIdx)
    if (authority.slice(colonIdx + 1) !== "443") return ""
  }
  if (isDisallowedArtHost(host)) return ""
  return url
}
