function dlna_escapeXml(textVal as String) as String
    out = textVal
    out = out.Replace("&", "&amp;")
    out = out.Replace("<", "&lt;")
    out = out.Replace(">", "&gt;")
    out = out.Replace(Chr(34), "&quot;")
    out = out.Replace("'", "&apos;")
    return out
end function

function dlna_decodeXml(textVal as String) as String
    out = textVal
    out = out.Replace("&quot;", Chr(34))
    out = out.Replace("&apos;", "'")
    out = out.Replace("&lt;", "<")
    out = out.Replace("&gt;", ">")
    out = out.Replace("&amp;", "&")
    return out
end function

function dlna_byteLen(textVal as String) as Integer
    ba = CreateObject("roByteArray")
    ba.FromAsciiString(textVal)
    return ba.Count()
end function

function dlna_extractTagValue(xmlText as String, tagName as String) as String
    pattern = "<(?:[\w-]+:)?" + tagName + "(?:\s[^>]*)?>([\s\S]*?)</(?:[\w-]+:)?" + tagName + ">"
    re = CreateObject("roRegex", pattern, "i")
    matches = re.Match(xmlText)
    if matches.Count() >= 2
        return dlna_decodeXml(matches[1].Trim())
    end if
    return ""
end function

function dlna_extractSoapAction(headerVal as String, bodyText as String) as String
    if headerVal <> ""
        cleaned = headerVal.Replace(Chr(34), "").Trim()
        hashIdx = Instr(1, cleaned, "#")
        if hashIdx > 0 and hashIdx < cleaned.Len()
            return cleaned.Mid(hashIdx)
        end if
    end if
    re = CreateObject("roRegex", "<(?:[\w-]+:)?Body[^>]*>\s*<(?:[\w-]+:)?([A-Za-z0-9_]+)", "i")
    matches = re.Match(bodyText)
    if matches.Count() >= 2
        return matches[1]
    end if
    return ""
end function

function dlna_extractSubtitleUrl(metaXml as String) as String
    if metaXml = "" then return ""
    decoded = dlna_decodeXml(metaXml)
    re = CreateObject("roRegex", "https?://[^\s" + Chr(34) + "'<>]+\.(?:srt|vtt)(?:\?[^\s" + Chr(34) + "'<>]*)?", "i")
    matches = re.Match(decoded)
    if matches.Count() >= 1
        return matches[0]
    end if
    return ""
end function

function dlna_extractTitle(metaXml as String) as String
    if metaXml = "" then return ""
    return dlna_extractTagValue(dlna_decodeXml(metaXml), "title")
end function

function dlna_detectFormat(mediaUrl as String) as String
    lowerUrl = LCase(mediaUrl)
    if Instr(1, lowerUrl, ".m3u8") > 0 or Instr(1, lowerUrl, "mpegurl") > 0 or Instr(1, lowerUrl, "/hls/") > 0 then return "hls"
    if Instr(1, lowerUrl, ".mpd") > 0 or Instr(1, lowerUrl, "dash+xml") > 0 or Instr(1, lowerUrl, "dash%2bxml") > 0 then return "dash"
    if Instr(1, lowerUrl, ".mp4") > 0 or Instr(1, lowerUrl, ".m4v") > 0 or Instr(1, lowerUrl, ".mov") > 0 or Instr(1, lowerUrl, "mime=video/mp4") > 0 or Instr(1, lowerUrl, "mime=video%2fmp4") > 0 then return "mp4"
    if Instr(1, lowerUrl, ".mkv") > 0 or Instr(1, lowerUrl, "matroska") > 0 then return "mkv"
    if Instr(1, lowerUrl, ".ism") > 0 then return "ism"
    if Instr(1, lowerUrl, "videoplayback") > 0 then return "mp4"
    return ""
end function

function dlna_pad2(num as Integer) as String
    sVal = num.ToStr()
    if sVal.Len() < 2 then return "0" + sVal
    return sVal
end function

function dlna_formatDuration(totalSec as Integer) as String
    safeSec = totalSec
    if safeSec < 0 then safeSec = 0
    hh = Int(safeSec / 3600)
    remSec = safeSec - hh * 3600
    mm = Int(remSec / 60)
    ss = remSec - mm * 60
    return hh.ToStr() + ":" + dlna_pad2(mm) + ":" + dlna_pad2(ss)
end function

function dlna_parseDuration(timeText as String) as Integer
    re = CreateObject("roRegex", "^(\d+):(\d{1,2}):(\d{1,2})", "")
    matches = re.Match(timeText.Trim())
    if matches.Count() >= 4
        return matches[1].ToInt() * 3600 + matches[2].ToInt() * 60 + matches[3].ToInt()
    end if
    return 0
end function

