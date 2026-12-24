(() => {
  if (window.__rokuDlnaHookInstalled) return;
  window.__rokuDlnaHookInstalled = true;

  const MEDIA_URL_RE = /\.(?:m3u8|mp4|mpd|mkv|mov|m4v|webm)(?:\?|#|$)|mpegurl|\/hls\//i;
  const IGNORE_URL_RE = /\.(?:ts|m4s|jpg|jpeg|png|gif|webp|svg|ico|css|js|json|woff2?|ttf|map)(?:\?|#|$)/i;
  const SOURCE_TAG = "roku-dlna-receiver-hook";

  function notify(url, hintType) {
    if (!url || typeof url !== "string") return;
    let absUrl = url;
    try {
      absUrl = new URL(url, location.href).toString();
    } catch {
      return;
    }
    if (!/^https?:\/\//i.test(absUrl) || IGNORE_URL_RE.test(absUrl)) return;
    if (hintType === "url" && !MEDIA_URL_RE.test(absUrl)) return;
    window.postMessage(
      {
        source: SOURCE_TAG,
        type: "streamDetected",
        url: absUrl,
        referer: location.href,
        userAgent: navigator.userAgent,
        title: document.title || "",
      },
      "*"
    );
  }

  // Passive fetch observer
  const origFetch = window.fetch;
  if (typeof origFetch === "function") {
    window.fetch = function (...args) {
      try {
        const req = args[0];
        const reqUrl = typeof req === "string" ? req : req && req.url;
        if (reqUrl) notify(reqUrl, "url");
      } catch {
        // Ignore observer errors.
      }
      const promise = origFetch.apply(this, args);
      if (promise && typeof promise.then === "function") {
        promise.then(
          (res) => {
            try {
              const ct = res && res.headers && res.headers.get("content-type");
              if (ct && /(?:mpegurl|dash\+xml|video\/(?:mp4|x-matroska|webm|quicktime))/i.test(ct)) {
                notify(res.url || "", "mime");
              }
            } catch {
              // Ignore.
            }
          },
          () => {}
        );
      }
      return promise;
    };
  }

  // Passive XMLHttpRequest observer
  const origOpen = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function (method, url, ...rest) {
    try {
      if (typeof url === "string") {
        this.__rokuDlnaUrl = url;
        notify(url, "url");
      }
    } catch {
      // Ignore.
    }
    this.addEventListener(
      "readystatechange",
      () => {
        try {
          if (this.readyState === 2 || this.readyState === 4) {
            const ct = this.getResponseHeader("content-type") || "";
            if (/(?:mpegurl|dash\+xml|video\/(?:mp4|x-matroska|webm|quicktime))/i.test(ct)) {
              notify(this.responseURL || this.__rokuDlnaUrl || "", "mime");
            }
          }
        } catch {
          // Ignore.
        }
      },
      { passive: true }
    );
    return origOpen.call(this, method, url, ...rest);
  };
})();
