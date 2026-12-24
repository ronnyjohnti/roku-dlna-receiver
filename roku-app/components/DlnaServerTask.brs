sub init()
    m.top.functionName = "runServer"
end sub

function getLocalIp() as String
    devInfo = CreateObject("roDeviceInfo")
    addrs = devInfo.GetIPAddrs()
    if addrs <> invalid
        for each iface in addrs
            ipVal = addrs[iface]
            if ipVal <> invalid and ipVal <> "" and ipVal <> "127.0.0.1"
                return ipVal
            end if
        end for
    end if
    return "0.0.0.0"
end function

function makeUdn() as String
    devInfo = CreateObject("roDeviceInfo")
    rawId = devInfo.GetChannelClientId()
    if rawId = invalid or rawId = ""
        rawId = "roku-dlna-standalone"
    end if
    ba = CreateObject("roByteArray")
    ba.FromAsciiString(rawId)
    digest = CreateObject("roEVPDigest")
    digest.Setup("sha1")
    hexVal = LCase(digest.Process(ba))
    return "uuid:" + hexVal.Mid(0, 8) + "-" + hexVal.Mid(8, 4) + "-4" + hexVal.Mid(13, 3) + "-8" + hexVal.Mid(17, 3) + "-" + hexVal.Mid(20, 12)
end function

function getSsdpTargets(udn as String) as Object
    return [
        { nt: "upnp:rootdevice", usn: udn + "::upnp:rootdevice" },
        { nt: udn, usn: udn },
        { nt: "urn:schemas-upnp-org:device:MediaRenderer:1", usn: udn + "::urn:schemas-upnp-org:device:MediaRenderer:1" },
        { nt: "urn:schemas-upnp-org:service:AVTransport:1", usn: udn + "::urn:schemas-upnp-org:service:AVTransport:1" },
        { nt: "urn:schemas-upnp-org:service:RenderingControl:1", usn: udn + "::urn:schemas-upnp-org:service:RenderingControl:1" },
        { nt: "urn:schemas-upnp-org:service:ConnectionManager:1", usn: udn + "::urn:schemas-upnp-org:service:ConnectionManager:1" }
    ]
end function

function buildSsdpReply(locationUrl as String, stVal as String, usnVal as String) as String
    crlf = Chr(13) + Chr(10)
    resp = "HTTP/1.1 200 OK" + crlf
    resp = resp + "CACHE-CONTROL: max-age=1800" + crlf
    resp = resp + "EXT:" + crlf
    resp = resp + "LOCATION: " + locationUrl + crlf
    resp = resp + "SERVER: Roku UPnP/1.0 RokuDLNAReceiver/1.0" + crlf
    resp = resp + "ST: " + stVal + crlf
    resp = resp + "USN: " + usnVal + crlf
    resp = resp + crlf
    return resp
end function

function buildSsdpNotify(locationUrl as String, ntVal as String, usnVal as String, ntsVal as String) as String
    crlf = Chr(13) + Chr(10)
    msg = "NOTIFY * HTTP/1.1" + crlf
    msg = msg + "HOST: 239.255.255.250:1900" + crlf
    if ntsVal = "ssdp:alive"
        msg = msg + "CACHE-CONTROL: max-age=1800" + crlf
        msg = msg + "LOCATION: " + locationUrl + crlf
    end if
    msg = msg + "NT: " + ntVal + crlf
    msg = msg + "NTS: " + ntsVal + crlf
    if ntsVal = "ssdp:alive"
        msg = msg + "SERVER: Roku UPnP/1.0 RokuDLNAReceiver/1.0" + crlf
    end if
    msg = msg + "USN: " + usnVal + crlf
    msg = msg + crlf
    return msg
end function

sub sendSsdpAnnounce(udpSock as Object, locationUrl as String, targets as Object, ntsVal as String)
    mcastAddr = CreateObject("roSocketAddress")
    mcastAddr.SetAddress("239.255.255.250:1900")
    udpSock.SetSendToAddress(mcastAddr)
    for each target in targets
        udpSock.SendStr(buildSsdpNotify(locationUrl, target.nt, target.usn, ntsVal))
    end for
