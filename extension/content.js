(() => {
  if (window.__rokuDlnaContentLoaded) return;
  window.__rokuDlnaContentLoaded = true;

  const api = globalThis.browser || globalThis.chrome;
  const HOOK_SOURCE = "roku-dlna-receiver-hook";
  const MIN_WIDTH = 200;
  const MIN_HEIGHT = 120;

  let overlayEnabled = true;
  let rafId = null;
  let lastLocalStream = null;
  let lastCastAt = 0;
  let castInFlight = false;
  const trackedVideos = new Map(); // video -> { host, btn, airplayBtn, toast, hideTimer }

  function isAppleSystem() {
    const ua = navigator.userAgent || "";
    const plat = navigator.platform || "";
    if (/iPhone|iPad|iPod|Macintosh|Mac OS X/i.test(ua)) return true;
    if (/Mac|iPhone|iPad|iPod/i.test(plat)) return true;
    return false;
  }

  function supportsAirPlay(video) {
    return isAppleSystem() && video && typeof video.webkitShowPlaybackTargetPicker === "function";
  }

  function allowAirPlay(video) {
    if (!isAppleSystem() || !video) return;
    try {
      if (video.getAttribute("x-webkit-airplay") === "deny") {
        video.setAttribute("x-webkit-airplay", "allow");
      } else if (!video.hasAttribute("x-webkit-airplay")) {
        video.setAttribute("x-webkit-airplay", "allow");
      }
      if (video.hasAttribute("disableRemotePlayback")) {
        video.removeAttribute("disableRemotePlayback");
      }
      if ("disableRemotePlayback" in video && video.disableRemotePlayback) {
        video.disableRemotePlayback = false;
      }
    } catch {
      // Ignore restricted attributes.
    }
  }

  function isFullscreen() {
    if (document.fullscreenElement || document.webkitFullscreenElement || document.mozFullScreenElement) {
      return true;
    }
    for (const video of trackedVideos.keys()) {
      if (video.webkitDisplayingFullscreen) return true;
    }
    return false;
  }

  function safeSendMessage(payload) {
    try {
      return Promise.resolve(api.runtime.sendMessage(payload));
    } catch {
      return Promise.resolve({ ok: false, error: "Extensão desconectada." });
    }
  }

  function detectFormat(url) {
    const lower = (url || "").toLowerCase();
    if (lower.includes(".m3u8") || lower.includes("mpegurl") || lower.includes("/hls/")) return "hls";
    if (lower.includes(".mpd") || lower.includes("dash+xml") || lower.includes("dash%2bxml")) return "dash";
    if (
      lower.includes(".mp4") ||
      lower.includes(".m4v") ||
      lower.includes(".mov") ||
      lower.includes("mime=video/mp4") ||
      lower.includes("mime=video%2fmp4") ||
      lower.includes("videoplayback")
    ) {
      return "mp4";
    }
    if (lower.includes(".mkv") || lower.includes("matroska")) return "mkv";
    if (lower.includes(".webm")) return "webm";
    return "";
  }

  function registerStream(rawUrl, extra = {}) {
    if (!rawUrl || typeof rawUrl !== "string") return;
    let absUrl = rawUrl;
    try {
      absUrl = new URL(rawUrl, location.href).toString();
    } catch {
      return;
    }
    if (!/^https?:\/\//i.test(absUrl)) return;
    const stream = {
      url: absUrl,
      format: extra.format || detectFormat(absUrl),
      referer: extra.referer || location.href,
      userAgent: extra.userAgent || navigator.userAgent,
      title: extra.title || document.title || "",
    };
    lastLocalStream = stream;
    safeSendMessage({ type: "registerStream", ...stream }).catch(() => {});
  }

  function inspectVideoSources(video) {
    if (!video) return "";
    const candidates = [];
    if (video.currentSrc) candidates.push(video.currentSrc);
    if (video.src) candidates.push(video.src);
    const sources = video.querySelectorAll("source[src]");
    for (const s of sources) {
      if (s.src) candidates.push(s.src);
    }
    for (const candidate of candidates) {
      if (/^https?:\/\//i.test(candidate)) {
        registerStream(candidate);
        return candidate;
      }
    }
    return "";
  }

  function injectPageHook() {
    try {
      const script = document.createElement("script");
      script.src = api.runtime.getURL("page_hook.js");
      script.async = false;
      (document.documentElement || document.head || document.body).appendChild(script);
      script.onload = () => script.remove();
    } catch {
      // Blocked by strict CSP; webRequest + DOM scanning still work.
    }
  }

  function showToast(entry, text, isError) {
    if (!entry) return;
    if (entry.hideTimer) clearTimeout(entry.hideTimer);
    entry.toast.textContent = text;
    entry.toast.className = `toast show ${isError ? "err" : "ok"}`;
    entry.hideTimer = setTimeout(() => {
      entry.toast.className = "toast";
    }, 3000);
  }

  async function handleCastClick(video, entry) {
    const now = Date.now();
    if (castInFlight || now - lastCastAt < 1500) return;
    castInFlight = true;
    lastCastAt = now;
    entry.btn.disabled = true;
    showToast(entry, "Buscando stream...", false);

    try {
      const directUrl = inspectVideoSources(video);
      let target = directUrl
        ? {
            url: directUrl,
            format: detectFormat(directUrl),
            referer: location.href,
            userAgent: navigator.userAgent,
            title: document.title || "",
          }
        : lastLocalStream;

      if (!target) {
        const res = await safeSendMessage({ type: "getBestStream" });
        if (res && res.ok && res.stream) {
          target = res.stream;
        }
      }

      if (!target || !target.url) {
        showToast(entry, "Dê play no vídeo primeiro.", true);
        return;
      }

      const castRes = await safeSendMessage({
        type: "castToRoku",
        url: target.url,
        format: target.format || detectFormat(target.url),
        title: window === window.top ? document.title || target.title || "" : "",
        isTopFrame: window === window.top,
        referer: target.referer || location.href,
        userAgent: target.userAgent || navigator.userAgent,
      });

      if (castRes && castRes.ok) {
        showToast(entry, "Transmitindo na Roku!", false);
      } else {
        showToast(entry, (castRes && castRes.error) || "Erro ao transmitir.", true);
      }
    } finally {
      castInFlight = false;
      entry.btn.disabled = false;
    }
  }

  function createOverlay(video) {
    const host = document.createElement("div");
    host.setAttribute("data-roku-dlna-overlay", "1");
    host.style.cssText =
      "position:fixed;z-index:2147483646;pointer-events:none;top:0;left:0;display:none;";

    const shadow = host.attachShadow({ mode: "closed" });
    const style = document.createElement("style");
    style.textContent = `
      .wrap {
        display: flex;
        align-items: center;
        gap: 6px;
        flex-direction: row-reverse;
        pointer-events: none;
        font-family: system-ui, -apple-system, sans-serif;
      }
      button {
        pointer-events: auto;
        width: 38px;
        height: 38px;
        border-radius: 999px;
        border: 1px solid rgba(56, 189, 248, 0.55);
        background: rgba(11, 17, 32, 0.72);
        color: #f8fafc;
        display: inline-flex;
        align-items: center;
        justify-content: center;
        cursor: pointer;
        opacity: 0.65;
        transition: opacity .15s ease, transform .15s ease, background .15s ease;
        backdrop-filter: blur(4px);
        -webkit-backdrop-filter: blur(4px);
        box-shadow: 0 2px 8px rgba(0, 0, 0, 0.4);
        padding: 0;
      }
      button:hover, button:focus-visible, button:active {
        opacity: 1;
        transform: scale(1.06);
        background: rgba(16, 185, 129, 0.92);
        border-color: rgba(255, 255, 255, 0.85);
      }
      button:disabled {
        opacity: 0.5;
        cursor: wait;
      }
      svg {
        width: 20px;
        height: 20px;
        display: block;
      }
      .toast {
        pointer-events: none;
        font-size: 12px;
        font-weight: 600;
        padding: 5px 10px;
        border-radius: 8px;
        white-space: nowrap;
        opacity: 0;
        transition: opacity .18s ease;
        box-shadow: 0 2px 8px rgba(0, 0, 0, 0.45);
      }
      .toast.show { opacity: 1; }
      .toast.ok { background: rgba(6, 78, 59, 0.95); color: #a7f3d0; }
      .toast.err { background: rgba(127, 29, 29, 0.95); color: #fecaca; }
    `;

    const wrap = document.createElement("div");
    wrap.className = "wrap";

    const btn = document.createElement("button");
    btn.type = "button";
    btn.title = "Transmitir para Roku DLNA";
    btn.setAttribute("aria-label", "Transmitir para Roku DLNA");
    btn.innerHTML =
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' +
      '<path d="M2 16.1A5 5 0 0 1 5.9 20"/>' +
      '<path d="M2 12.05A9 9 0 0 1 9.95 20"/>' +
      '<path d="M2 8V6a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-6"/>' +
      '<line x1="2" y1="20" x2="2.01" y2="20"/>' +
      "</svg>";

    let airplayBtn = null;
    if (supportsAirPlay(video)) {
      airplayBtn = document.createElement("button");
      airplayBtn.type = "button";
      airplayBtn.title = "AirPlay";
      airplayBtn.setAttribute("aria-label", "Transmitir via AirPlay");
      airplayBtn.innerHTML =
        '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' +
        '<path d="M5 17H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2h-1"/>' +
        '<polygon points="12 15 17 21 7 21 12 15" fill="currentColor" stroke="none"/>' +
        "</svg>";
    }

    const toast = document.createElement("span");
    toast.className = "toast";

    const entry = { host, btn, airplayBtn, toast, hideTimer: null };

    btn.addEventListener("click", (ev) => {
      ev.preventDefault();
      ev.stopPropagation();
      ev.stopImmediatePropagation();
      handleCastClick(video, entry);
    });
    btn.addEventListener("pointerdown", (ev) => {
      ev.stopPropagation();
    });

    wrap.appendChild(btn);
    if (airplayBtn) {
      airplayBtn.addEventListener("click", (ev) => {
        ev.preventDefault();
        ev.stopPropagation();
        ev.stopImmediatePropagation();
        allowAirPlay(video);
        try {
          video.webkitShowPlaybackTargetPicker();
        } catch {
          showToast(entry, "AirPlay indisponível neste vídeo.", true);
        }
      });
      airplayBtn.addEventListener("pointerdown", (ev) => {
        ev.stopPropagation();
      });
      wrap.appendChild(airplayBtn);
    }
    wrap.appendChild(toast);
    shadow.appendChild(style);
    shadow.appendChild(wrap);
    (document.body || document.documentElement).appendChild(host);
    return entry;
  }

  function attachVideo(video) {
    if (!video || trackedVideos.has(video)) return;
    allowAirPlay(video);
    const entry = createOverlay(video);
    trackedVideos.set(video, entry);

    const onEvent = () => {
      inspectVideoSources(video);
      scheduleUpdate();
    };
    video.addEventListener("play", onEvent, { passive: true });
    video.addEventListener("loadedmetadata", onEvent, { passive: true });
    video.addEventListener("loadeddata", onEvent, { passive: true });
    video.addEventListener("webkitbeginfullscreen", scheduleUpdate, { passive: true });
    video.addEventListener("webkitendfullscreen", scheduleUpdate, { passive: true });
    inspectVideoSources(video);
    scheduleUpdate();
  }

  function updatePositions() {
    rafId = null;
    const fs = isFullscreen();
    const vw = window.innerWidth || document.documentElement.clientWidth || 0;
    const vh = window.innerHeight || document.documentElement.clientHeight || 0;

    for (const [video, entry] of trackedVideos.entries()) {
      if (!video.isConnected) {
        entry.host.remove();
        trackedVideos.delete(video);
        continue;
      }
      if (!overlayEnabled || fs) {
        entry.host.style.display = "none";
        continue;
      }
      const rect = video.getBoundingClientRect();
      const visible =
        rect.width >= MIN_WIDTH &&
        rect.height >= MIN_HEIGHT &&
        rect.bottom > 40 &&
        rect.top < vh - 40 &&
        rect.right > 40 &&
        rect.left < vw - 40;

      if (!visible) {
        entry.host.style.display = "none";
        continue;
      }

      const style = window.getComputedStyle(video);
      if (style.visibility === "hidden" || style.display === "none" || style.opacity === "0") {
        entry.host.style.display = "none";
        continue;
      }

      entry.host.style.display = "block";
      const top = Math.max(8, Math.min(vh - 48, rect.top + 10));
      const right = Math.max(8, Math.min(vw - 48, vw - rect.right + 10));
      entry.host.style.top = `${Math.round(top)}px`;
      entry.host.style.right = `${Math.round(right)}px`;
      entry.host.style.left = "auto";
    }
  }

  function scheduleUpdate() {
    if (rafId !== null) return;
    rafId = requestAnimationFrame(updatePositions);
  }

  function scanVideos() {
    const videos = document.querySelectorAll("video");
    for (const v of videos) attachVideo(v);
    scheduleUpdate();
  }

  window.addEventListener("message", (ev) => {
    const data = ev.data;
    if (!data || data.source !== HOOK_SOURCE || data.type !== "streamDetected") return;
    registerStream(data.url, data);
  });

  window.addEventListener("scroll", scheduleUpdate, { passive: true, capture: true });
  window.addEventListener("resize", scheduleUpdate, { passive: true });
  document.addEventListener("fullscreenchange", scheduleUpdate, { passive: true });
  document.addEventListener("webkitfullscreenchange", scheduleUpdate, { passive: true });
  document.addEventListener("mozfullscreenchange", scheduleUpdate, { passive: true });

  api.storage.onChanged.addListener((changes, area) => {
    if (area === "local" && changes.showOverlayButton) {
      overlayEnabled = changes.showOverlayButton.newValue !== false;
      scheduleUpdate();
    }
  });

  safeSendMessage({ type: "getSettings" }).then((res) => {
    if (res && res.ok && res.settings) {
      overlayEnabled = res.settings.showOverlayButton !== false;
      scheduleUpdate();
    }
  });

  injectPageHook();
  scanVideos();

  const mo = new MutationObserver(() => {
    scanVideos();
  });
  mo.observe(document.documentElement || document.body, { childList: true, subtree: true });

  setInterval(scanVideos, 1500);
})();