function dlna_buildDescription(baseUrl as String, friendlyName as String, udn as String) as String
    nl = Chr(10)
    xml = "<?xml version=" + Chr(34) + "1.0" + Chr(34) + " encoding=" + Chr(34) + "utf-8" + Chr(34) + "?>" + nl
    xml = xml + "<root xmlns=" + Chr(34) + "urn:schemas-upnp-org:device-1-0" + Chr(34) + ">" + nl
    xml = xml + "  <specVersion><major>1</major><minor>0</minor></specVersion>" + nl
    xml = xml + "  <device>" + nl
    xml = xml + "    <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>" + nl
    xml = xml + "    <friendlyName>" + dlna_escapeXml(friendlyName) + "</friendlyName>" + nl
    xml = xml + "    <manufacturer>Roku Local</manufacturer>" + nl
    xml = xml + "    <modelDescription>Roku Standalone DLNA MediaRenderer</modelDescription>" + nl
    xml = xml + "    <modelName>Roku DLNA Receiver</modelName>" + nl
    xml = xml + "    <modelNumber>1.0</modelNumber>" + nl
    xml = xml + "    <serialNumber>0000001</serialNumber>" + nl
    xml = xml + "    <UDN>" + dlna_escapeXml(udn) + "</UDN>" + nl
    xml = xml + "    <presentationURL>" + dlna_escapeXml(baseUrl) + "/status</presentationURL>" + nl
    xml = xml + "    <serviceList>" + nl
    xml = xml + "      <service>" + nl
    xml = xml + "        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>" + nl
    xml = xml + "        <serviceId>urn:upnp-org:serviceId:AVTransport</serviceId>" + nl
    xml = xml + "        <SCPDURL>/scpd/avtransport.xml</SCPDURL>" + nl
    xml = xml + "        <controlURL>/control/avtransport</controlURL>" + nl
    xml = xml + "        <eventSubURL>/event/avtransport</eventSubURL>" + nl
    xml = xml + "      </service>" + nl
    xml = xml + "      <service>" + nl
    xml = xml + "        <serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType>" + nl
    xml = xml + "        <serviceId>urn:upnp-org:serviceId:RenderingControl</serviceId>" + nl
    xml = xml + "        <SCPDURL>/scpd/renderingcontrol.xml</SCPDURL>" + nl
    xml = xml + "        <controlURL>/control/renderingcontrol</controlURL>" + nl
    xml = xml + "        <eventSubURL>/event/renderingcontrol</eventSubURL>" + nl
    xml = xml + "      </service>" + nl
    xml = xml + "      <service>" + nl
    xml = xml + "        <serviceType>urn:schemas-upnp-org:service:ConnectionManager:1</serviceType>" + nl
    xml = xml + "        <serviceId>urn:upnp-org:serviceId:ConnectionManager</serviceId>" + nl
    xml = xml + "        <SCPDURL>/scpd/connectionmanager.xml</SCPDURL>" + nl
    xml = xml + "        <controlURL>/control/connectionmanager</controlURL>" + nl
    xml = xml + "        <eventSubURL>/event/connectionmanager</eventSubURL>" + nl
    xml = xml + "      </service>" + nl
    xml = xml + "    </serviceList>" + nl
    xml = xml + "  </device>" + nl
    xml = xml + "</root>"
    return xml
end function

function dlna_scpdHeader() as String
    return "<?xml version=" + Chr(34) + "1.0" + Chr(34) + " encoding=" + Chr(34) + "utf-8" + Chr(34) + "?><scpd xmlns=" + Chr(34) + "urn:schemas-upnp-org:service-1-0" + Chr(34) + "><specVersion><major>1</major><minor>0</minor></specVersion>"
end function

function dlna_arg(argName as String, dirVal as String, varName as String) as String
    return "<argument><name>" + argName + "</name><direction>" + dirVal + "</direction><relatedStateVariable>" + varName + "</relatedStateVariable></argument>"
end function

function dlna_var(varName as String, dataType as String) as String
    return "<stateVariable sendEvents=" + Chr(34) + "no" + Chr(34) + "><name>" + varName + "</name><dataType>" + dataType + "</dataType></stateVariable>"
end function

