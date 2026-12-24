const api = globalThis.browser || globalThis.chrome;

const $ = (id) => document.getElementById(id);
let activeTab = null;
let currentPos = 0;

function showToast(text, isError = false) {
  const el = $("toast");
  el.textContent = text;
  el.style.color = isError ? "#fca5a5" : "#93c5fd";
}

function sendMsg(payload) {
  return api.runtime.sendMessage(payload);
}

function shortUrl(raw) {
  try {
    const u = new URL(raw);
    const tail = u.pathname.length > 36 ? `...${u.pathname.slice(-33)}` : u.pathname;
    return `${u.host}${tail}`;
  } catch {
    return raw.length > 60 ? `${raw.slice(0, 57)}...` : raw;
  }
}

function renderStreams(streams) {
  const container = $("streamsList");
  container.textContent = "";
  if (!streams || streams.length === 0) {
    const empty = document.createElement("div");
    empty.className = "empty";
    empty.textContent = "Nenhum stream detectado nesta aba. Dê play no vídeo e abra o popup novamente.";
    container.appendChild(empty);
    return;
  }

  for (const stream of streams) {
    const item = document.createElement("div");
    item.className = "stream-item";

    const meta = document.createElement("div");
    meta.className = "stream-meta";
    const fmt = document.createElement("span");
    fmt.className = "pill";
    fmt.textContent = stream.format || "AUTO";
    meta.appendChild(fmt);

    if (stream.referer) {
      const refPill = document.createElement("span");
      refPill.className = "pill sub";
      refPill.textContent = "REF";
      meta.appendChild(refPill);
    }
    item.appendChild(meta);

    const urlDiv = document.createElement("div");
    urlDiv.className = "stream-url";
    urlDiv.textContent = shortUrl(stream.url);
    urlDiv.title = stream.url;
    item.appendChild(urlDiv);

    const btn = document.createElement("button");
    btn.className = "btn primary full";
    btn.textContent = "Transmitir";
    btn.onclick = async () => {
      showToast("Enviando para a Roku...");
      const res = await sendMsg({
        type: "castToRoku",
        url: stream.url,
        format: stream.format,
        title: (activeTab && activeTab.title) || "",
        referer: stream.referer,
        userAgent: stream.userAgent,
      });
      showToast(res && res.ok ? "Enviado para a TV!" : (res && res.error) || "Erro ao enviar.", !(res && res.ok));
      setTimeout(refreshStatus, 600);
    };
    item.appendChild(btn);

    container.appendChild(item);
  }
}

async function refreshStatus() {
  const res = await sendMsg({ type: "getStatus" });
  const badge = $("connBadge");
  if (res && res.ok && res.status) {
    currentPos = Number(res.status.position) || 0;
    badge.className = "badge online";
    badge.textContent = res.status.transportState || "ONLINE";
  } else {
    badge.className = "badge offline";
    badge.textContent = "Offline";
  }
}

async function init() {
  const tabs = await api.tabs.query({ active: true, currentWindow: true });
  activeTab = tabs[0] || null;

  const settingsRes = await sendMsg({ type: "getSettings" });
  const settings = (settingsRes && settingsRes.settings) || {
    rokuIp: "",
    rokuPort: 8200,
    showOverlayButton: true,
  };
  $("rokuIp").value = settings.rokuIp || "";
  $("rokuPort").value = settings.rokuPort || 8200;
  $("showOverlayButton").checked = settings.showOverlayButton !== false;
  if (!settings.rokuIp) {
    $("settingsPanel").classList.remove("hidden");
  }

  $("toggleSettings").onclick = () => {
    $("settingsPanel").classList.toggle("hidden");
  };

  $("saveSettings").onclick = async () => {
    const res = await sendMsg({
      type: "saveSettings",
      rokuIp: $("rokuIp").value,
      rokuPort: $("rokuPort").value,
      showOverlayButton: $("showOverlayButton").checked,
    });
    if (res && res.ok) {
      $("settingsPanel").classList.add("hidden");
      showToast("Configurações salvas.");
      refreshStatus();
    }
  };

  $("clearBtn").onclick = async () => {
    if (!activeTab) return;
    await sendMsg({ type: "clearStreams", tabId: activeTab.id });
    renderStreams([]);
    showToast("Lista limpa.");
  };

  $("manualCast").onclick = async () => {
    const url = $("manualUrl").value.trim();
    if (!url) return;
    showToast("Enviando URL...");
    const res = await sendMsg({
      type: "castToRoku",
      url,
      title: (activeTab && activeTab.title) || "",
    });
    showToast(res && res.ok ? "Enviado para a TV!" : (res && res.error) || "Erro ao enviar.", !(res && res.ok));
    setTimeout(refreshStatus, 600);
  };

  for (const btn of document.querySelectorAll(".controls button")) {
    btn.onclick = async () => {
      const action = btn.dataset.action;
      const payload = { type: "controlRoku", action };
      if (action === "seek") {
        payload.targetSec = Math.max(0, currentPos + Number(btn.dataset.delta || 0));
      }
      const res = await sendMsg(payload);
      if (!(res && res.ok)) showToast((res && res.error) || "Erro no comando.", true);
      setTimeout(refreshStatus, 400);
    };
  }

  if (activeTab) {
    const sRes = await sendMsg({ type: "getStreams", tabId: activeTab.id });
    renderStreams((sRes && sRes.streams) || []);
  }
  refreshStatus();
}

init();
