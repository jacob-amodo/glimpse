---
name: glimpse
description: Show, don't tell. Use whenever an answer has a visual form, instead of describing it in text: a place, address, route or building (3D map); an image, plot, chart, screenshot or render; a diagram or HTML page you make; a website, PDF or SVG; a video, YouTube link or camera; a meeting transcript, an email or a Claude Code session to read along; an image or video in Google Drive. Also when the user asks to display, show, pop up, put on screen, list or close a glimpse (a display window). Not for things the user already has open.
---

# glimpse

`glimpse` opens glimpses: native, borderless windows that the user sees on their
desktop. A background daemon keeps track of them. Every command prints one
line of JSON; exit status 1 means `{"error": "..."}`.

**Show, don't tell.** The user prefers seeing to reading. When something you
are explaining has a visual form, open a glimpse and keep your text to a line
about what it shows. If nothing visual exists yet, make it: plot data to a PNG,
write an HTML or SVG page (a diagram, a comparison, a dashboard) to your
scratch folder and open it with the web glimpse, or put a place or route on
a map.

## Pick a glimpse

Each glimpse has a name, a description and tags. Find the one that fits what
you want to show, then use its `usage` line:

```bash
glimpse find screenshot   # matching glimpses, best first: name, description, tags, usage
glimpse kinds             # every glimpse
```

`find` takes plain words ("plot", "photo", "png"); `[]` means no glimpse fits.
Both work without the daemon.

## Commands

```bash
glimpse open NAME ARGS... [--x X --y Y --width W --height H --on-top --title TEXT]
glimpse open image /abs/or/relative/path.png       # e.g.
glimpse list            # open windows: id, kind, title, frame, opened_at
glimpse act ID ACTION [ARGS...]   # act on an open window; actions are listed by `kinds`
glimpse close ID
glimpse close --all
glimpse ping            # is the daemon running?
```

Use `act` when the user asks you to change what an open window shows (for
example "jump halfway"), instead of reopening it. It prints the action's
result.

`open` returns the window, for example
`{"id":"image-7","kind":"image","title":"Plot","frame":{"x":100,"y":80,"width":640,"height":480},"opened_at":"..."}`.
Keep the `id` to close it later.

Geometry is in screen points, origin at the top-left of the main screen.
Without a size the window takes the image's natural size, shrunk to fit 80 %
of the screen; give only `--width` or `--height` to keep the aspect ratio.
Without a position it is centred.

