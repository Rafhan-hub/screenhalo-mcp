// screenhalo-mcp: an MCP server (stdio) that lets AI assistants such as
// Claude and Cursor drive ScreenHalo. It ships inside ScreenHalo.app and
// passes each tool call to the running app over a private Unix socket,
// opening ScreenHalo first if needed. Nothing goes over the network.

import Foundation

signal(SIGPIPE, SIG_IGN)
setvbuf(stdout, nil, _IOFBF, 1 << 16)

let bundleID = "com.skyloopapps.screenhalo"
let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "dev"
let socketPath = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("ScreenHalo/mcp.sock").path

// MARK: - Output

let outLock = NSLock()

func send(_ obj: [String: Any]) {
    guard var data = try? JSONSerialization.data(withJSONObject: obj, options: [.withoutEscapingSlashes]) else { return }
    data.append(0x0A)
    outLock.lock(); defer { outLock.unlock() }
    FileHandle.standardOutput.write(data)
}

func log(_ s: String) {
    FileHandle.standardError.write(Data("[screenhalo-mcp] \(s)\n".utf8))
}

func reply(_ id: Any, _ result: [String: Any]) { send(["jsonrpc": "2.0", "id": id, "result": result]) }

func replyError(_ id: Any, _ code: Int, _ message: String) {
    send(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]])
}

// MARK: - Tools

func schema(_ props: [String: Any] = [:], required: [String] = []) -> [String: Any] {
    var s: [String: Any] = ["type": "object", "properties": props]
    if !required.isEmpty { s["required"] = required }
    return s
}

let recordingID: [String: Any] = ["type": "string", "description": "Recording id or name from list_recordings. Leave out for the newest recording."]

func tool(_ name: String, _ title: String, _ description: String, _ input: [String: Any] = schema(),
          readOnly: Bool = false, destructive: Bool = false) -> [String: Any] {
    ["name": name, "title": title, "description": description, "inputSchema": input,
     "annotations": ["title": title, "readOnlyHint": readOnly, "destructiveHint": destructive, "openWorldHint": false]]
}