function dlna_buildAvtScpd() as String
    xml = dlna_scpdHeader() + "<actionList>"
    xml = xml + "<action><name>SetAVTransportURI</name><argumentList>" + dlna_arg("InstanceID","in","A_ARG_TYPE_InstanceID") + dlna_arg("CurrentURI","in","AVTransportURI") + dlna_arg("CurrentURIMetaData","in","AVTransportURIMetaData") + "</argumentList></action>"
    xml = xml + "<action><name>Play</name><argumentList>" + dlna_arg("InstanceID","in","A_ARG_TYPE_InstanceID") + dlna_arg("Speed","in","TransportPlaySpeed") + "</argumentList></action>"
    xml = xml + "<action><name>Pause</name><argumentList>" + dlna_arg("InstanceID","in","A_ARG_TYPE_InstanceID") + "</argumentList></action>"
    xml = xml + "<action><name>Stop</name><argumentList>" + dlna_arg("InstanceID","in","A_ARG_TYPE_InstanceID") + "</argumentList></action>"
    xml = xml + "<action><name>Seek</name><argumentList>" + dlna_arg("InstanceID","in","A_ARG_TYPE_InstanceID") + dlna_arg("Unit","in","A_ARG_TYPE_SeekMode") + dlna_arg("Target","in","A_ARG_TYPE_SeekTarget") + "</argumentList></action>"
    xml = xml + "<action><name>GetTransportInfo</name><argumentList>" + dlna_arg("InstanceID","in","A_ARG_TYPE_InstanceID") + dlna_arg("CurrentTransportState","out","TransportState") + dlna_arg("CurrentTransportStatus","out","TransportStatus") + dlna_arg("CurrentSpeed","out","TransportPlaySpeed") + "</argumentList></action>"
    xml = xml + "<action><name>GetPositionInfo</name><argumentList>" + dlna_arg("InstanceID","in","A_ARG_TYPE_InstanceID") + dlna_arg("Track","out","CurrentTrack") + dlna_arg("TrackDuration","out","CurrentTrackDuration") + dlna_arg("TrackMetaData","out","CurrentTrackMetaData") + dlna_arg("TrackURI","out","CurrentTrackURI") + dlna_arg("RelTime","out","RelativeTimePosition") + dlna_arg("AbsTime","out","AbsoluteTimePosition") + dlna_arg("RelCount","out","RelativeCounterPosition") + dlna_arg("AbsCount","out","AbsoluteCounterPosition") + "</argumentList></action>"
    xml = xml + "<action><name>GetMediaInfo</name><argumentList>" + dlna_arg("InstanceID","in","A_ARG_TYPE_InstanceID") + dlna_arg("NrTracks","out","NumberOfTracks") + dlna_arg("MediaDuration","out","CurrentMediaDuration") + dlna_arg("CurrentURI","out","AVTransportURI") + dlna_arg("CurrentURIMetaData","out","AVTransportURIMetaData") + dlna_arg("NextURI","out","NextAVTransportURI") + dlna_arg("NextURIMetaData","out","NextAVTransportURIMetaData") + dlna_arg("PlayMedium","out","PlaybackStorageMedium") + dlna_arg("RecordMedium","out","RecordStorageMedium") + dlna_arg("WriteStatus","out","RecordMediumWriteStatus") + "</argumentList></action>"
    xml = xml + "</actionList><serviceStateTable>"
    xml = xml + dlna_var("A_ARG_TYPE_InstanceID","ui4") + dlna_var("A_ARG_TYPE_SeekMode","string") + dlna_var("A_ARG_TYPE_SeekTarget","string")
    xml = xml + dlna_var("TransportState","string") + dlna_var("TransportStatus","string") + dlna_var("TransportPlaySpeed","string")
    xml = xml + dlna_var("CurrentTrack","ui4") + dlna_var("CurrentTrackDuration","string") + dlna_var("CurrentTrackMetaData","string") + dlna_var("CurrentTrackURI","string")
    xml = xml + dlna_var("RelativeTimePosition","string") + dlna_var("AbsoluteTimePosition","string") + dlna_var("RelativeCounterPosition","i4") + dlna_var("AbsoluteCounterPosition","i4")
    xml = xml + dlna_var("NumberOfTracks","ui4") + dlna_var("CurrentMediaDuration","string") + dlna_var("AVTransportURI","string") + dlna_var("AVTransportURIMetaData","string")
    xml = xml + dlna_var("NextAVTransportURI","string") + dlna_var("NextAVTransportURIMetaData","string") + dlna_var("PlaybackStorageMedium","string") + dlna_var("RecordStorageMedium","string") + dlna_var("RecordMediumWriteStatus","string")
    xml = xml + "</serviceStateTable></scpd>"
    return xml
end function

