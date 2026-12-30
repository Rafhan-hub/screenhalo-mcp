# ScreenHalo MCP server

Let Claude, Claude Code, Cursor or any other MCP app record your Mac screen with
[ScreenHalo](https://screenhalo.app/mcp): pick a window, record, zoom in where it matters,
pick a shape and background, and export a ready-to-share video.

The MCP server ships **inside the ScreenHalo app** (macOS 14 Sonoma or later, version 1.0.4+).
This repository holds its source (`Sources/screenhalo-mcp/main.swift`, MIT): a small stdio server
that passes each tool call to the running ScreenHalo app. The app itself (recording, zoom,
editor, export) is closed source and is needed for the tools to do anything.

![ScreenHalo Settings › AI assistants](images/ai-assistants.png)

## Install

1. Download ScreenHalo (free): https://screenhalo.app/download and move it to Applications.
2. Open ScreenHalo › Settings › **AI assistants** and click **Add to Claude** or **Add to Cursor**,
   or copy the Claude Code command.

Manual setup, if you prefer:

**Claude Code**

```sh
claude mcp add --scope user screenhalo -- /Applications/ScreenHalo.app/Contents/MacOS/screenhalo-mcp
```

**Claude Desktop** (`~/Library/Application Support/Claude/claude_desktop_config.json`) and
**Cursor** (`~/.cursor/mcp.json`):

```json
{
  "mcpServers": {
    "screenhalo": {
      "command": "/Applications/ScreenHalo.app/Contents/MacOS/screenhalo-mcp"
    }
  }
}
```

## Try it

> Record a 20 second demo of the Safari window, zoom in on the sign-up button, and export it as an MP4.

## Tools

| Tool | What it does |
|------|--------------|
| `get_status` | Is ScreenHalo recording, paused or idle |
| `list_windows` | Windows and displays you can record |
| `start_recording` | Record a window, an app, an area or a display (mic, system audio, camera, countdown, max length) |
| `focus_on` | Zoom in on a point while recording |
| `pause_recording` / `resume_recording` | Skip loading screens |
| `stop_recording` | Save the take (optionally open the editor) |
| `discard_recording` | Throw the take away |
| `list_recordings` | Your recordings, newest first |
| `preview_frame` | A still frame of a recording, as an image |
| `edit_recording` | Name, shape (16:9, 9:16, 1:1…), background, zoom level, pointer, keys, click rings |
| `add_zoom` | Add a zoom at a time and place |
| `add_captions` | Captions from the recording's audio |
| `export_recording` | MP4 (standard or small); 4K, GIF and ProRes on Pro |
| `open_recording` | Open a recording in ScreenHalo's editor |

Prompts: `record_demo`, `readme_gif`.

## Privacy

- Everything stays on your Mac. The server talks to the running app over a Unix socket that only
  your user can open; nothing goes over the network.
- Microphone and system audio are **off** unless the assistant asks for them.
- You can turn the whole thing off in Settings › AI assistants.

## Free and Pro

Recording, auto zoom and 720p/1080p MP4 export are free (with a small ScreenHalo badge).
Pro removes the badge and adds 4K, GIF, ProRes, vertical/square shapes and more:
https://screenhalo.app/pricing

## Build from source

```sh
swift build -c release
.build/release/screenhalo-mcp   # needs ScreenHalo installed
```

Most people should use the copy inside the app instead.

## Help

https://screenhalo.app/mcp · hello@screenhalo.app
