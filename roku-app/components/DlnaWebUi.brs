function dlna_buildWebUiHtml() as String
    nl = Chr(10)
    h = "<!doctype html><html lang=" + Chr(34) + "pt-BR" + Chr(34) + "><head>" + nl
    h = h + "<meta charset=" + Chr(34) + "utf-8" + Chr(34) + ">" + nl
    h = h + "<meta name=" + Chr(34) + "viewport" + Chr(34) + " content=" + Chr(34) + "width=device-width,initial-scale=1" + Chr(34) + ">" + nl
    h = h + "<meta name=" + Chr(34) + "theme-color" + Chr(34) + " content=" + Chr(34) + "#0b1120" + Chr(34) + ">" + nl
    h = h + "<title>Roku DLNA Receiver</title>" + nl
    h = h + "<style>" + nl
    h = h + "*{box-sizing:border-box}body{margin:0;font-family:system-ui,-apple-system,sans-serif;background:#0b1120;color:#e2e8f0;padding:16px}" + nl
    h = h + ".wrap{max-width:520px;margin:0 auto}.card{background:#111827;border:1px solid #1e293b;border-radius:14px;padding:16px;margin-bottom:14px}" + nl
    h = h + "h1{font-size:20px;margin:0 0 6px;color:#f8fafc}.sub{font-size:13px;color:#94a3b8;margin:0 0 10px}" + nl
    h = h + ".badge{display:inline-block;padding:4px 10px;border-radius:999px;font-size:12px;font-weight:600;background:#064e3b;color:#6ee7b7}" + nl
    h = h + "label{display:block;font-size:12px;color:#94a3b8;margin:10px 0 4px}" + nl
    h = h + "input{width:100%;padding:10px 12px;border-radius:10px;border:1px solid #334155;background:#0f172a;color:#f8fafc;font-size:14px}" + nl
    h = h + "button{border:0;border-radius:10px;padding:11px 14px;font-size:14px;font-weight:600;cursor:pointer;color:#fff;background:#2563eb}" + nl
    h = h + "button:active{opacity:.85}.row{display:flex;gap:8px;margin-top:12px;flex-wrap:wrap}.row button{flex:1;min-width:72px;background:#1e293b}" + nl
    h = h + ".full{width:100%;margin-top:14px;background:linear-gradient(90deg,#10b981,#0ea5e9)}.danger{background:#dc2626!important}" + nl
    h = h + "details{margin-top:10px}summary{font-size:13px;color:#7dd3fc;cursor:pointer}#msg{font-size:13px;color:#93c5fd;margin-top:8px;min-height:18px}" + nl
    h = h + "#now{font-size:13px;color:#cbd5e1;word-break:break-all;margin-top:8px}" + nl
    h = h + "</style></head><body><div class=" + Chr(34) + "wrap" + Chr(34) + ">" + nl
    h = h + "<div class=" + Chr(34) + "card" + Chr(34) + "><h1>Roku DLNA Receiver</h1><p class=" + Chr(34) + "sub" + Chr(34) + ">Controle remoto local (HTTP, sem CORS)</p>" + nl
    h = h + "<span id=" + Chr(34) + "st" + Chr(34) + " class=" + Chr(34) + "badge" + Chr(34) + ">Conectando...</span><div id=" + Chr(34) + "now" + Chr(34) + "></div>" + nl
    h = h + "<div class=" + Chr(34) + "row" + Chr(34) + ">" + nl
    h = h + "<button onclick=" + Chr(34) + "seek(-15)" + Chr(34) + ">-15s</button>" + nl
    h = h + "<button onclick=" + Chr(34) + "ctl('pause')" + Chr(34) + ">Pausar</button>" + nl
    h = h + "<button onclick=" + Chr(34) + "ctl('resume')" + Chr(34) + ">Retomar</button>" + nl
    h = h + "<button onclick=" + Chr(34) + "seek(15)" + Chr(34) + ">+15s</button>" + nl
    h = h + "<button class=" + Chr(34) + "danger" + Chr(34) + " onclick=" + Chr(34) + "ctl('stop')" + Chr(34) + ">Parar</button>" + nl
    h = h + "</div></div>" + nl
    h = h + "<div class=" + Chr(34) + "card" + Chr(34) + "><form id=" + Chr(34) + "f" + Chr(34) + ">" + nl
    h = h + "<label for=" + Chr(34) + "url" + Chr(34) + ">URL direta do vídeo (.m3u8, .mp4, .mpd)</label>" + nl
    h = h + "<input id=" + Chr(34) + "url" + Chr(34) + " type=" + Chr(34) + "url" + Chr(34) + " required placeholder=" + Chr(34) + "https://.../video.m3u8" + Chr(34) + ">" + nl
    h = h + "<label for=" + Chr(34) + "title" + Chr(34) + ">Título (opcional)</label>" + nl
    h = h + "<input id=" + Chr(34) + "title" + Chr(34) + " type=" + Chr(34) + "text" + Chr(34) + " placeholder=" + Chr(34) + "Meu vídeo" + Chr(34) + ">" + nl
    h = h + "<details><summary>Opções avançadas (legenda / headers)</summary>" + nl
    h = h + "<label for=" + Chr(34) + "sub" + Chr(34) + ">Legenda (.srt / .vtt)</label><input id=" + Chr(34) + "sub" + Chr(34) + " type=" + Chr(34) + "url" + Chr(34) + ">" + nl
    h = h + "<label for=" + Chr(34) + "ref" + Chr(34) + ">Referer</label><input id=" + Chr(34) + "ref" + Chr(34) + " type=" + Chr(34) + "text" + Chr(34) + ">" + nl
    h = h + "<label for=" + Chr(34) + "ua" + Chr(34) + ">User-Agent</label><input id=" + Chr(34) + "ua" + Chr(34) + " type=" + Chr(34) + "text" + Chr(34) + ">" + nl
    h = h + "</details><button class=" + Chr(34) + "full" + Chr(34) + " type=" + Chr(34) + "submit" + Chr(34) + ">Transmitir para Roku</button>" + nl
    h = h + "<div id=" + Chr(34) + "msg" + Chr(34) + "></div></form></div></div>" + nl
    h = h + "<script>" + nl
    h = h + "let curPos=0;" + nl
    h = h + "const $=id=>document.getElementById(id);" + nl
    h = h + "const fmt=s=>{s=Math.max(0,s|0);return Math.floor(s/60)+':'+String(s%60).padStart(2,'0')};" + nl
    h = h + "async function refresh(){try{const r=await fetch('/status');const d=await r.json();curPos=d.position||0;$('st').textContent=d.transportState||'ONLINE';$('now').textContent=d.title?(d.title+' — '+fmt(curPos)+(d.duration?' / '+fmt(d.duration):'')):(d.currentUri||'Aguardando mídia...')}catch(e){$('st').textContent='Offline'}}" + nl
    h = h + "async function ctl(action,extra){$('msg').textContent='';const r=await fetch('/api/control',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({action,...(extra||{})})});if(!r.ok)$('msg').textContent='Erro: '+r.status;refresh()}" + nl
    h = h + "function seek(delta){ctl('seek',{targetSec:Math.max(0,curPos+delta)})}" + nl
    h = h + "$('f').onsubmit=async e=>{e.preventDefault();$('msg').textContent='Enviando...';const body={url:$('url').value.trim(),title:$('title').value.trim(),subtitle:$('sub').value.trim(),referer:$('ref').value.trim(),userAgent:$('ua').value.trim()};const r=await fetch('/api/play',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});$('msg').textContent=r.ok?'Enviado para a TV!':'Erro HTTP '+r.status;setTimeout(refresh,600)};" + nl
    h = h + "refresh();setInterval(refresh,2000);" + nl
    h = h + "</script></body></html>"
    return h
end function
