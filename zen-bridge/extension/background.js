const HOST_NAME = "sttteampunk.tps_zen";

let port = null;
let reconnectTimer = null;
let pruneTimer = null;
const tabStates = new Map();

function ensurePort() {
  if (port) return port;
  try {
    port = browser.runtime.connectNative(HOST_NAME);
  } catch (_err) {
    port = null;
    scheduleReconnect();
    return null;
  }

  port.onMessage.addListener((msg) => {
    if (!msg || typeof msg.tabId !== "number") return;
    if (msg.cmd === "raise") {
      focusTab(msg.tabId);
      return;
    }
    browser.tabs.sendMessage(msg.tabId, msg).catch(() => {});
  });

  port.onDisconnect.addListener(() => {
    port = null;
    if (tabStates.size > 0) scheduleReconnect();
  });

  for (const state of tabStates.values()) {
    postToHost({ type: "update", ...state });
  }
  return port;
}

function scheduleReconnect() {
  if (reconnectTimer) return;
  reconnectTimer = setTimeout(() => {
    reconnectTimer = null;
    if (tabStates.size > 0) ensurePort();
  }, 1500);
}

function postToHost(payload) {
  const p = ensurePort();
  if (!p) return;
  try {
    p.postMessage(payload);
  } catch (_err) {
    port = null;
    scheduleReconnect();
  }
}

function removeTab(tabId) {
  if (tabStates.delete(tabId)) {
    postToHost({ type: "remove", tabId });
  }
  if (tabStates.size === 0 && pruneTimer) {
    clearInterval(pruneTimer);
    pruneTimer = null;
  }
}

// Passive browser-side metadata check (never wakes unloaded tabs).
function ensurePruneTimer() {
  if (pruneTimer) return;
  pruneTimer = setInterval(async () => {
    for (const tabId of Array.from(tabStates.keys())) {
      try {
        const tab = await browser.tabs.get(tabId);
        if (!tab || tab.discarded) removeTab(tabId);
      } catch (_err) {
        removeTab(tabId);
      }
    }
  }, 2500);
}

async function focusTab(tabId) {
  try {
    const tab = await browser.tabs.get(tabId);
    await browser.tabs.update(tab.id, { active: true });
    if (tab.windowId !== undefined) {
      await browser.windows.update(tab.windowId, { focused: true });
    }
  } catch (_err) {}
}

browser.runtime.onMessage.addListener((msg, sender) => {
  if (!msg || !sender || !sender.tab || typeof sender.tab.id !== "number") return;
  const tabId = sender.tab.id;

  if (sender.tab.discarded) {
    removeTab(tabId);
    return;
  }

  if (msg.type === "update") {
    const payload = {
      tabId,
      siteName: msg.siteName || "Zen",
      playing: !!msg.playing,
      loop: !!msg.loop,
      rate: Number(msg.rate) || 1.0,
      volume: Number.isFinite(msg.volume) ? msg.volume : 1.0,
      position: Number(msg.position) || 0,
      duration: Number(msg.duration) || 0,
      title: msg.title || sender.tab.title || "",
      artist: msg.artist || "",
      album: msg.album || "",
      artUrl: msg.artUrl || "",
      canGoNext: !!msg.canGoNext,
      canGoPrevious: !!msg.canGoPrevious,
      canSeek: !!msg.canSeek,
      seeked: !!msg.seeked
    };
    tabStates.set(tabId, payload);
    ensurePruneTimer();
    postToHost({ type: "update", ...payload });
  } else if (msg.type === "clear") {
    removeTab(tabId);
  }
});

browser.tabs.onRemoved.addListener((tabId) => {
  removeTab(tabId);
});

browser.tabs.onReplaced.addListener((_addedTabId, removedTabId) => {
  removeTab(removedTabId);
});

browser.tabs.onUpdated.addListener((tabId, changeInfo, tab) => {
  if (!tabStates.has(tabId)) return;
  if (changeInfo.discarded || (tab && tab.discarded) || changeInfo.status === "loading") {
    removeTab(tabId);
  }
});
