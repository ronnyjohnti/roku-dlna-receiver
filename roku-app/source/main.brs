sub Main(args as Object)
    screen = CreateObject("roSGScreen")
    msgPort = CreateObject("roMessagePort")
    screen.setMessagePort(msgPort)

    scene = screen.CreateScene("MainScene")
    screen.show()

    inputObj = CreateObject("roInput")
    inputObj.SetMessagePort(msgPort)

    if args <> invalid and args.DoesExist("url") and args.url <> ""
        scene.launchParams = args
    end if

    while true
        msg = wait(0, msgPort)
        msgType = type(msg)

        if msgType = "roSGScreenEvent"
            if msg.isScreenClosed() then exit while
        else if msgType = "roInputEvent"
            if msg.IsInput()
                info = msg.GetInfo()
                if info <> invalid and info.DoesExist("url") and info.url <> ""
                    scene.launchParams = info
                end if
            end if
        end if
    end while
end sub