let tools: [[String: Any]] = [
    tool("get_status", "ScreenHalo status",
         "Is ScreenHalo recording, paused or idle; how long the take is; Free or Pro plan; permissions; the newest recording. Call this first if unsure.",
         readOnly: true),
    tool("list_windows", "List windows and displays",
         "Open windows (id, app, title, position and size in screen points, top-left origin like a screenshot) and displays. Use before start_recording to record one window.",
         readOnly: true),
    tool("start_recording", "Start recording",
         """
         Start recording the screen, one window or an area. ScreenHalo shows a 3-2-1 countdown (unless countdown is false), \
         then records with automatic zoom that follows clicks and typing, a smooth pointer and a background. \
         Returns once recording has begun. Then do the task the video should show, and call stop_recording (or give max_seconds to stop after a set time).
         """,
         schema([
            "window_id": ["type": "integer", "description": "Record only this window (id from list_windows)."],
            "app": ["type": "string", "description": "Record the front window of this app, e.g. \"Safari\" or \"Xcode\" (matches app name, then window title)."],
            "area": ["type": "object", "description": "Record this part of the screen, in screen points with a top-left origin.",
                     "properties": ["x": ["type": "number"], "y": ["type": "number"], "width": ["type": "number"], "height": ["type": "number"]],
                     "required": ["x", "y", "width", "height"]],
            "display_id": ["type": "integer", "description": "Which display to record when recording the whole screen (id from list_windows)."],
            "microphone": ["type": "boolean", "description": "Record the user's voice (for narration). Default false."],
            "system_audio": ["type": "boolean", "description": "Record the computer's sound. Default false."],
            "camera": ["type": "boolean", "description": "Show the user's webcam in a bubble. Default: the user's current setting."],
            "countdown": ["type": "boolean", "description": "Show 3-2-1 before recording. Default true."],
            "max_seconds": ["type": "number", "description": "Stop by itself after this many seconds (a safety net)."],
         ])),
    tool("focus_on", "Zoom in on a point",
         """
         While recording: zoom the video in on a point of the screen from now on, for a few seconds. \
         Use it when you drive apps with scripts or keyboard (no real pointer clicks), or to point the viewer at something. \
         Coordinates are screen points with a top-left origin, as in a screenshot.
         """,
         schema([
            "x": ["type": "number"], "y": ["type": "number"],
            "seconds": ["type": "number", "description": "How long to stay zoomed in. Default 3."],
            "zoom": ["type": "number", "description": "Zoom level, 1.2 to 4. Default 2."],
         ], required: ["x", "y"])),
    tool("pause_recording", "Pause recording", "Pause the take; nothing is recorded until resume_recording. Use it to skip loading screens or setup."),
    tool("resume_recording", "Resume recording", "Continue a paused take."),
    tool("stop_recording", "Stop recording",
         "Stop and save the take. Automatic zooms are made from the clicks and typing. Returns the recording's id, length and number of zooms.",
         schema(["open_editor": ["type": "boolean", "description": "Open the take in ScreenHalo's editor for the user. Default true."]])),
    tool("discard_recording", "Discard recording", "Stop the current take and throw it away without saving.", destructive: true),
    tool("list_recordings", "List recordings", "The user's ScreenHalo recordings, newest first: id, name, length, zooms, shape, background.",
         schema(["limit": ["type": "integer", "description": "How many, default 10."]]), readOnly: true),
    tool("preview_frame", "Preview a frame",
         "See one finished frame of a recording as an image, exactly as it will export (zoom, pointer, background, camera, captions). Use it to check the video before exporting.",
         schema(["recording_id": recordingID,
                 "seconds": ["type": "number", "description": "Time in the video. Default: the middle of the first zoom."]]),
         readOnly: true),
    tool("edit_recording", "Edit recording",
         "Change a recording's look: name, shape, background, zoom strength and pointer. Shapes other than 16:9 and source are Pro.",
         schema([
            "recording_id": recordingID,
            "name": ["type": "string"],
            "shape": ["type": "string", "enum": ["16:9", "9:16", "1:1", "4:3", "source"], "description": "9:16 for Reels/Shorts/TikTok, 1:1 for feeds, 16:9 for YouTube."],
            "background": ["type": "string", "enum": ["Dusk", "Ocean", "Mint", "Sunset", "Peach", "Lime", "Midnight", "Plum", "Graphite", "Paper", "Black", "White"]],
            "zoom_level": ["type": "number", "description": "Redo the automatic zooms at this level, 1.2 to 4 (2 is the default)."],
            "auto_zoom": ["type": "boolean", "description": "false removes all zooms."],
            "calm_zoom": ["type": "boolean", "description": "Slower, gentler zoom moves."],
            "hide_pointer": ["type": "boolean"],
            "show_keys": ["type": "boolean", "description": "Show keyboard shortcuts pressed (⌘C, ⌘V…) on screen."],
            "click_rings": ["type": "boolean", "description": "A ring where each click happens."],
         ])),
    tool("add_zoom", "Add a zoom",
         "Add a zoom to a saved recording between two times. Give x and y (0 to 1 across the recorded area, top-left origin) to hold on a spot, or leave them out to follow the pointer.",
         schema([
            "recording_id": recordingID,
            "start": ["type": "number", "description": "Seconds."], "end": ["type": "number", "description": "Seconds."],
            "x": ["type": "number"], "y": ["type": "number"],
            "zoom": ["type": "number", "description": "1.2 to 4."],
         ], required: ["start", "end"])),
    tool("add_captions", "Add captions",
         "Write captions from the recording's voice, timed to every word, on the Mac. Needs a take recorded with microphone. Captions are a Pro export feature.",
         schema(["recording_id": recordingID])),
    tool("export_recording", "Export video",
         """
         Make the finished video file. Presets: standard (MP4 1080p, free), small (MP4 720p, free), \
         4k (HEVC 2160p, Pro), gif (Pro), prores (Pro). Free exports carry a small "Made with ScreenHalo" badge. \
         Saves to ~/Movies/ScreenHalo Exports unless path is given. Returns the file path.
         """,
         schema([
            "recording_id": recordingID,
            "preset": ["type": "string", "enum": ["standard", "small", "4k", "gif", "prores"]],
            "path": ["type": "string", "description": "File or folder to save to (~ allowed)."],
            "reveal_in_finder": ["type": "boolean"],
         ])),
    tool("open_recording", "Open in editor", "Open a recording in ScreenHalo's editor so the user can fine-tune it.",
         schema(["recording_id": recordingID])),
]

