sub init()
    m.video = m.top.findNode("video")
    m.overlayBg = m.top.findNode("overlayBg")
    m.statusLabel = m.top.findNode("statusLabel")
    m.infoLabel = m.top.findNode("infoLabel")
    m.lastReportedSec = -1
    m.lastTransportState = "NO_MEDIA_PRESENT"
    m.isMediaLoaded = false
    m.hadError = false

    m.video.observeField("state", "onVideoStateChanged")
    m.video.observeField("position", "onVideoPositionChanged")

    m.serverTask = CreateObject("roSGNode", "DlnaServerTask")
    m.serverTask.friendlyName = "Roku TV (DLNA)"
    m.serverTask.listenPort = 8200
    m.serverTask.observeField("serverStatus", "onServerStatusChanged")
    m.serverTask.observeField("lastEventText", "onServerEventChanged")
    m.serverTask.observeField("mediaCommand", "onMediaCommandChanged")
    m.serverTask.control = "run"

    m.video.setFocus(true)
end sub

sub updateServerPlayerState(tState as String, curPos as Integer, curDur as Integer, errText as String)
    m.lastTransportState = tState
    if m.serverTask <> invalid
        m.serverTask.playerState = {
            transportState: tState
            position: curPos
            duration: curDur
            errorMsg: errText
        }
    end if
end sub

sub onServerStatusChanged()
    if m.serverTask <> invalid and m.serverTask.serverStatus <> ""
        m.statusLabel.text = m.serverTask.serverStatus
    end if
end sub

sub onServerEventChanged()
    if m.serverTask <> invalid and m.serverTask.lastEventText <> ""
        m.infoLabel.text = m.serverTask.lastEventText
    end if
end sub

sub startPlayback(mediaUrl as String, mediaTitle as String, streamFmt as String, subUrl as String, reqHeaders as Object)
    if mediaUrl = "" then return

    content = CreateObject("roSGNode", "ContentNode")
    content.url = mediaUrl

    if mediaTitle <> ""
        content.title = mediaTitle
    else
        content.title = "DLNA Stream"
    end if

    if streamFmt <> ""
        content.streamFormat = streamFmt
    end if

    if subUrl <> ""
        content.SubtitleConfig = {
            TrackName: subUrl
        }
    end if

    if reqHeaders <> invalid and reqHeaders.Count() > 0
        content.HttpHeaders = reqHeaders
    end if

    m.isMediaLoaded = true
    m.hadError = false
    m.lastReportedSec = -1
    m.statusLabel.text = "Carregando: " + content.title
    m.infoLabel.text = content.title
    m.overlayBg.visible = true

    updateServerPlayerState("TRANSITIONING", 0, 0, "")
    if m.video.state <> "none" and m.video.state <> "stopped"
        m.video.control = "stop"
    end if
    m.video.content = content
    m.video.control = "play"
    m.video.setFocus(true)
end sub

sub onLaunchParamsChanged()
    params = m.top.launchParams
    if params = invalid or not params.DoesExist("url") then return

    mUrl = params.url
    mTitle = ""
    if params.DoesExist("title") and params.title <> invalid then mTitle = params.title
    mFmt = ""
    if params.DoesExist("format") and params.format <> invalid then mFmt = params.format
    mSub = ""
    if params.DoesExist("subtitle") and params.subtitle <> invalid then mSub = params.subtitle
    reqHdrs = []
    if params.DoesExist("referer") and params.referer <> invalid and params.referer <> ""
        reqHdrs.Push("Referer: " + params.referer)
    end if
    if params.DoesExist("userAgent") and params.userAgent <> invalid and params.userAgent <> ""
        reqHdrs.Push("User-Agent: " + params.userAgent)
    end if

    startPlayback(mUrl, mTitle, mFmt, mSub, reqHdrs)
end sub