end sub

function parseHeaders(headerBlock as String) as Object
    map = {}
    crlf = Chr(13) + Chr(10)
    normalized = headerBlock.Replace(crlf, Chr(10))
    lines = normalized.Split(Chr(10))
    for i = 1 to lines.Count() - 1
        lineText = lines[i]
        colonIdx = Instr(1, lineText, ":")
        if colonIdx > 1
            keyName = LCase(lineText.Mid(0, colonIdx - 1).Trim())
            valText = lineText.Mid(colonIdx).Trim()
            map[keyName] = valText
        end if
    end for
    return map
end function

sub sendHttpRaw(conn as Object, statusLine as String, contentType as String, bodyText as String, extraHeaders as Object)
    crlf = Chr(13) + Chr(10)
    bLen = dlna_byteLen(bodyText)
    head = statusLine + crlf
    if contentType <> ""
        head = head + "Content-Type: " + contentType + crlf
    end if
    head = head + "Content-Length: " + bLen.ToStr() + crlf
    head = head + "Connection: close" + crlf
    head = head + "EXT:" + crlf
    head = head + "SERVER: Roku UPnP/1.0 RokuDLNAReceiver/1.0" + crlf
    if extraHeaders <> invalid
        for each hKey in extraHeaders
            head = head + hKey + ": " + extraHeaders[hKey] + crlf
        end for
    end if
    head = head + crlf
    fullMsg = head + bodyText

    ba = CreateObject("roByteArray")
    ba.FromAsciiString(fullMsg)
    totalLen = ba.Count()
    sentTotal = 0
    retries = 0
    while sentTotal < totalLen and retries < 50
        written = conn.Send(ba, sentTotal, totalLen - sentTotal)
        if written > 0
            sentTotal = sentTotal + written
        else if conn.eWouldBlock()
            Sleep(10)
            retries = retries + 1
        else
            exit while
        end if
    end while
end sub

sub emitCommand(actionName as String, extra as Object)
    m.cmdSeq = m.cmdSeq + 1
    cmd = {
        seq: m.cmdSeq
        action: actionName
    }
    if extra <> invalid
        for each k in extra
            cmd[k] = extra[k]
        end for
    end if
    m.top.mediaCommand = cmd
end sub

function getPlayerStateSnapshot() as Object
    pState = m.top.playerState
    if pState = invalid
        return { transportState: m.state.transportState, position: 0, duration: 0, errorMsg: "" }
    end if
    return pState
end function

