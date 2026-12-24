const api = globalThis.browser || globalThis.chrome;

const MAX_STREAMS_PER_TAB = 20;
const STREAM_EXT_RE = /\.(?:m3u8|mp4|mpd|mkv|mov|m4v|webm)(?:\?|#|$)/i;
const IGNORE_EXT_RE = /\.(?:ts|m4s|jpg|jpeg|png|gif|webp|svg|ico|css|js|json|woff2?|ttf|map)(?:\?|#|$)/i;
const STREAM_MIME_RE = /(?:application\/(?:vnd\.apple\.mpegurl|x-mpegurl|dash\+xml)|video\/(?:mp4|x-matroska|webm|quicktime))/i;

const tabStreams = new Map();
const pendingHeaders = new Map();

function detectFormat(url, contentType = "") {
  const lowerUrl = (url || "").toLowerCase();
  const lowerMime = (contentType || "").toLowerCase();
  if (lowerUrl.includes(".m3u8") || lowerUrl.includes("/hls/") || lowerMime.includes("mpegurl")) return "hls";
  if (lowerUrl.includes(".mpd") || lowerUrl.includes("dash%2bxml") || lowerMime.includes("dash+xml")) return "dash";
  if (
    lowerUrl.includes(".mp4") ||
    lowerUrl.includes(".m4v") ||
    lowerUrl.includes(".mov") ||
    lowerUrl.includes("mime=video/mp4") ||
    lowerUrl.includes("mime=video%2fmp4") ||
    lowerUrl.includes("videoplayback") ||
    lowerMime.includes("video/mp4")
  ) {
    return "mp4";
  }
  if (lowerUrl.includes(".mkv") || lowerMime.includes("matroska")) return "mkv";
  if (lowerUrl.includes(".webm") || lowerMime.includes("webm")) return "webm";
  return "";
}

function isGenericTitle(title) {
  const t = String(title || "").trim().toLowerCase();
  return !t || t === "youtube" || t === "video" || t === "player" || t === "embed";
}

function getHeaderValue(headers, targetName) {
  if (!Array.isArray(headers)) return "";
  const lower = targetName.toLowerCase();
  const found = headers.find((h) => (h.name || "").toLowerCase() === lower);
  return found && found.value ? String(found.value) : "";
}

function updateBadge(tabId) {
  const list = tabStreams.get(tabId) || [];
  const text = list.length > 0 ? String(Math.min(list.length, 99)) : "";
  try {
    api.action.setBadgeText({ tabId, text });
    if (text) {
      api.action.setBadgeBackgroundColor({ tabId, color: "#10b981" });
    }
  } catch {
    // Ignore closed tabs.
  }
}

function addStream(tabId, entry) {
  if (tabId < 0 || !entry.url || !/^https?:\/\//i.test(entry.url)) return;
  const current = tabStreams.get(tabId) || [];
  const existingIdx = current.findIndex((item) => item.url === entry.url);
  if (existingIdx >= 0) {
    const merged = {
      ...current[existingIdx],
      ...entry,
      referer: entry.referer || current[existingIdx].referer || "",
      userAgent: entry.userAgent || current[existingIdx].userAgent || "",
      format: entry.format || current[existingIdx].format || "",
    };
    current.splice(existingIdx, 1);
    current.unshift(merged);
  } else {
    current.unshift({
      url: entry.url,
      format: entry.format || detectFormat(entry.url, entry.contentType),
      referer: entry.referer || "",
      userAgent: entry.userAgent || "",
      title: entry.title || "",
      detectedAt: Date.now(),
    });
  }
  if (current.length > MAX_STREAMS_PER_TAB) {
    current.length = MAX_STREAMS_PER_TAB;
  }
  tabStreams.set(tabId, current);
  updateBadge(tabId);
}

function registerBeforeSendHeaders(listener) {
  const filter = { urls: ["<all_urls>"] };
  try {
    api.webRequest.onBeforeSendHeaders.addListener(listener, filter, ["requestHeaders", "extraHeaders"]);
  } catch {
    api.webRequest.onBeforeSendHeaders.addListener(listener, filter, ["requestHeaders"]);
  }
}

registerBeforeSendHeaders(
  (details) => {
    if (details.tabId < 0 || !details.url) return;
    if (!/^https?:\/\//i.test(details.url) || IGNORE_EXT_RE.test(details.url)) return;

    const referer = getHeaderValue(details.requestHeaders, "referer");
    const userAgent = getHeaderValue(details.requestHeaders, "user-agent");
    if (referer || userAgent) {
      pendingHeaders.set(details.requestId, { referer, userAgent });
    }

    if (STREAM_EXT_RE.test(details.url) || /mpegurl|\/hls\//i.test(details.url)) {
      addStream(details.tabId, {
        url: details.url,
        format: detectFormat(details.url),
        referer,
        userAgent,
      });
    }
  }
);

api.webRequest.onHeadersReceived.addListener(
  (details) => {
    const hdr = pendingHeaders.get(details.requestId);
    pendingHeaders.delete(details.requestId);
    if (details.tabId < 0 || !details.url) return;
    if (!/^https?:\/\//i.test(details.url) || IGNORE_EXT_RE.test(details.url)) return;

    const contentType = getHeaderValue(details.responseHeaders, "content-type");
    if (STREAM_MIME_RE.test(contentType)) {
      addStream(details.tabId, {
        url: details.url,
        contentType,
        format: detectFormat(details.url, contentType),
        referer: hdr ? hdr.referer : "",
        userAgent: hdr ? hdr.userAgent : "",
      });
    }
  },
  { urls: ["<all_urls>"] },
  ["responseHeaders"]
);

api.webRequest.onErrorOccurred.addListener(
  (details) => {
    pendingHeaders.delete(details.requestId);
  },
  { urls: ["<all_urls>"] }
);

api.tabs.onRemoved.addListener((tabId) => {
  tabStreams.delete(tabId);
});

api.tabs.onUpdated.addListener((tabId, changeInfo) => {
  if (changeInfo.status === "loading" && changeInfo.url) {
    tabStreams.delete(tabId);
    updateBadge(tabId);
  }
});

async function getSettings() {
  const data = await api.storage.local.get({
    rokuIp: "",
    rokuPort: 8200,
    showOverlayButton: true,
  });
  return {
    rokuIp: String(data.rokuIp || "").trim(),
    rokuPort: Number(data.rokuPort) || 8200,
    showOverlayButton: data.showOverlayButton !== false,
  };
}

function buildBaseUrl(settings) {
  return `http://${settings.rokuIp}:${settings.rokuPort}`;
}

async function fetchWithTimeout(url, options = {}, timeoutMs = 4500) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(url, { ...options, signal: controller.signal });
  } finally {
    clearTimeout(timer);
  }
}

async function handleMessage(msg, sender) {
  const senderTabId = sender && sender.tab && typeof sender.tab.id === "number" ? sender.tab.id : -1;

  switch (msg.type) {
    case "getSettings":
      return { ok: true, settings: await getSettings() };

    case "saveSettings": {
      const rokuIp = String(msg.rokuIp || "").trim();
      const portNum = Number.parseInt(String(msg.rokuPort || "8200"), 10);
      const rokuPort = Number.isFinite(portNum) && portNum > 0 && portNum <= 65535 ? portNum : 8200;
      const showOverlayButton = msg.showOverlayButton !== false;
      await api.storage.local.set({ rokuIp, rokuPort, showOverlayButton });
      return { ok: true, settings: { rokuIp, rokuPort, showOverlayButton } };
    }

    case "registerStream": {
      const targetTabId = typeof msg.tabId === "number" ? msg.tabId : senderTabId;
      if (targetTabId >= 0 && msg.url) {
        addStream(targetTabId, {
          url: msg.url,
          format: msg.format || detectFormat(msg.url),
          referer: msg.referer || (sender && sender.url) || "",
          userAgent: msg.userAgent || "",
          title: msg.title || (sender && sender.tab && sender.tab.title) || "",
        });
      }
      return { ok: true };
    }

    case "getBestStream": {
      const targetTabId = typeof msg.tabId === "number" ? msg.tabId : senderTabId;
      const list = tabStreams.get(targetTabId) || [];
      if (list.length === 0) return { ok: false, stream: null };
      const best =
        list.find((s) => s.format === "hls" || s.format === "dash") ||
        list.find((s) => s.format === "mp4" || s.format === "mkv") ||
        list[0];
      return { ok: true, stream: best };
    }

    case "getStreams": {
      const list = tabStreams.get(msg.tabId) || [];
      return { ok: true, streams: list };
    }

    case "clearStreams": {
      tabStreams.delete(msg.tabId);
      updateBadge(msg.tabId);
      return { ok: true };
    }

    case "getStatus": {
      const settings = await getSettings();
      if (!settings.rokuIp) return { ok: false, error: "IP da Roku não configurado." };
      try {
        const res = await fetchWithTimeout(`${buildBaseUrl(settings)}/status`, {}, 2500);
        if (!res.ok) return { ok: false, error: `HTTP ${res.status}` };
        const data = await res.json();
        return { ok: true, status: data };
      } catch {
        return { ok: false, error: "Roku inacessível (verifique IP e se o app está aberto)." };
      }
    }

    case "castToRoku": {
      const settings = await getSettings();
      if (!settings.rokuIp) return { ok: false, error: "Configure o IP da Roku primeiro." };
      const tabTitle = sender && sender.tab && sender.tab.title ? sender.tab.title : "";
      const resolvedTitle =
        msg.isTopFrame === false || isGenericTitle(msg.title)
          ? tabTitle || msg.title || ""
          : msg.title || tabTitle || "";
      const payload = {
        url: msg.url,
        title: resolvedTitle,
        format: msg.format || detectFormat(msg.url),
        subtitle: msg.subtitle || "",
        referer: msg.referer || "",
        userAgent: msg.userAgent || "",
      };
      try {
        const res = await fetchWithTimeout(`${buildBaseUrl(settings)}/api/play`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(payload),
        });
        if (!res.ok) return { ok: false, error: `Roku respondeu HTTP ${res.status}` };
        return { ok: true };
      } catch {
        return { ok: false, error: "Falha ao conectar na Roku." };
      }
    }

    case "controlRoku": {
      const settings = await getSettings();
      if (!settings.rokuIp) return { ok: false, error: "Configure o IP da Roku primeiro." };
      try {
        const res = await fetchWithTimeout(`${buildBaseUrl(settings)}/api/control`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            action: msg.action,
            targetSec: msg.targetSec,
          }),
        });
        if (!res.ok) return { ok: false, error: `HTTP ${res.status}` };
        return { ok: true };
      } catch {
        return { ok: false, error: "Falha ao enviar comando." };
      }
    }

    default:
      return { ok: false, error: "Unknown message" };
  }
}

api.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  handleMessage(msg, sender)
    .then(sendResponse)
    .catch((err) => sendResponse({ ok: false, error: String(err && err.message ? err.message : err) }));
  return true;
});