Images: PNG, JPEG, GIF, TIFF, BMP, HEIC, WebP. Web: http(s) URLs or local
files (HTML, SVG, PDF); `--css FILE` / `--style "CSS"` restyle the page (add
`!important` to beat the page's own `!important` rules). Video: YouTube links
(needs yt-dlp), .mp4/.m4v/.mov/.3gp files, http(s)/HLS URLs, `rtsp://` cameras
(needs ffmpeg); `--audio hover|always|off` (default hover: sound only under the
pointer), `--volume 0-1` (default 0.5), `--loop`, `--max-height` (YouTube, default 720;
raise only when asked). A blinking LOADING overlay
shows until the first frame.

## Transcripts

`glimpse open transcript FILE` shows a past transcript, one utterance per line.
For a Notion meeting: fetch the meeting page with the Notion connector's
`fetch` and `include_transcript: true`, write the spoken lines (the last
section of the page, one paragraph per utterance) to a text file in your
scratch folder, and open that. Don't save transcripts in the user's projects.

When the user asks to move it, use its actions; utterances count from 1:

```bash
glimpse act ID goto --fraction 0.5     # "jump halfway"
glimpse act ID goto --utterance 120
glimpse act ID find "camera" [--match 2]   # marks every match, jumps to one
glimpse act ID unmark
```

Each prints the utterance it jumped to (and the match numbers for `find`), so
you can tell the user what is on screen. To find a topic rather than a word,
read the file yourself and `goto` the utterance.

## Claude Code sessions

`glimpse open agent FILE` shows a Claude Code session and follows it live.
Sessions are `~/.claude/projects/<project folder>/<session id>.jsonl`; the
newest is `ls -t ~/.claude/projects/*/*.jsonl | head -1`, and your own is the
one named after your session id. A subagent's session is
`<session id>/subagents/agent-<id>.jsonl` next to it (newest:
`ls -t ~/.claude/projects/*/*/subagents/*.jsonl | head -1`). Actions are as
for transcripts. Session
files hold everything said and run in that session: open only ones the user
asks for.

## Email

`glimpse open email FILE` shows one email. Get it with the Gmail connector
(`search_threads`, then `get_message`) and write it to a text file in your
scratch folder, never the user's projects:

```text
Subject: <subject>
From: <display name> <address>
Date: <date as given, e.g. 2026-12-10T12:11:24Z>

<plaintextBody, as is>
```

Actions are as for transcripts, over paragraphs: `goto --paragraph N |
--fraction F`, `find TEXT [--match K]`, `unmark`.

## Text the user sends you

In a transcript or email window the user can select lines and choose Send
to Claude. Whenever such a window is open, keep a background wait running:

```bash
glimpse inbox --wait     # run in the background; exits when something arrives
```

It prints a JSON list of entries: `type`, `text`, `window`, `kind`, `title`,
`items` (paragraph or utterance numbers, from 1) and `sent_at`.

- `"type": "selection"`: lines the user selected and sent; `text` is them,
  as written. Analyse them (what they say, what matters, what to do).
- `"type": "message"`: the user typed `text` in an agent window's input line.
  Treat it like a message in the chat and answer it; `selection`, if
  present, is what they had selected, as context. In an agent window
  following your session, your reply shows there.

Then start the wait again. Stop waiting when you close the windows. Without
`--wait`, `glimpse inbox` returns what is pending at once; read entries are
not returned again.

## Maps

`glimpse open map PLACE` shows a place (name, address or `"LAT,LON"`) on a
dark 3D map, buildings as blocks; `--pitch` (0-80), `--heading`,
`--distance` (metres), `--orbit`. Then, on its id:

- `fly PLACE [--distance M ...]`, `view --heading 90`, `orbit [--speed 8 | --stop]`
- `pin PLACE [--label TEXT]`, `highlight PLACE` (the building there turns blue)
- `route --from A --to B [--via "C; D"] [--by walk|cycle|drive]`: real directions;
  `route --path "LAT,LON; LAT,LON; ..."`: a line you choose.
- `clear` removes pins, routes and highlights.

Use a city or postcode with building names ("Dearing House, Sheffield").
The caption at the bottom says "NOT FOUND" if a place isn't found.

## Code and text in Neovim

`glimpse open vim FILE [--line N]` opens Neovim (the user's own config) on a
file or folder; the user can type in it. Drive it on its id:

- `keys "ciwnew<Esc>"`: type keys (Vim notation); `cmd "w"`: an Ex command
- `goto --line N`, `edit FILE`

Each prints the window's `socket`. Read with
`nvim --server SOCKET --remote-expr EXPR`, e.g. `join(getline(1, '$'), "\n")`
or `line('.')`. Use it to walk the user through code, or to edit with them.

## 3D parts (STL, STEP)

`glimpse open model FILE [--spin]` shows a part from a `.stl`, `.step` or
`.stp` file with its name and stats (size in mm, volume, area, triangles);
the user drags to rotate and scrolls to zoom. Use it whenever a CAD part or
print is discussed. Turn it on its id: `view front|back|left|right|top|bottom|iso`,
`spin [--stop]`.

`glimpse open drawing FILE.step [--hidden]` shows the same part as drawing
views (front, top, right in third angle, isometric), without border or
title block; `hidden [--off]` toggles dashed hidden lines, `focus
front|top|right|iso|all` flies to a view while you talk about it. Use it when the
discussion is about a part's geometry or its manufacture drawing.

## A day's calendar

For "what's on today/tomorrow", get the day's events from the Google
Calendar connector, write them to a JSON file in the scratchpad and open
`glimpse open agenda FILE`:

```json
{"date": "2026-12-21", "events": [
  {"title": "Standup", "start": "2026-12-21T10:00:00Z", "end": "2026-12-21T10:15:00Z",
   "location": "Google Meet", "people": ["Amanda Matthes"], "status": "accepted"},
  {"title": "Holiday", "start": "2026-12-21"}]}
```

Times as the connector gives them (with offset); a date alone is all-day.
`people` are names (from the email when there is no display name), without
the user and group calendars; `status` is the user's own response. `focus N`
highlights an event while you talk about it.

## Google Drive images and videos

Pass a Drive link (`https://drive.google.com/file/d/ID/...`) as the source:

```bash
glimpse open video "https://drive.google.com/file/d/ID/view" --title "Test rig"
glimpse open image "https://drive.google.com/file/d/ID/view" --title "Board photo"
```

Videos stream, at any size; images are downloaded first. Find the link with
the Google Drive connector's `search_files` (its `viewUrl`).

This needs Glimpse signed in to Drive. If an error says
`not signed in to Google Drive` or asks to sign in again, tell the user to
run `glimpse drive login` (it opens their browser), or run it for them and
let them approve in the browser. `glimpse drive status` shows the account.

Without a sign-in, files up to 10 MB can still come through the connector:
`download_file_content` saves the file and gives its path (`saved to PATH`,
or `source: PATH` for an image); open that path.

## Managing windows

You manage the windows; the user can also close one from its right-click menu
(and drag it, or right-drag it, to move it).

- Give each window a short `--title`, so `list` tells you what is on screen.
- Before opening, `list` and close windows that are no longer relevant, or
  that this one replaces (for example the previous version of a plot).
- Close your windows when the task they support is done, unless the user
  wants to keep them.
- Use `--on-top` only for something the user should keep in view while they
  work in another app.
- Tell the user in one line what you opened.

If the daemon is not running, the error says so. Tell the user to run
`scripts/install-service.sh` in the GLIMPSE repo; do not start it
yourself.