sub handleSoapControl(conn as Object, pathText as String, headers as Object, bodyText as String)
    avtType = "urn:schemas-upnp-org:service:AVTransport:1"
    rcType = "urn:schemas-upnp-org:service:RenderingControl:1"
    cmType = "urn:schemas-upnp-org:service:ConnectionManager:1"
    xmlMime = "text/xml; charset=" + Chr(34) + "utf-8" + Chr(34)

    soapHeader = ""
    if headers.DoesExist("soapaction") then soapHeader = headers["soapaction"]
    actionName = dlna_extractSoapAction(soapHeader, bodyText)

    if pathText = "/control/avtransport"
        if actionName = "SetAVTransportURI"
            mUrl = dlna_extractTagValue(bodyText, "CurrentURI")
            mMeta = dlna_extractTagValue(bodyText, "CurrentURIMetaData")
            m.state.currentUri = mUrl
            m.state.currentMeta = mMeta
            m.state.title = dlna_extractTitle(mMeta)
            m.state.subtitleUrl = dlna_extractSubtitleUrl(mMeta)
            m.state.format = dlna_detectFormat(mUrl)
            m.state.transportState = "STOPPED"
            m.state.transportStatus = "OK"
            labelTitle = m.state.title
            if labelTitle = "" then labelTitle = "Stream recebido"
            m.top.lastEventText = "Recebido: " + labelTitle + " (" + m.state.format + ")"
            print "[DLNA] SetAVTransportURI: "; mUrl
            sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, dlna_buildSoapResponse(avtType, actionName, ""), invalid)
            return
        else if actionName = "Play"
            if m.state.transportState = "PAUSED_PLAYBACK"
                emitCommand("resume", invalid)
                m.state.transportState = "PLAYING"
            else if m.state.currentUri <> ""
                emitCommand("play", {
                    url: m.state.currentUri
                    title: m.state.title
                    format: m.state.format
                    subtitle: m.state.subtitleUrl
                })
                m.state.transportState = "TRANSITIONING"
            end if
            sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, dlna_buildSoapResponse(avtType, actionName, ""), invalid)
            return
        else if actionName = "Pause"
            emitCommand("pause", invalid)
            m.state.transportState = "PAUSED_PLAYBACK"
            sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, dlna_buildSoapResponse(avtType, actionName, ""), invalid)
            return
        else if actionName = "Stop"
            emitCommand("stop", invalid)
            m.state.transportState = "STOPPED"
            sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, dlna_buildSoapResponse(avtType, actionName, ""), invalid)
            return
        else if actionName = "Seek"
            unitVal = dlna_extractTagValue(bodyText, "Unit")
            targetVal = dlna_extractTagValue(bodyText, "Target")
            if unitVal = "REL_TIME"
                emitCommand("seek", { targetSec: dlna_parseDuration(targetVal) })
            end if
            sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, dlna_buildSoapResponse(avtType, actionName, ""), invalid)
            return
        else if actionName = "GetTransportInfo"
            snap = getPlayerStateSnapshot()
            tState = snap.transportState
            if tState = invalid or tState = "" then tState = m.state.transportState
            tStatus = "OK"
            if snap.DoesExist("errorMsg") and snap.errorMsg <> "" then tStatus = "ERROR_OCCURRED"
            fields = "<CurrentTransportState>" + tState + "</CurrentTransportState>"
            fields = fields + "<CurrentTransportStatus>" + tStatus + "</CurrentTransportStatus>"
            fields = fields + "<CurrentSpeed>1</CurrentSpeed>"
            sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, dlna_buildSoapResponse(avtType, actionName, fields), invalid)
            return
        else if actionName = "GetPositionInfo"
            snap = getPlayerStateSnapshot()
            curPosStr = dlna_formatDuration(snap.position)
            curDurStr = dlna_formatDuration(snap.duration)
            trackNum = "0"
            if m.state.currentUri <> "" then trackNum = "1"
            fields = "<Track>" + trackNum + "</Track>"
            fields = fields + "<TrackDuration>" + curDurStr + "</TrackDuration>"
            fields = fields + "<TrackMetaData>" + dlna_escapeXml(m.state.currentMeta) + "</TrackMetaData>"
            fields = fields + "<TrackURI>" + dlna_escapeXml(m.state.currentUri) + "</TrackURI>"
            fields = fields + "<RelTime>" + curPosStr + "</RelTime>"
            fields = fields + "<AbsTime>" + curPosStr + "</AbsTime>"
            fields = fields + "<RelCount>2147483647</RelCount>"
            fields = fields + "<AbsCount>2147483647</AbsCount>"
            sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, dlna_buildSoapResponse(avtType, actionName, fields), invalid)
            return
        else if actionName = "GetMediaInfo"
            snap = getPlayerStateSnapshot()
            trackNum = "0"
            if m.state.currentUri <> "" then trackNum = "1"
            fields = "<NrTracks>" + trackNum + "</NrTracks>"
            fields = fields + "<MediaDuration>" + dlna_formatDuration(snap.duration) + "</MediaDuration>"
            fields = fields + "<CurrentURI>" + dlna_escapeXml(m.state.currentUri) + "</CurrentURI>"
            fields = fields + "<CurrentURIMetaData>" + dlna_escapeXml(m.state.currentMeta) + "</CurrentURIMetaData>"
            fields = fields + "<NextURI></NextURI><NextURIMetaData></NextURIMetaData>"
            fields = fields + "<PlayMedium>NETWORK</PlayMedium><RecordMedium>NOT_IMPLEMENTED</RecordMedium><WriteStatus>NOT_IMPLEMENTED</WriteStatus>"
            sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, dlna_buildSoapResponse(avtType, actionName, fields), invalid)
            return
        end if
    else if pathText = "/control/renderingcontrol"
        if actionName = "GetVolume"
            sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, dlna_buildSoapResponse(rcType, actionName, "<CurrentVolume>" + m.state.volume.ToStr() + "</CurrentVolume>"), invalid)
            return
        else if actionName = "SetVolume"
            rawVol = dlna_extractTagValue(bodyText, "DesiredVolume")
            if rawVol <> ""
                vNum = rawVol.ToInt()
                if vNum < 0 then vNum = 0
                if vNum > 100 then vNum = 100
                m.state.volume = vNum
            end if
            sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, dlna_buildSoapResponse(rcType, actionName, ""), invalid)
            return
        else if actionName = "GetMute"
            mFlag = "0"
            if m.state.mute then mFlag = "1"
            sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, dlna_buildSoapResponse(rcType, actionName, "<CurrentMute>" + mFlag + "</CurrentMute>"), invalid)
            return
        else if actionName = "SetMute"
            rawMute = LCase(dlna_extractTagValue(bodyText, "DesiredMute"))
            m.state.mute = (rawMute = "1" or rawMute = "true")
            sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, dlna_buildSoapResponse(rcType, actionName, ""), invalid)
            return
        end if
    else if pathText = "/control/connectionmanager"
        if actionName = "GetProtocolInfo"
            sinkVal = "http-get:*:video/mp4:*,http-get:*:video/x-matroska:*,http-get:*:application/vnd.apple.mpegurl:*,http-get:*:application/x-mpegURL:*,http-get:*:application/dash+xml:*,http-get:*:*:*"
            fields = "<Source></Source><Sink>" + dlna_escapeXml(sinkVal) + "</Sink>"
            sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, dlna_buildSoapResponse(cmType, actionName, fields), invalid)
            return
        else if actionName = "GetCurrentConnectionIDs"
            sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, dlna_buildSoapResponse(cmType, actionName, "<ConnectionIDs>0</ConnectionIDs>"), invalid)
            return
        else if actionName = "GetCurrentConnectionInfo"
            fields = "<RcsID>0</RcsID><AVTransportID>0</AVTransportID><ProtocolInfo></ProtocolInfo><PeerConnectionManager></PeerConnectionManager><PeerConnectionID>-1</PeerConnectionID><Direction>Input</Direction><Status>OK</Status>"
            sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, dlna_buildSoapResponse(cmType, actionName, fields), invalid)
            return
        end if
    end if

    sendHttpRaw(conn, "HTTP/1.1 500 Internal Server Error", xmlMime, dlna_buildSoapFault(401, "Invalid Action: " + actionName), invalid)