let instructions = """
ScreenHalo is a Mac screen recorder that makes polished product videos: it zooms in automatically where the user clicks and types, smooths the pointer and adds a background.

Typical flow: list_windows → start_recording (pick a window or app) → do the task with your other tools, calmly, pausing a second after each step → stop_recording → preview_frame to check → edit_recording for shape/background → export_recording → tell the user the file path.

Zoom follows real pointer clicks and typing. When you act through scripts or a browser extension instead of the real pointer, call focus_on at each important spot while recording, or add_zoom afterwards.

Recording is always visible to the user (countdown, on-screen controls and the macOS recording indicator). Only record what the user asked for, and close private windows first. Free plan: 720p/1080p MP4 with a small badge. Pro removes the badge and adds 4K, GIF, ProRes, captions and 9:16/1:1/4:3 shapes (https://screenhalo.app/pricing).
"""

// MARK: - Prompts

let prompts: [[String: Any]] = [
    ["name": "record_demo", "title": "Record a product demo",
     "description": "Record a short, zoomed demo video of something on this Mac and export it.",
     "arguments": [["name": "what", "description": "What the video should show, e.g. \"signing up on myapp.com in Safari\"", "required": true],
                   ["name": "shape", "description": "16:9 (default), 9:16 for Reels/Shorts, 1:1", "required": false]]],
    ["name": "readme_gif", "title": "Make a GIF for a README",
     "description": "Record a few seconds of a feature and export a small looping GIF (Pro).",
     "arguments": [["name": "what", "description": "The feature to show", "required": true]]],
]

func promptText(_ name: String, _ args: [String: String]) -> String? {
    let what = args["what"] ?? "the task"
    switch name {
    case "record_demo":
        let shape = args["shape"] ?? "16:9"
        return """
        Use ScreenHalo to record a short demo video of: \(what).
        1. Plan the steps first, and get the app or page ready (signed in, right page, private windows closed).
        2. list_windows, then start_recording on the right window with max_seconds as a safety net.
        3. Do the steps calmly, pausing about a second after each. If you are not using the real pointer, call focus_on at each important spot.
        4. stop_recording, then preview_frame at two or three moments to check it looks right.
        5. edit_recording with shape \(shape) and a background that suits the app.
        6. export_recording with preset standard, and tell me where the file is.
        """
    case "readme_gif":
        return """
        Use ScreenHalo to make a short GIF for a README showing: \(what).
        Record only the relevant window, keep it under 15 seconds, pause a moment at the end. Then stop_recording, preview_frame to check, and export_recording with preset gif. If the user is on the Free plan, explain that GIF needs Pro and offer a small MP4 instead.
        """
    default: return nil
    }
}

// MARK: - Talking to the app

func connectApp() -> Int32? {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    socketPath.withCString { cs in
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            _ = memcpy(buf.baseAddress!, cs, min(strlen(cs) + 1, buf.count - 1))
        }
    }
    let r = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    if r != 0 { close(fd); return nil }
    var one: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    return fd
}

/// The ScreenHalo.app this helper lives in, if it lives in one.
func appBundlePath() -> String? {
    var url = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return url.pathExtension == "app" ? url.path : nil
}

let launchLock = NSLock()

/// Connects to ScreenHalo, opening it in the background if it isn't running.
func connectOrLaunch() -> Int32? {
    if let fd = connectApp() { return fd }
    launchLock.lock(); defer { launchLock.unlock() }
    if let fd = connectApp() { return fd }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    p.arguments = appBundlePath().map { ["-g", $0] } ?? ["-g", "-b", bundleID]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run(); p.waitUntilExit() } catch { return nil }
    for _ in 0..<60 {
        usleep(250_000)
        if let fd = connectApp() { return fd }
    }
    return nil
}

func writeAll(_ fd: Int32, _ data: Data) -> Bool {
    data.withUnsafeBytes { raw in
        var off = 0
        while off < raw.count {
            let n = write(fd, raw.baseAddress! + off, raw.count - off)
            if n <= 0 { return false }
            off += n
        }
        return true
    }
}

var clientName = "unknown"