function dlna_buildRcScpd() as String
    xml = dlna_scpdHeader() + "<actionList>"
    xml = xml + "<action><name>GetVolume</name><argumentList>" + dlna_arg("InstanceID","in","A_ARG_TYPE_InstanceID") + dlna_arg("Channel","in","A_ARG_TYPE_Channel") + dlna_arg("CurrentVolume","out","Volume") + "</argumentList></action>"
    xml = xml + "<action><name>SetVolume</name><argumentList>" + dlna_arg("InstanceID","in","A_ARG_TYPE_InstanceID") + dlna_arg("Channel","in","A_ARG_TYPE_Channel") + dlna_arg("DesiredVolume","in","Volume") + "</argumentList></action>"
    xml = xml + "<action><name>GetMute</name><argumentList>" + dlna_arg("InstanceID","in","A_ARG_TYPE_InstanceID") + dlna_arg("Channel","in","A_ARG_TYPE_Channel") + dlna_arg("CurrentMute","out","Mute") + "</argumentList></action>"
    xml = xml + "<action><name>SetMute</name><argumentList>" + dlna_arg("InstanceID","in","A_ARG_TYPE_InstanceID") + dlna_arg("Channel","in","A_ARG_TYPE_Channel") + dlna_arg("DesiredMute","in","Mute") + "</argumentList></action>"
    xml = xml + "</actionList><serviceStateTable>"
    xml = xml + dlna_var("A_ARG_TYPE_InstanceID","ui4") + dlna_var("A_ARG_TYPE_Channel","string") + dlna_var("Volume","ui2") + dlna_var("Mute","boolean")
    xml = xml + "</serviceStateTable></scpd>"
    return xml
end function

function dlna_buildCmScpd() as String
    xml = dlna_scpdHeader() + "<actionList>"
    xml = xml + "<action><name>GetProtocolInfo</name><argumentList>" + dlna_arg("Source","out","SourceProtocolInfo") + dlna_arg("Sink","out","SinkProtocolInfo") + "</argumentList></action>"
    xml = xml + "<action><name>GetCurrentConnectionIDs</name><argumentList>" + dlna_arg("ConnectionIDs","out","CurrentConnectionIDs") + "</argumentList></action>"
    xml = xml + "<action><name>GetCurrentConnectionInfo</name><argumentList>" + dlna_arg("ConnectionID","in","A_ARG_TYPE_ConnectionID") + dlna_arg("RcsID","out","A_ARG_TYPE_RcsID") + dlna_arg("AVTransportID","out","A_ARG_TYPE_AVTransportID") + dlna_arg("ProtocolInfo","out","A_ARG_TYPE_ProtocolInfo") + dlna_arg("PeerConnectionManager","out","A_ARG_TYPE_ConnectionManager") + dlna_arg("PeerConnectionID","out","A_ARG_TYPE_ConnectionID") + dlna_arg("Direction","out","A_ARG_TYPE_Direction") + dlna_arg("Status","out","A_ARG_TYPE_ConnectionStatus") + "</argumentList></action>"
    xml = xml + "</actionList><serviceStateTable>"
    xml = xml + dlna_var("SourceProtocolInfo","string") + dlna_var("SinkProtocolInfo","string") + dlna_var("CurrentConnectionIDs","string")
    xml = xml + dlna_var("A_ARG_TYPE_ConnectionID","i4") + dlna_var("A_ARG_TYPE_RcsID","i4") + dlna_var("A_ARG_TYPE_AVTransportID","i4")
    xml = xml + dlna_var("A_ARG_TYPE_ProtocolInfo","string") + dlna_var("A_ARG_TYPE_ConnectionManager","string") + dlna_var("A_ARG_TYPE_Direction","string") + dlna_var("A_ARG_TYPE_ConnectionStatus","string")
    xml = xml + "</serviceStateTable></scpd>"
    return xml
end function

function dlna_buildSoapResponse(serviceType as String, actionName as String, fieldsXml as String) as String
    q = Chr(34)
    return "<?xml version=" + q + "1.0" + q + " encoding=" + q + "utf-8" + q + "?><s:Envelope xmlns:s=" + q + "http://schemas.xmlsoap.org/soap/envelope/" + q + " s:encodingStyle=" + q + "http://schemas.xmlsoap.org/soap/encoding/" + q + "><s:Body><u:" + actionName + "Response xmlns:u=" + q + dlna_escapeXml(serviceType) + q + ">" + fieldsXml + "</u:" + actionName + "Response></s:Body></s:Envelope>"
end function

function dlna_buildSoapFault(errCode as Integer, errDesc as String) as String
    q = Chr(34)
    return "<?xml version=" + q + "1.0" + q + " encoding=" + q + "utf-8" + q + "?><s:Envelope xmlns:s=" + q + "http://schemas.xmlsoap.org/soap/envelope/" + q + "><s:Body><s:Fault><faultcode>s:Client</faultcode><faultstring>UPnPError</faultstring><detail><UPnPError xmlns=" + q + "urn:schemas-upnp-org:control-1-0" + q + "><errorCode>" + errCode.ToStr() + "</errorCode><errorDescription>" + dlna_escapeXml(errDesc) + "</errorDescription></UPnPError></detail></s:Fault></s:Body></s:Envelope>"
end function