end sub

function corsHeaders() as Object
    return {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
        "Access-Control-Allow-Headers": "Content-Type",
        "Access-Control-Allow-Private-Network": "true"
    }
end function

function escapeJsonStr(textVal as String) as String
    out = textVal
    out = out.Replace("\", "\\")
    out = out.Replace(Chr(34), "\" + Chr(34))
    out = out.Replace(Chr(13), "\r")
    out = out.Replace(Chr(10), "\n")
    return out
end function

function buildStatusJson() as String
    snap = getPlayerStateSnapshot()
    q = Chr(34)
    return "{" + q + "friendlyName" + q + ":" + q + escapeJsonStr(m.top.friendlyName) + q + "," + q + "transportState" + q + ":" + q + escapeJsonStr(snap.transportState) + q + "," + q + "currentUri" + q + ":" + q + escapeJsonStr(m.state.currentUri) + q + "," + q + "title" + q + ":" + q + escapeJsonStr(m.state.title) + q + "," + q + "format" + q + ":" + q + escapeJsonStr(m.state.format) + q + "," + q + "position" + q + ":" + snap.position.ToStr() + "," + q + "duration" + q + ":" + snap.duration.ToStr() + "}"
end function

sub handleApiPlay(conn as Object, bodyText as String)
    jsonMime = "application/json; charset=utf-8"
    payload = ParseJson(bodyText)
    if payload = invalid or type(payload) <> "roAssociativeArray" or not payload.DoesExist("url")
        sendHttpRaw(conn, "HTTP/1.1 400 Bad Request", jsonMime, "{" + Chr(34) + "error" + Chr(34) + ":" + Chr(34) + "Missing url" + Chr(34) + "}", corsHeaders())
        return
    end if

    mUrl = ""
    if payload.url <> invalid then mUrl = payload.url.ToStr().Trim()
    lowerUrl = LCase(mUrl)
    if not (lowerUrl.StartsWith("http://") or lowerUrl.StartsWith("https://"))
        sendHttpRaw(conn, "HTTP/1.1 400 Bad Request", jsonMime, "{" + Chr(34) + "error" + Chr(34) + ":" + Chr(34) + "Only http/https URLs supported" + Chr(34) + "}", corsHeaders())
        return
    end if

    mTitle = ""
    if payload.DoesExist("title") and payload.title <> invalid then mTitle = payload.title.ToStr().Trim()
    mSub = ""
    if payload.DoesExist("subtitle") and payload.subtitle <> invalid then mSub = payload.subtitle.ToStr().Trim()
    mFmt = ""
    if payload.DoesExist("format") and payload.format <> invalid then mFmt = payload.format.ToStr().Trim()
    if mFmt = "" then mFmt = dlna_detectFormat(mUrl)

    reqHdrs = []
    if payload.DoesExist("referer") and payload.referer <> invalid
        refVal = payload.referer.ToStr().Trim()
        if refVal <> "" then reqHdrs.Push("Referer: " + refVal)
    end if
    if payload.DoesExist("userAgent") and payload.userAgent <> invalid
        uaVal = payload.userAgent.ToStr().Trim()
        if uaVal <> "" then reqHdrs.Push("User-Agent: " + uaVal)
    end if
    if payload.DoesExist("headers") and payload.headers <> invalid and type(payload.headers) = "roArray"
        for each hLine in payload.headers
            if hLine <> invalid
                cleanLine = hLine.ToStr().Trim()
                if cleanLine <> "" then reqHdrs.Push(cleanLine)
            end if
        end for
    end if

    m.state.currentUri = mUrl
    m.state.currentMeta = ""
    m.state.title = mTitle
    m.state.subtitleUrl = mSub
    m.state.format = mFmt
    m.state.transportState = "TRANSITIONING"
    m.state.transportStatus = "OK"

    labelTitle = mTitle
    if labelTitle = "" then labelTitle = "Stream recebido"
    if mFmt <> ""
        m.top.lastEventText = labelTitle + " (" + UCase(mFmt) + ")"
    else
        m.top.lastEventText = labelTitle
    end if
    print "[API] Play title="; labelTitle; " fmt="; mFmt; " headers="; reqHdrs.Count()

    emitCommand("play", {
        url: mUrl
        title: mTitle
        format: mFmt
        subtitle: mSub
        httpHeaders: reqHdrs
    })
    sendHttpRaw(conn, "HTTP/1.1 200 OK", jsonMime, "{" + Chr(34) + "ok" + Chr(34) + ":true}", corsHeaders())
end sub

sub handleApiControl(conn as Object, bodyText as String)
    jsonMime = "application/json; charset=utf-8"
    payload = ParseJson(bodyText)
    if payload = invalid or type(payload) <> "roAssociativeArray" or not payload.DoesExist("action")
        sendHttpRaw(conn, "HTTP/1.1 400 Bad Request", jsonMime, "{" + Chr(34) + "error" + Chr(34) + ":" + Chr(34) + "Missing action" + Chr(34) + "}", corsHeaders())
        return
    end if

    act = LCase(payload.action.ToStr().Trim())
    if act = "pause"
        emitCommand("pause", invalid)
        m.state.transportState = "PAUSED_PLAYBACK"
    else if act = "resume" or act = "play"
        emitCommand("resume", invalid)
        m.state.transportState = "PLAYING"
    else if act = "stop"
        emitCommand("stop", invalid)
        m.state.transportState = "STOPPED"
    else if act = "seek"
        secVal = 0
        if payload.DoesExist("targetSec") and payload.targetSec <> invalid
            secVal = Int(payload.targetSec)
        end if
        if secVal < 0 then secVal = 0
        emitCommand("seek", { targetSec: secVal })
    else
        sendHttpRaw(conn, "HTTP/1.1 400 Bad Request", jsonMime, "{" + Chr(34) + "error" + Chr(34) + ":" + Chr(34) + "Unknown action" + Chr(34) + "}", corsHeaders())
        return
    end if

    sendHttpRaw(conn, "HTTP/1.1 200 OK", jsonMime, "{" + Chr(34) + "ok" + Chr(34) + ":true}", corsHeaders())
end sub

sub handleHttpRequest(conn as Object, rawHead as String, bodyText as String, descXml as String, avtScpd as String, rcScpd as String, cmScpd as String)
    crlf = Chr(13) + Chr(10)
    firstEnd = Instr(1, rawHead, crlf)
    if firstEnd <= 0 then firstEnd = Instr(1, rawHead, Chr(10))
    if firstEnd <= 0
        sendHttpRaw(conn, "HTTP/1.1 400 Bad Request", "text/plain", "Bad Request", invalid)
        return
    end if

    reqLine = rawHead.Mid(0, firstEnd - 1)
    parts = reqLine.Split(" ")
    if parts.Count() < 2
        sendHttpRaw(conn, "HTTP/1.1 400 Bad Request", "text/plain", "Bad Request", invalid)
        return
    end if

    methodName = UCase(parts[0])
    targetUrl = parts[1]
    qIdx = Instr(1, targetUrl, "?")
    pathText = targetUrl
    if qIdx > 0 then pathText = targetUrl.Mid(0, qIdx - 1)

    headers = parseHeaders(rawHead)
    xmlMime = "text/xml; charset=" + Chr(34) + "utf-8" + Chr(34)

    if methodName = "OPTIONS" and (pathText.StartsWith("/api/") or pathText = "/status")
        sendHttpRaw(conn, "HTTP/1.1 204 No Content", "", "", corsHeaders())
    else if (pathText = "/" or pathText = "/web") and methodName = "GET"
        sendHttpRaw(conn, "HTTP/1.1 200 OK", "text/html; charset=utf-8", dlna_buildWebUiHtml(), invalid)
    else if pathText = "/api/play" and methodName = "POST"
        handleApiPlay(conn, bodyText)
    else if pathText = "/api/control" and methodName = "POST"
        handleApiControl(conn, bodyText)
    else if pathText = "/description.xml"
        sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, descXml, invalid)
    else if pathText = "/scpd/avtransport.xml"
        sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, avtScpd, invalid)
    else if pathText = "/scpd/renderingcontrol.xml"
        sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, rcScpd, invalid)
    else if pathText = "/scpd/connectionmanager.xml"
        sendHttpRaw(conn, "HTTP/1.1 200 OK", xmlMime, cmScpd, invalid)
    else if pathText = "/status"
        sendHttpRaw(conn, "HTTP/1.1 200 OK", "application/json; charset=utf-8", buildStatusJson(), corsHeaders())
    else if pathText.StartsWith("/event/")
        if methodName = "SUBSCRIBE"
            sidVal = "uuid:sub-12345678-1234-4123-8123-1234567890ab"
            if headers.DoesExist("sid") and headers["sid"] <> "" then sidVal = headers["sid"]
            sendHttpRaw(conn, "HTTP/1.1 200 OK", "", "", { SID: sidVal, TIMEOUT: "Second-1800" })
        else
            sendHttpRaw(conn, "HTTP/1.1 200 OK", "", "", invalid)
        end if
    else if pathText.StartsWith("/control/") and methodName = "POST"
        handleSoapControl(conn, pathText, headers, bodyText)
    else
        sendHttpRaw(conn, "HTTP/1.1 404 Not Found", "text/plain", "Not Found", invalid)
    end if
