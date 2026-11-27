(() => {
  "use strict";

  const actionHandlers = new Map();
  let activeEl = null;
  let everPlayedUnmuted = false;
  let lastSentJson = "";
  let syncTimer = null;

  // Hook MediaSession.setActionHandler in page context via Xray (no CSP issues).
  function installMediaSessionHook() {
    try {
      const pageWin = window.wrappedJSObject;
      if (!pageWin || !pageWin.navigator || !pageWin.navigator.mediaSession) return;
      const ms = pageWin.navigator.mediaSession;
      if (ms.__tpsHooked) return;
      const orig = ms.setActionHandler.bind(ms);
      ms.setActionHandler = exportFunction(function (action, handler) {
        if (typeof action === "string") {
          if (typeof handler === "function") actionHandlers.set(action, handler);
          else actionHandlers.delete(action);
        }
        return orig(action, handler);
      }, pageWin);
      ms.__tpsHooked = true;
    } catch (_err) {}
  }

  installMediaSessionHook();

  function getSiteName() {
    const host = (location.hostname || "").toLowerCase().replace(/^www\./, "");
    if (host === "music.youtube.com") return "YT Music";
    if (host === "youtube.com" || host === "m.youtube.com" || host === "youtu.be") return "YouTube";
    if (host === "soundcloud.com" || host.endsWith(".soundcloud.com")) return "SoundCloud";
    if (host === "bandcamp.com" || host.endsWith(".bandcamp.com")) return "Bandcamp";
    if (host === "twitch.tv" || host.endsWith(".twitch.tv")) return "Twitch";
    if (host === "vk.com" || host === "vk.ru" || host === "vkvideo.ru" || host.endsWith(".vk.com")) return "VK";
    if (host === "music.yandex.ru" || host === "music.yandex.com") return "Yandex Music";
    if (!host) return "Zen";
    const parts = host.split(".");
    const base = parts.length >= 2 ? parts[parts.length - 2] : parts[0];
    if (!base) return "Zen";
    return base.charAt(0).toUpperCase() + base.slice(1);
  }

  function isYouTubeHost() {
    const host = (location.hostname || "").toLowerCase();
    return host.endsWith("youtube.com") || host === "youtu.be";
  }

  function isYouTubeMusic() {
    return (location.hostname || "").toLowerCase() === "music.youtube.com";
  }

  function cleanDocTitle() {
    let t = (document.title || "").trim();
    t = t.replace(/^\(\d+\)\s*/, "");
    t = t.replace(/\s*[-|–]\s*(YouTube Music|YouTube|SoundCloud|Twitch|VK)\s*$/i, "");
    return t.trim();
  }

  function extractYouTubeVideoId() {
    if (!isYouTubeHost()) return "";
    try {
      const url = new URL(location.href);
      const v = url.searchParams.get("v");
      if (v) return v;
      const m = url.pathname.match(/^\/(shorts|live|embed)\/([A-Za-z0-9_-]{6,})/);
      if (m) return m[2];
    } catch (_err) {}
    return "";
  }

  function pickArtworkUrl(artworkList) {
    if (!artworkList || !artworkList.length) return "";
    let bestSrc = "";
    let bestArea = -1;
    for (let i = 0; i < artworkList.length; i++) {
      const item = artworkList[i];
      if (!item || !item.src) continue;
      const sizes = String(item.sizes || "");
      const m = sizes.match(/(\d+)x(\d+)/);
      const area = m ? Number(m[1]) * Number(m[2]) : 0;
      if (!bestSrc || area >= bestArea) {
        bestSrc = String(item.src);
        bestArea = area;
      }
    }
    return bestSrc;
  }

  function readMetadata() {
    let title = "";
    let artist = "";
    let album = "";
    let artUrl = "";

    try {
      const ms = window.wrappedJSObject?.navigator?.mediaSession;
      const md = ms && ms.metadata;
      if (md) {
        title = String(md.title || "").trim();
        artist = String(md.artist || "").trim();
        album = String(md.album || "").trim();
        artUrl = pickArtworkUrl(md.artwork);
      }
    } catch (_err) {}

    if (!title) title = cleanDocTitle();

    if (!artist && isYouTubeHost() && !isYouTubeMusic()) {
      const ch = document.querySelector("ytd-watch-metadata ytd-channel-name a, #owner #channel-name a");
      if (ch && ch.textContent) artist = ch.textContent.trim();
    }

    if (!artUrl) {
      const vid = extractYouTubeVideoId();
      if (vid) {
        artUrl = `https://i.ytimg.com/vi/${vid}/hqdefault.jpg`;
      } else {
        const og = document.querySelector('meta[property="og:image"], meta[name="twitter:image"]');
        if (og && og.content) artUrl = og.content;
      }
    }

    return { title, artist, album, artUrl };
  }

  function isYouTubeLive() {
    if (!isYouTubeHost() || isYouTubeMusic()) return false;
    const currentVid = extractYouTubeVideoId();
    try {
      const ytPlayer = window.wrappedJSObject?.document?.getElementById("movie_player");
      if (ytPlayer) {
        if (typeof ytPlayer.getPlayerResponse === "function") {
          const pr = ytPlayer.getPlayerResponse();
          const vd = pr && pr.videoDetails;
          if (vd && (!currentVid || !vd.videoId || vd.videoId === currentVid)) {
            if (vd.isLive === true) return true;
            if (vd.isLive === false || vd.isLiveContent === false) return false;
          }
        }
        if (typeof ytPlayer.getVideoData === "function") {
          const data = ytPlayer.getVideoData();
          if (data && (!currentVid || !data.video_id || data.video_id === currentVid)) {
            if (data.isLive === true) return true;
            if (data.isLive === false) return false;
          }
        }
      }
    } catch (_err) {}

    const badge = document.querySelector(".ytp-live-badge");
    if (badge && badge.offsetParent !== null) {
      const style = window.getComputedStyle(badge);
      if (style && style.display !== "none" && style.visibility !== "hidden") {
        return true;
      }
    }
    return false;
  }

  function isLiveMedia(el) {
    if (!el) return false;
    if (el.duration === Infinity) return true;
    return isYouTubeLive();
  }

  function getMediaDuration(el) {
    if (!el || isLiveMedia(el)) return 0;
    if (Number.isFinite(el.duration) && el.duration > 0) return el.duration;
    try {
      if (el.seekable && el.seekable.length > 0) {
        const end = el.seekable.end(el.seekable.length - 1);
        if (Number.isFinite(end) && end > 0) return end;
      }
    } catch (_err) {}
    return 0;
  }
  function hasValidMedia(el) {
    if (!el || !el.isConnected) return false;
    if (el.readyState === 0 && !el.currentSrc) return false;
    if (isYouTubeHost() && !isYouTubeMusic()) {
      const p = location.pathname || "/";
      const onMediaRoute = p.startsWith("/watch") || p.startsWith("/shorts/") || p.startsWith("/live/");
      if (!onMediaRoute && el.paused) return false;
    }
    return true;
  }

  function findBestMediaElement() {
    if (activeEl && hasValidMedia(activeEl)) return activeEl;
    const nodes = document.querySelectorAll("video, audio");
    let best = null;
    for (const el of nodes) {
      if (!hasValidMedia(el)) continue;
      if (!el.paused && !el.ended && !el.muted && el.volume > 0) return el;
      if (!best) best = el;
    }
    return best;
  }

  function clearTab() {
    if (!everPlayedUnmuted && !lastSentJson) return;
    everPlayedUnmuted = false;
    activeEl = null;
    lastSentJson = "";
    browser.runtime.sendMessage({ type: "clear" }).catch(() => {});
  }

  function isElementVisible(el) {
    return !!(el && el.offsetParent !== null && !el.disabled && el.getAttribute("aria-disabled") !== "true");
  }

  function canTriggerNext() {
    if (actionHandlers.has("nexttrack")) return true;
    if (isYouTubeHost() && isElementVisible(document.querySelector(".ytp-next-button"))) return true;
    return false;
  }

  function canTriggerPrevious() {
    if (actionHandlers.has("previoustrack")) return true;
    if (isYouTubeHost() && isElementVisible(document.querySelector(".ytp-prev-button"))) return true;
    return !!(activeEl && getMediaDuration(activeEl) > 0);
  }

  function pushState(force = false, seeked = false) {
    if (!everPlayedUnmuted) return;
    const el = findBestMediaElement();
    if (!el) {
      clearTab();
      return;
    }
    activeEl = el;

    const meta = readMetadata();
    const duration = getMediaDuration(el);
    const position = Number.isFinite(el.currentTime) ? Math.max(0, el.currentTime) : 0;
    const playing = !el.paused && !el.ended;
    const volume = el.muted ? 0 : Math.max(0, Math.min(1, Number(el.volume) || 0));

    const payload = {
      type: "update",
      siteName: getSiteName(),
      playing,
      loop: !!el.loop,
      rate: Number.isFinite(el.playbackRate) && el.playbackRate > 0 ? el.playbackRate : 1.0,
      volume,
      position,
      duration,
      title: meta.title,
      artist: meta.artist,
      album: meta.album,
      artUrl: meta.artUrl,
      canGoNext: canTriggerNext(),
      canGoPrevious: canTriggerPrevious(),
      canSeek: duration > 0,
      seeked
    };

    // Deduplicate steady-state snapshots (ignoring sub-second position drift).
    const keyPayload = { ...payload, position: Math.floor(position / 2), seeked: false };
    const serialized = JSON.stringify(keyPayload);
    if (!force && !seeked && serialized === lastSentJson) return;
    lastSentJson = serialized;

    browser.runtime.sendMessage(payload).catch(() => {});
  }

  function invokeActionHandler(name, details) {
    const fn = actionHandlers.get(name);
    if (typeof fn !== "function") return false;
    try {
      const arg = details ? cloneInto(details, window.wrappedJSObject) : undefined;
      fn(arg);
      return true;
    } catch (_err) {
      return false;
    }
  }

  function setTabVolume(el, vol) {
    const clamped = Math.max(0, Math.min(1, Number(vol) || 0));
    if (isYouTubeHost()) {
      try {
        const ytPlayer = window.wrappedJSObject?.document?.getElementById("movie_player");
        if (ytPlayer && typeof ytPlayer.setVolume === "function") {
          if (clamped <= 0.001) {
            ytPlayer.setVolume(0);
            if (typeof ytPlayer.mute === "function") ytPlayer.mute();
          } else {
            if (typeof ytPlayer.unMute === "function") ytPlayer.unMute();
            ytPlayer.setVolume(Math.round(clamped * 100));
          }
        }
      } catch (_err) {}
    }
    el.muted = clamped <= 0.001;
    el.volume = clamped;
  }

  // Capture-phase listeners catch dynamically created <video>/<audio> elements.
  function onMediaEvent(ev) {
    const el = ev.target;
    if (!(el instanceof HTMLMediaElement)) return;
    if (el.readyState === 0 && !el.currentSrc) {
      if (el === activeEl) clearTab();
      return;
    }

    const unmutedPlaying = !el.paused && !el.ended && !el.muted && el.volume > 0;
    if (unmutedPlaying) {
      activeEl = el;
      everPlayedUnmuted = true;
    } else if (!everPlayedUnmuted) {
      return;
    } else if (el !== activeEl) {
      return;
    }

    const isSeek = ev.type === "seeked";
    const isImportant = ev.type !== "timeupdate";
    pushState(isImportant, isSeek);
  }

  const EVENTS = [
    "play", "playing", "pause", "ended", "volumechange",
    "durationchange", "loadedmetadata", "ratechange", "seeked", "emptied"
  ];
  for (const name of EVENTS) {
    document.addEventListener(name, onMediaEvent, { capture: true, passive: true });
  }

  // YouTube SPA navigation & delayed MediaSession metadata catch-up.
  window.addEventListener("yt-navigate-finish", () => {
    installMediaSessionHook();
    setTimeout(() => {
      if (everPlayedUnmuted) pushState(true, false);
    }, 500);
  });

  window.addEventListener("popstate", () => {
    setTimeout(() => {
      if (everPlayedUnmuted) pushState(true, false);
    }, 300);
  });

  syncTimer = setInterval(() => {
    if (!everPlayedUnmuted) return;
    pushState(false, false);
  }, 1500);

  window.addEventListener("pagehide", () => {
    clearTab();
  });

  // Commands arriving from native MPRIS host via background.js.
  browser.runtime.onMessage.addListener((msg) => {
    if (!msg || !msg.cmd) return;
    const el = findBestMediaElement();
    if (!el) return;
    activeEl = el;

    switch (msg.cmd) {
      case "play":
        el.play().catch(() => invokeActionHandler("play"));
        break;
      case "pause":
        el.pause();
        break;
      case "playPause":
        if (el.paused || el.ended) el.play().catch(() => invokeActionHandler("play"));
        else el.pause();
        break;
      case "next":
        if (!invokeActionHandler("nexttrack", { action: "nexttrack" })) {
          const btn = document.querySelector(".ytp-next-button, .skipControl__next");
          if (btn) btn.click();
        }
        break;
      case "previous":
        if (el.currentTime > 4 && !actionHandlers.has("previoustrack")) {
          el.currentTime = 0;
        } else if (!invokeActionHandler("previoustrack", { action: "previoustrack" })) {
          const btn = document.querySelector(".ytp-prev-button, .skipControl__previous");
          if (isElementVisible(btn)) btn.click();
          else el.currentTime = 0;
        }
        break;
      case "setPosition": {
        if (isLiveMedia(el)) break;
        const dur = getMediaDuration(el);
        const pos = Math.max(0, Number(msg.position) || 0);
        el.currentTime = dur > 0 ? Math.min(dur, pos) : pos;
        pushState(true, true);
        break;
      }
      case "setVolume":
        setTabVolume(el, msg.volume);
        pushState(true, false);
        break;
      case "setLoop":
        el.loop = !!msg.loop;
        pushState(true, false);
        break;
    }
  });
})();