sub onMediaCommandChanged()
    cmd = m.serverTask.mediaCommand
    if cmd = invalid or not cmd.DoesExist("action") then return

    actionName = cmd.action
    if actionName = "play"
        mUrl = ""
        if cmd.DoesExist("url") and cmd.url <> invalid then mUrl = cmd.url
        if mUrl <> ""
            mTitle = ""
            if cmd.DoesExist("title") and cmd.title <> invalid then mTitle = cmd.title
            mFmt = ""
            if cmd.DoesExist("format") and cmd.format <> invalid then mFmt = cmd.format
            mSub = ""
            if cmd.DoesExist("subtitle") and cmd.subtitle <> invalid then mSub = cmd.subtitle
            reqHdrs = invalid
            if cmd.DoesExist("httpHeaders") and cmd.httpHeaders <> invalid then reqHdrs = cmd.httpHeaders
            startPlayback(mUrl, mTitle, mFmt, mSub, reqHdrs)
        else if m.video.state = "paused"
            m.video.control = "resume"
        end if
    else if actionName = "resume"
        m.video.control = "resume"
    else if actionName = "pause"
        m.video.control = "pause"
    else if actionName = "stop"
        m.video.control = "stop"
        m.isMediaLoaded = false
        m.overlayBg.visible = true
        if m.serverTask.serverStatus <> ""
            m.statusLabel.text = m.serverTask.serverStatus
        end if
        updateServerPlayerState("STOPPED", 0, 0, "")
    else if actionName = "seek"
        if cmd.DoesExist("targetSec")
            seekTarget = cmd.targetSec
            if seekTarget < 0 then seekTarget = 0
            m.video.seek = seekTarget
        end if
    end if
end sub

sub onVideoStateChanged()
    vState = m.video.state
    curPos = Int(m.video.position)
    curDur = Int(m.video.duration)
    print "[PLAYER] state="; vState; " pos="; curPos; " dur="; curDur; " err="; m.video.errorCode; " msg="; m.video.errorMsg

    if vState = "playing"
        m.overlayBg.visible = false
        updateServerPlayerState("PLAYING", curPos, curDur, "")
    else if vState = "paused"
        updateServerPlayerState("PAUSED_PLAYBACK", curPos, curDur, "")
    else if vState = "buffering"
        m.statusLabel.text = "Carregando stream..."
        m.overlayBg.visible = true
        updateServerPlayerState("TRANSITIONING", curPos, curDur, "")
    else if vState = "error"
        errMsg = "Erro de reprodução (" + m.video.errorCode.ToStr() + ")"
        if m.video.errorMsg <> ""
            errMsg = errMsg + ": " + m.video.errorMsg
        end if
        m.statusLabel.text = errMsg
        m.infoLabel.text = "Stream recusado (ex.: 403/IP bloqueado ou codec incompatível)."
        m.overlayBg.visible = true
        m.isMediaLoaded = false
        m.hadError = true
        updateServerPlayerState("STOPPED", curPos, curDur, errMsg)
    else if vState = "finished"
        m.overlayBg.visible = true
        m.isMediaLoaded = false
        if not m.hadError
            if m.serverTask.serverStatus <> ""
                m.statusLabel.text = m.serverTask.serverStatus
            end if
            m.infoLabel.text = "Reprodução finalizada. Pronto para o próximo vídeo."
        end if
        updateServerPlayerState("STOPPED", 0, curDur, "")
    else if vState = "stopped"
        if not m.isMediaLoaded
            m.overlayBg.visible = true
            if m.serverTask.serverStatus <> ""
                m.statusLabel.text = m.serverTask.serverStatus
            end if
        end if
        updateServerPlayerState("STOPPED", curPos, curDur, "")
    end if
end sub

sub onVideoPositionChanged()
    curPos = Int(m.video.position)
    curDur = Int(m.video.duration)
    if curPos <> m.lastReportedSec
        m.lastReportedSec = curPos
        updateServerPlayerState(m.lastTransportState, curPos, curDur, "")
    end if
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false

    if key = "OK" or key = "play"
        if m.video.state = "playing"
            m.video.control = "pause"
            return true
        else if m.video.state = "paused"
            m.video.control = "resume"
            return true
        end if
    else if key = "left"
        if m.isMediaLoaded
            seekBack = m.video.position - 10
            if seekBack < 0 then seekBack = 0
            m.video.seek = seekBack
            return true
        end if
    else if key = "right"
        if m.isMediaLoaded
            m.video.seek = m.video.position + 10
            return true
        end if
    else if key = "back"
        if m.isMediaLoaded or m.video.state = "playing" or m.video.state = "paused" or m.video.state = "buffering"
            m.video.control = "stop"
            m.isMediaLoaded = false
            m.overlayBg.visible = true
            if m.serverTask.serverStatus <> ""
                m.statusLabel.text = m.serverTask.serverStatus
            end if
            m.infoLabel.text = "Vídeo interrompido. Aguardando próximo envio..."
            updateServerPlayerState("STOPPED", 0, 0, "")
            return true
        else if m.serverTask <> invalid
            m.serverTask.stopRequested = true
        end if
    end if

    return false
end function