end sub

sub runServer()
    m.cmdSeq = 0
    m.state = {
        transportState: "NO_MEDIA_PRESENT"
        transportStatus: "OK"
        currentUri: ""
        currentMeta: ""
        title: ""
        subtitleUrl: ""
        format: ""
        volume: 100
        mute: false
    }

    localIp = getLocalIp()
    httpPort = m.top.listenPort
    friendlyName = m.top.friendlyName
    udn = makeUdn()
    baseUrl = "http://" + localIp + ":" + httpPort.ToStr()
    locationUrl = baseUrl + "/description.xml"
    targets = getSsdpTargets(udn)

    descXml = dlna_buildDescription(baseUrl, friendlyName, udn)
    avtScpd = dlna_buildAvtScpd()
    rcScpd = dlna_buildRcScpd()
    cmScpd = dlna_buildCmScpd()

    msgPort = CreateObject("roMessagePort")

    ' TCP HTTP/SOAP listener
    tcpListen = CreateObject("roStreamSocket")
    tcpListen.SetMessagePort(msgPort)
    tcpListen.SetReuseAddr(true)
    tcpAddr = CreateObject("roSocketAddress")
    tcpAddr.SetAddress("0.0.0.0:" + httpPort.ToStr())
    tcpListen.SetAddress(tcpAddr)
    tcpOk = tcpListen.Listen(16)
    tcpListen.NotifyReadable(true)

    if not tcpOk
        m.top.serverStatus = "Erro ao abrir porta TCP " + httpPort.ToStr()
        return
    end if

    ' UDP SSDP multicast listener
    udpSock = CreateObject("roDataGramSocket")
    udpSock.SetMessagePort(msgPort)
    udpSock.SetReuseAddr(true)
    udpAddr = CreateObject("roSocketAddress")
    udpAddr.SetAddress("0.0.0.0")
    udpAddr.SetPort(1900)
    udpBindOk = udpSock.SetAddress(udpAddr)

    mcastGroup = CreateObject("roSocketAddress")
    mcastGroup.SetAddress("239.255.255.250")
    mcastGroup.SetPort(1900)
    joinedMcast = udpSock.JoinGroup(mcastGroup)
    udpSock.NotifyReadable(true)

    print "[DLNA-STANDALONE] udpBindOk="; udpBindOk; " joinedMcast="; joinedMcast; " status="; udpSock.Status()

    if joinedMcast
        m.top.serverStatus = "Pronto! Visível como " + Chr(34) + friendlyName + Chr(34) + " (" + localIp + ":" + httpPort.ToStr() + ")"
    else
        m.top.serverStatus = "HTTP OK em " + localIp + ":" + httpPort.ToStr() + " (SSDP falhou: bind=" + udpBindOk.ToStr() + " join=" + joinedMcast.ToStr() + " err=" + udpSock.Status().ToStr() + ")"
    end if

    sendSsdpAnnounce(udpSock, locationUrl, targets, "ssdp:alive")
    print "[DLNA-STANDALONE] Active at "; locationUrl; " multicast="; joinedMcast

    clients = {}
    clientBuffers = {}
    timer = CreateObject("roTimespan")
    timer.Mark()
    recvBuf = CreateObject("roByteArray")
    recvBuf[4096] = 0
    crlf2 = Chr(13) + Chr(10) + Chr(13) + Chr(10)

    while not m.top.stopRequested
        msg = wait(1000, msgPort)

        if m.top.stopRequested then exit while

        if timer.TotalSeconds() >= 30
            sendSsdpAnnounce(udpSock, locationUrl, targets, "ssdp:alive")
            timer.Mark()
        end if

        if type(msg) = "roSocketEvent"
            evSockId = msg.GetSocketID()

            if evSockId = udpSock.GetID()
                while udpSock.IsReadable()
                    packet = udpSock.ReceiveStr(4096)
                    if packet = "" then exit while
                    if packet.StartsWith("M-SEARCH ")
                        hdrs = parseHeaders(packet)
                        if hdrs.DoesExist("st")
                            stReq = LCase(hdrs["st"])
                            fromAddr = udpSock.GetReceivedFromAddress()
                            if fromAddr <> invalid
                                udpSock.SetSendToAddress(fromAddr)
                                for each target in targets
                                    if stReq = "ssdp:all" or stReq = LCase(target.nt)
                                        udpSock.SendStr(buildSsdpReply(locationUrl, target.nt, target.usn))
                                        print "[DLNA-STANDALONE] M-SEARCH reply ST="; target.nt; " to "; fromAddr.GetAddress()
                                    end if
                                end for
                            end if
                        end if
                    end if
                end while

            else if evSockId = tcpListen.GetID()
                while tcpListen.IsReadable()
                    newConn = tcpListen.Accept()
                    if newConn = invalid then exit while
                    newConn.SetMessagePort(msgPort)
                    newConn.NotifyReadable(true)
                    cid = newConn.GetID().ToStr()
                    clients[cid] = newConn
                    clientBuffers[cid] = ""
                end while

            else
                cid = evSockId.ToStr()
                if clients.DoesExist(cid)
                    cSock = clients[cid]
                    closed = false
                    while cSock.IsReadable()
                        nRead = cSock.Receive(recvBuf, 0, 4096)
                        if nRead > 0
                            recvBuf[nRead] = 0
                            chunk = recvBuf.ToAsciiString()
                            clientBuffers[cid] = clientBuffers[cid] + chunk
                        else if nRead = 0
                            closed = true
                            exit while
                        else
                            if not cSock.eWouldBlock() then closed = true
                            exit while
                        end if
                    end while

                    fullBuf = clientBuffers[cid]
                    sepIdx = Instr(1, fullBuf, crlf2)
                    if sepIdx > 0
                        rawHead = fullBuf.Mid(0, sepIdx - 1)
                        bodyPart = fullBuf.Mid(sepIdx + 3)
                        reqHdrs = parseHeaders(rawHead)
                        expectedLen = 0
                        if reqHdrs.DoesExist("content-length")
                            expectedLen = reqHdrs["content-length"].ToInt()
                        end if
                        if expectedLen < 0 or expectedLen > 262144
                            sendHttpRaw(cSock, "HTTP/1.1 413 Payload Too Large", "text/plain", "Payload Too Large", invalid)
                            closed = true
                        else if dlna_byteLen(bodyPart) >= expectedLen
                            handleHttpRequest(cSock, rawHead, bodyPart, descXml, avtScpd, rcScpd, cmScpd)
                            closed = true
                        end if
                    end if

                    if closed
                        cSock.Close()
                        clients.Delete(cid)
                        clientBuffers.Delete(cid)
                    end if
                end if
            end if
        end if
    end while

    ' Clean shutdown: announce ssdp:byebye and close all sockets
    sendSsdpAnnounce(udpSock, locationUrl, targets, "ssdp:byebye")
    for each cidKey in clients
        clients[cidKey].Close()
    end for
    tcpListen.Close()
    udpSock.Close()
    print "[DLNA-STANDALONE] Stopped cleanly"
end sub