/// Runs one tool in the app. Progress lines are passed to `onProgress`.
func callApp(_ name: String, _ args: [String: Any], onProgress: (Double) -> Void) -> [String: Any] {
    guard let fd = connectOrLaunch() else {
        return ["text": "Couldn't reach ScreenHalo. Make sure ScreenHalo is installed (https://screenhalo.app/download) and open it once.", "error": true]
    }
    defer { close(fd) }
    guard var req = try? JSONSerialization.data(withJSONObject: ["tool": name, "args": args, "client": clientName]) else {
        return ["text": "Bad arguments.", "error": true]
    }
    req.append(0x0A)
    guard writeAll(fd, req) else { return ["text": "ScreenHalo closed the connection.", "error": true] }
    var buffer = Data()
    var chunk = [UInt8](repeating: 0, count: 65536)
    while true {
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            if let p = obj["progress"] as? Double { onProgress(p); continue }
            return obj
        }
        let n = read(fd, &chunk, chunk.count)
        if n <= 0 { return ["text": "ScreenHalo stopped answering (it may have quit).", "error": true] }
        buffer.append(chunk, count: n)
    }
}

// MARK: - JSON-RPC

let supported = ["2025-06-18", "2025-03-26", "2024-11-05"]

func handle(_ msg: [String: Any]) {
    let method = msg["method"] as? String ?? ""
    let params = msg["params"] as? [String: Any] ?? [:]
    guard let id = msg["id"] else { return }   // notifications need no answer

    switch method {
    case "initialize":
        if let info = params["clientInfo"] as? [String: Any], let n = info["name"] as? String { clientName = n }
        let asked = params["protocolVersion"] as? String ?? supported[0]
        reply(id, [
            "protocolVersion": supported.contains(asked) ? asked : supported[0],
            "capabilities": ["tools": ["listChanged": false], "prompts": ["listChanged": false]],
            "serverInfo": ["name": "screenhalo", "title": "ScreenHalo", "version": version],
            "instructions": instructions,
        ])
    case "ping":
        reply(id, [:])
    case "tools/list":
        reply(id, ["tools": tools])
    case "prompts/list":
        reply(id, ["prompts": prompts])
    case "prompts/get":
        let name = params["name"] as? String ?? ""
        let args = params["arguments"] as? [String: String] ?? [:]
        guard let text = promptText(name, args) else { return replyError(id, -32602, "Unknown prompt \(name)") }
        reply(id, ["messages": [["role": "user", "content": ["type": "text", "text": text]]]])
    case "tools/call":
        let name = params["name"] as? String ?? ""
        guard tools.contains(where: { $0["name"] as? String == name }) else {
            return replyError(id, -32602, "Unknown tool \(name)")
        }
        let args = params["arguments"] as? [String: Any] ?? [:]
        let token = (params["_meta"] as? [String: Any])?["progressToken"]
        var last = -1.0
        let out = callApp(name, args) { p in
            guard let token, p - last >= 0.02 || p >= 1 else { return }
            last = p
            send(["jsonrpc": "2.0", "method": "notifications/progress",
                  "params": ["progressToken": token, "progress": p, "total": 1.0, "message": "Exporting…"]])
        }
        var content: [[String: Any]] = []
        if let img = out["image"] as? String {
            content.append(["type": "image", "data": img, "mimeType": out["mime"] as? String ?? "image/jpeg"])
        }
        content.append(["type": "text", "text": out["text"] as? String ?? ""])
        reply(id, ["content": content, "isError": out["error"] as? Bool ?? false])
    default:
        replyError(id, -32601, "Method not found: \(method)")
    }
}

// Tool calls can take a while (recording, exporting), so each runs on its
// own thread and the reader keeps answering pings meanwhile.
let work = DispatchQueue(label: "screenhalo-mcp.work", attributes: .concurrent)

if CommandLine.arguments.contains("--version") {
    print("screenhalo-mcp \(version)")
    exit(0)
}

while let line = readLine(strippingNewline: true) {
    guard !line.isEmpty else { continue }
    guard let data = line.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: data) else {
        send(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
        continue
    }
    let messages = (obj as? [[String: Any]]) ?? [(obj as? [String: Any]) ?? [:]]
    for msg in messages {
        if msg["method"] as? String == "initialize" { handle(msg) }   // before anything else
        else { work.async { handle(msg) } }
    }
}
exit(0)
