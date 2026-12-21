# Glimpse

Glimpses: native, borderless macOS windows Claude opens through a skill to
show the user something. Claude opens, lists and closes them with the
`glimpse` command; the user can drag a window to move it (or right-drag,
anywhere), and close it from its right-click menu.

Project code: PDEV. Design decisions: [docs/design-log.md](docs/design-log.md).

## Design principles

Every change is judged against these four.

| Principle | In this repo |
| --- | --- |
| **Composition** | A glimpse is assembled from shared parts: the `GlimpseHost` window shell, its content view, `GlimpseFonts`. Several windows combine into one layout instead of special cases. |
| **Modularity** | One goal per unit, contract first. Each glimpse is an Elixir module plus a Swift helper; units depend only on each other's contracts. |
| **Reusability** | Shared code exists once (`GlimpseHost`, `GlimpseFonts`, `WindowOptions`, the protocol). A new glimpse supplies only its content. |
| **Adaptability** | Nothing assumes one screen setup, kind or font: displays are measured at run time, glimpses are found at run time, the protocol takes new commands without breaking old ones. |

## Glimpses

Each glimpse describes itself with a **name**, a **description** and **tags**,
so Claude can find the right one:

```bash
glimpse find screenshot   # glimpses matching the words, best first
glimpse kinds             # every glimpse: name, description, tags, usage
```

Both answer from the CLI itself, without the daemon.

Some glimpses take **actions** on an open window, such as jumping to part of
a transcript: `glimpse act ID ACTION [ARGS]`. `glimpse kinds` lists each
glimpse's actions with its usage.

The user can **send text to Claude** from the text glimpses (transcript,
email): drag across lines to select them (double-click selects a whole
paragraph or utterance), then right-click → Send to Claude. The daemon keeps
what was sent in an inbox until Claude reads it with `glimpse inbox`;
`glimpse inbox --wait` blocks until something arrives, so Claude can run it
in the background and answer as soon as the user sends. Dragging where there
is no text still moves the window.

The last line of an **agent** window is an **input line**: click it, type,
and Return sends the message to Claude the same way, with any selected lines
as context. Esc clears it; the up and down arrows scroll. The message also
shows at once as a `YOU:` line, and Claude's answer follows as the session
is written.

| Name    | Shows | Arguments |
| ------- | ----- | --------- |
| `image` | One image file (PNG, JPEG, GIF, TIFF, BMP, HEIC, WebP), scaled to the window, aspect kept | `PATH` |
| `web`   | A web page or local file (HTML, SVG, PDF), restyled with custom CSS | `URL [--css FILE] [--style CSS]` |
| `video` | A YouTube link, video file, http(s)/HLS URL or RTSP camera stream | `SOURCE [--audio MODE] [--volume V] [--loop] [--max-height H]` |
| `transcript` | A past transcript, read line by line like a teleprompter | `PATH [--lines N] [--size PT]` |
| `email` | One email: subject, sender and date on top, the body read line by line | `PATH [--lines N] [--size PT]` |
| `agent` | A Claude Code session, read like a transcript and followed live | `PATH [--lines N] [--size PT]` |

`image` is the basic tool and the template for the others (see
[Adding a glimpse](#adding-a-glimpse)).

### Image glimpse

A borderless window containing an image. Right-click brings up a menu with
**Close**. Claude mostly manages these windows itself: it gives each a title,
closes the ones that are no longer relevant, and replaces old versions (rules
in [skill/glimpse/SKILL.md](skill/glimpse/SKILL.md)).

```bash
glimpse open image plot.png --title "Loss curve"
glimpse open image photo.jpg --x 100 --y 80 --width 400 --on-top
glimpse list
glimpse close image-7
glimpse close --all
```

Each command prints one line of JSON; exit status 1 means `{"error": "..."}`.
Positions and sizes are in screen points from the top-left of the primary
screen. Without a size the window takes the image's natural size, at most 80 %
of the screen; give one of `--width`/`--height` to keep the aspect ratio.
Without a position it is centred. `--on-top` keeps it above other apps;
otherwise it goes behind whichever app the user clicks next.

### Web glimpse

A borderless window showing a web page or local file, with your own CSS
injected after the page's styles (so it wins ties; use `!important` to beat
the page's own `!important` rules). `--css` reads a file, `--style` takes CSS
text; with both, `--style` comes last. The page loads before the window
appears: a page that fails to load is an error, and one still loading after
4 s is shown anyway. Without a size the window is 1024 × 768, shrunk to fit.
It scrolls with the wheel or trackpad; clicks drag the window, as in every
glimpse, so links can't be followed.

```bash
glimpse open web https://example.com --css theme.css --title "Example, themed"
glimpse open web report.html --style "body { font: 15px 'Avenir Next' }"
```

### Video glimpse

A borderless window playing a video. Until the first frame it shows a
blinking **LOADING** overlay (no spinner); a failure turns it into a steady
message.

| Source | Played by | Needs |
| ------ | --------- | ----- |
| `.mp4`, `.m4v`, `.mov`, `.3gp` file (path or `file://`) | AVPlayer | |
| http(s) video or HLS (`.m3u8`) URL | AVPlayer | |
| YouTube link (watch, youtu.be, shorts, embed, live; `t=`/`start=` honoured) | yt-dlp finds YouTube's HLS playlist, AVPlayer streams it | `yt-dlp` |
| `rtsp://` / `rtsps://` | ffmpeg re-encodes to JPEG frames | `ffmpeg` |

`--audio hover` (default) plays sound only while the pointer is over the
window; `always` and `off` do what they say. `--volume` is 0–1, default 0.5.
RTSP has no sound. YouTube plays at up to 720p; `--max-height 1080` allows more. Files are checked before the window appears; YouTube and
RTSP connect behind the overlay. Without a size the window takes the video's
size (files, URLs) or 960 × 540. Tools are looked up in the daemon's `PATH`,
`~/.local/bin` and `/usr/local/bin`.

```bash
glimpse open video https://youtu.be/aqz-KE-bpKQ?t=60 --title "Big Buck Bunny"
glimpse open video clip.mov --loop --audio off
glimpse open video rtsp://camera.local:554/stream1 --title "Front door"
```

### Transcript glimpse

A past transcript (a UTF-8 text file, one utterance per line) in a slightly
translucent dark panel, about ten words wide and `--lines` tall (default 15).
The bottom line is the current one, white at `--size` points (default 20);
earlier lines are 88 % of that, light grey, darker towards the top. Scrolling moves
whole lines: one per line height of trackpad travel, one per wheel notch.
Text is in the title font, upper case. `Glimpse.Transcript` drops timestamps,
leading dashes and bullets, and keeps `Name:` labels as speakers.

Claude moves it with actions (utterances numbered from 1):

```bash
glimpse open transcript meeting.txt --title "Standup 30 Oct"
glimpse act transcript-4 goto --fraction 0.5   # halfway; marks it with a dot
glimpse act transcript-4 goto --utterance 120
glimpse act transcript-4 find kipster --match 2   # marks every match, jumps to the 2nd
glimpse act transcript-4 unmark
```

For a Notion meeting, Claude reads the transcript with the Notion connector
(`fetch` with `include_transcript`) and saves it to a file first.

### Email glimpse

One email in the transcript glimpse's style. Fixed at the top: the subject in
white (up to three lines), then the sender and date, smaller and grey. Below,
the body scrolls a whole line at a time, the bottom line white and larger;
paragraphs are separated by a blank line, stepped over when scrolling. It
opens with the first lines filling the panel.

The file is a header block, a blank line and the body:

```text
Subject: Weekly update
From: Ana Lopez <ana@example.com>
Date: 2026-12-10T12:11:24Z

Body...
```

`Glimpse.Email` reads ISO 8601 or RFC 2822 dates and rejoins hard-wrapped
plain-text lines (list items and quotes keep their own lines). Actions are
the transcript's, over paragraphs (`Glimpse.TextNav`):

```bash
glimpse open email mail.txt --title "FWSW notes"
glimpse act email-2 find "formal verification"
glimpse act email-2 goto --paragraph 12
```

Claude gets the email with the Gmail connector (`get_message`) and saves it
to a file first.

### Agent glimpse

A Claude Code session in the transcript glimpse's window: your prompts
(`YOU:`), Claude's replies (`CLAUDE:`) and its tool calls (the tool's name,
then a short summary such as `BASH: RUN TESTS` or `EDIT: WINDOW.EX`, drawn
small and dim so the conversation stands out). Thinking, tool output and
bookkeeping calls (task lists, tool loading) are left out (`Glimpse.AgentLog`). A subagent
writes its own file, `<session>/subagents/agent-<id>.jsonl`; open that to
watch it (`TASK:` is its brief, `AGENT:` its replies). In the main session it
shows as one `AGENT:` call.
It opens at the newest line and follows the session while it runs: new
lines appear at the bottom, and the text moves along with them if the newest
line was showing. Actions are the transcript's.

Prompts and replies are Markdown (`Glimpse.Markdown`): bold is brighter,
code is monospaced as written, list items, table rows and code lines get a
line each, and links are blue and underlined. Clicking a link opens it in a
glimpse just below the window (`Glimpse.Links`): YouTube links and videos in
the video glimpse, images in the image glimpse, web pages, HTML, PDF and SVG
in the web glimpse. Relative links are resolved against the session's
folder. Source files have no glimpse yet.

```bash
glimpse open agent ~/.claude/projects/<project>/<session-id>.jsonl --title "This session"
```

### Map glimpse

A place on a 3D map (Apple Maps, through MapKit): dark and muted, tilted so
buildings stand as simple blocks, with rounded corners and the place in the
house title font at the bottom. Dragging pans the map, shift-dragging turns
(sideways) and tilts (up and down) it; right-drag moves the window. Places are searched with MapKit, then OpenStreetMap's Nominatim when
MapKit has no match by that name (it knows few buildings by name).

```bash
glimpse open map "Dearing House, Sheffield" --pitch 60 --heading 30 --distance 600
glimpse open map "53.3745,-1.4778" --orbit
glimpse act map-3 fly "Sheffield Station" --distance 900
glimpse act map-3 route --from "Dearing House, Sheffield" --to "Sheffield Station" --by cycle
glimpse act map-3 route --path "53.3745,-1.4778; 53.378,-1.462"
glimpse act map-3 pin "Peace Gardens, Sheffield" --label "Lunch"
glimpse act map-3 highlight "Dearing House, Sheffield"
glimpse act map-3 orbit --speed 8      # or --stop; also view --pitch/--heading/--distance, clear
```

Routes are drawn in blue and framed; directions come from MapKit (walk,
cycle or drive). `highlight` draws the building at a place as a translucent blue
block (outline and height from OpenStreetMap). MapKit does not let street
names be hidden.

### Vim glimpse

Neovim itself, with the user's own config, in a borderless window on the
dark panel. The user clicks in it and types as in any terminal; Claude
drives it too. `:q` closes the window; closing the window discards unsaved
changes.

```bash
glimpse open vim lib/glimpse.ex --line 40 [--font-size 14]
glimpse act vim-1 keys "ggdd"            # Vim key notation: <Esc>, <CR>, <C-w>
glimpse act vim-1 cmd "set number"       # any Ex command; errors show in Neovim
glimpse act vim-1 goto --line 120
glimpse act vim-1 edit README.md
nvim --server SOCKET --remote-expr 'join(getline(1, "$"), "\n")'   # read it
```

Every action prints the window's Neovim socket. The helper runs
`nvim --embed` and draws Neovim's screen itself from its UI protocol
(MessagePack-RPC, line grids), so there is no terminal emulator in between.

### Model glimpse

A 3D part from an STL or STEP file on the frosted panel: its name in the top
left, small stats in the bottom left (size, volume, surface area, solids,
triangles). Drag to rotate, scroll or pinch to zoom; right-drag moves the
window.

```bash
glimpse open model ~/parts/bracket.step [--spin]
glimpse act model-1 view top        # iso, front, back, left, right, top, bottom
glimpse act model-1 spin [--stop]   # turntable
```

The helper reads STL itself (binary or ASCII; units taken as mm) and smooths
normals across edges under 30°. STEP is meshed first by
`priv/scripts/step_mesh.py` (OpenCASCADE via the `cadquery-ocp-novtk` wheel,
run with `uv run --python 3.12`, which fetches it on first use), which also
gives exact volume, area and solid count.

### Agenda glimpse

A day's calendar on a vertical line: the day as the title, all-day events
under it, then each event as a dot with its time on the left, its title on
the right and its location and people below. Past events fade, the current
one is lit, a pulsing dot marks now on today, declined events are struck
through and tentative or unanswered ones have a hollow dot.

```bash
glimpse open agenda ~/day.json     # format: Glimpse.Agenda
glimpse act agenda-1 focus 3       # highlight the 3rd event; 0 clears
```

Claude writes the JSON from the Google Calendar connector, so the glimpse
needs no calendar access of its own.

### Drawing glimpse

A STEP part as the views of its manufacture drawing, as the amodo-drawings
skill derives them: front, top and right in third-angle position at one
scale, plus an isometric, each labelled. No border, title block, notes or
dimensions. The lines trace themselves in on opening. Under the pointer,
dashed projection lines run to the same point in the other views (Y turns
at a 45° mitre). Click a view to fly to it, click again to fly back; scroll
or pinch zooms, drag pans.

```bash
glimpse open drawing ~/parts/bracket.step [--hidden]
glimpse act drawing-1 hidden [--off]   # dashed hidden lines
glimpse act drawing-1 focus top        # front, top, right, iso, all
```

`priv/scripts/step_views.py` projects the views with OpenCASCADE polygonal
hidden-line removal, run like the model glimpse's mesher (`Glimpse.OCCT`).

### Google Drive

The video and image glimpses take Google Drive links. Videos stream at any
size; images are downloaded first.

```bash
glimpse drive login     # once: opens the browser to approve read-only Drive access
glimpse open video "https://drive.google.com/file/d/ID/view"
glimpse drive status    # {"signed_in":true,"email":"..."}
glimpse drive logout    # revokes and deletes the stored token
```

Setup, once per machine:

1. A Google Cloud OAuth client of type **Desktop app**, consent screen
   **Internal**, Drive API enabled, scope
   `https://www.googleapis.com/auth/drive.readonly`.
2. Its id and secret in `.env` at the repo root (git-ignored):
   `GOOGLE_CLIENT_ID=...` and `GOOGLE_CLIENT_SECRET=...`. The CLI and the
   LaunchAgent find it through `GLIMPSE_ENV_FILE`.
3. `scripts/install-service.sh`, then `glimpse drive login`.

The refresh token is kept in the login Keychain (service `com.amodo.glimpse`).
The daemon turns it into access tokens and runs a loopback proxy
(`127.0.0.1`, a random port and a secret path) that adds the token to each
request, so helpers stream Drive files like any URL and never see a token.
Files whose owner turned off downloads can't be shown.

### Fonts

Titles and subtitles in glimpses use **Draft Extended**
(`priv/fonts/DraftExtended-Regular.otf`), a font traced from Nebiolo's 1952
Microgramma Extended specimen in the Fonts project. It has capitals, figures and
basic punctuation only, so Swift code gets it through `GlimpseFonts.title(size:)`
and upper-cases text with `GlimpseFonts.titleText(_:)`. Re-copy the `.otf` from
the Fonts project when it changes.

## Install (daemon, CLI and skill)

The daemon always runs in the background, so commands answer in about 0.2 s.

```bash
scripts/install-service.sh
```

This builds everything, then installs:

- the daemon as a launchd LaunchAgent, `com.amodo.glimpse` (starts at
  login, restarted if it dies; log in `~/.glimpse/daemon.log`),
- the CLI as `~/.local/bin/glimpse` (a link to `bin/glimpse`),
- the Claude skill as `~/.claude/skills/glimpse`.

Re-run it after pulling changes. `scripts/uninstall-service.sh` removes all
three.

## Development setup

### Tools

| Tool    | Version        | Pinned in        |
| ------- | -------------- | ---------------- |
| Erlang  | 28.5.0.9       | `.tool-versions` |
| Elixir  | 1.20.5-otp-28  | `.tool-versions` |
| OpenSSL | 3.5.x (for Erlang's `crypto`/`ssl`) | build flag below |
| Swift   | 6.x (`swiftc`, Xcode Command Line Tools) | — |

Install the Command Line Tools with `xcode-select --install` if `swiftc` is
missing. Erlang and Elixir are managed with [asdf](https://asdf-vm.com). Make
sure its shims are on your `PATH` (for example in `~/.zshrc`):

```sh
export PATH="$HOME/.asdf/shims:$PATH"
```

Erlang needs OpenSSL headers to build `crypto`, and Elixir's `mix` won't run
without `crypto`. Build OpenSSL from source first:

```sh
# from an unpacked openssl-3.5.x source tarball (check its .sha256)
./Configure darwin64-arm64-cc no-shared no-tests no-docs \
  --prefix="$HOME/.local/openssl-3.5" --openssldir="$HOME/.local/openssl-3.5/ssl"
make -j"$(sysctl -n hw.ncpu)" && make install_sw
```

Then install Erlang and Elixir (wx is not needed: windows are drawn in Swift):

```sh
asdf plugin add erlang && asdf plugin add elixir
export KERL_CONFIGURE_OPTIONS="--with-ssl=$HOME/.local/openssl-3.5 --disable-dynamic-ssl-lib --without-javac --without-wx --without-odbc"
asdf install            # reads .tool-versions
mix local.hex --force && mix local.rebar --force
```

### Build, test, check

```sh
mix deps.get
mix compile            # Elixir, plus the Swift helpers into priv/native/bin
mix test               # unit and integration tests; draws no windows
mix test --only gui    # drives the real Swift helper: opens windows briefly
mix check              # format check, warnings-as-errors compile, Credo, Dialyzer, tests
```

Tests use a fake helper (`test/support/bin/fake-glimpse`), so they run without
a screen. To try the daemon without installing it, run it on another socket:

```sh
export GLIMPSE_SOCKET=/tmp/cd-dev.sock
mix run --no-halt &                      # the daemon
MIX_ENV=prod mix escript.build           # the CLI, into _build/escript
bin/glimpse open image some.png
```

The first `mix dialyzer` run builds the PLT in `priv/plts/` (git-ignored) and
takes a few minutes.

### Pre-commit hook

Enable it once per clone:

```sh
git config core.hooksPath .githooks
```

It refuses a commit that fails `mix format --check-formatted`, a
warnings-as-errors compile (which also builds the Swift helpers) or
`mix credo --strict`.

### Conventions

The Amodo software guidelines apply, with Elixir naming in place of camelCase
(snake_case functions and variables, CamelCase modules); see the design log.
Swift follows Swift's own conventions (camelCase). Units go in names:
`timeout_ms`. Every public Elixir function gets an `@spec`.

## Architecture

```mermaid
flowchart LR
    Claude["Claude<br/>(skill/glimpse)"] -->|runs| CLI["bin/glimpse<br/>Glimpse.CLI (escript)"]
    CLI -->|"JSON lines<br/>~/.glimpse/daemon.sock"| Server

    subgraph Daemon["Daemon: OTP release under launchd"]
        Server["SocketServer<br/>+ Protocol"] --> Windows["Windows<br/>(open/list/close)"]
        Windows -->|validate| Kinds["Kinds registry<br/>Glimpse behaviour<br/>Kinds.Image"]
        Windows -->|start_child| Sup["WindowSupervisor"]
        Sup --> W1["Window<br/>(one per window)"]
        Registry["WindowRegistry<br/>id → info"] -.- W1
        W1 -->|"send event"| Inbox["Inbox<br/>sent text, until read"]
        Server -->|"inbox, inbox_ack"| Inbox
        Proxy["DriveProxy<br/>127.0.0.1 + secret"] --> Token["Google.Token<br/>access tokens"]
    end

    Proxy -->|"HTTPS, range requests"| Drive[("Google Drive API")]
    Token -.->|"refresh token"| Keychain[("login Keychain")]
    CLI -->|"drive login<br/>(browser, PKCE)"| Keychain

    CLI -->|"kinds, find<br/>(no daemon)"| Catalog["Catalog<br/>name, description, tags"]
    Catalog -->|reads| Kinds

    W1 <-->|"port: JSON lines<br/>stdin / stdout"| Helper["image-glimpse, web-glimpse, video-glimpse<br/>(Swift: GlimpseHost + ImageGlimpse / WebGlimpse / VideoGlimpse)"]
    Helper -->|"Drive videos"| Proxy
    User((User)) -->|"right-click Close, drag,<br/>select + Send to Claude"| Helper
```

Lifecycle: `open` validates the parameters in Elixir, starts a `Window`
process, which starts the helper and waits for its `ready` event (with the
actual frame). If the user closes the window, the helper exits and the
`Window` process ends with it. If the daemon dies, each helper sees end of
stdin and closes, so no window outlives its daemon. The helper protocol is
documented in [lib/glimpse.ex](lib/glimpse.ex).

| Path | Purpose |
| ---- | ------- |
| `lib/glimpse/cli.ex` | `glimpse` command: parses arguments, prints JSON |
| `lib/glimpse/client.ex` | Sends one request to the daemon |
| `lib/glimpse/inbox.ex` | Text the user sent to Claude from windows, kept until read |
| `lib/glimpse/socket_server.ex` | Daemon side of the Unix socket |
| `lib/glimpse/protocol.ex` | Request/response format and dispatch |
| `lib/glimpse/windows.ex` | Window manager API: open, list, act, close |
| `lib/glimpse/window.ex` | One window: owns the helper's port, runs its glimpse's actions |
| `lib/glimpse/window_options.ex` | Options every glimpse shares: position, size, on top, title |
| `lib/glimpse.ex` | Behaviour each glimpse implements; helper protocol |
| `lib/glimpse/kinds.ex` | Registry: finds every `Glimpse` module, checks its metadata |
| `lib/glimpse/kinds/image.ex` | Image glimpse: metadata, validates the path |
| `lib/glimpse/kinds/web.ex` | Web glimpse: metadata, validates the URL and CSS |
| `lib/glimpse/kinds/video.ex` | Video glimpse: metadata, classifies the source, audio options |
| `lib/glimpse/kinds/transcript.ex` | Transcript glimpse: reads the file; goto, find and unmark actions |
| `lib/glimpse/transcript.ex` | Transcript text to utterances: timestamps, dashes, speakers |
| `lib/glimpse/kinds/agent.ex` | Agent glimpse: reads and follows a session file; transcript actions |
| `lib/glimpse/agent_log.ex` | Claude Code session lines to utterances: prompts, replies, tool calls |
| `lib/glimpse/kinds/vim.ex` | Vim glimpse: file, line, Neovim and its socket; keys, cmd, goto, edit |
| `lib/glimpse/kinds/map.ex` | Map glimpse: place or coordinates, camera; fly, view, orbit, pin, route, highlight, clear |
| `lib/glimpse/markdown.ex` | Markdown to styled runs (bold, code, links), one line per block |
| `lib/glimpse/links.ex` | Which glimpse opens a clicked link, and opening it |
| `lib/glimpse/kinds/email.ex` | Email glimpse: reads the file; goto, find and unmark actions |
| `lib/glimpse/email.ex` | Email text to subject, sender, date and paragraphs |
| `lib/glimpse/text_nav.ex` | goto, find and unmark over a list of texts, shared by text glimpses |
| `lib/glimpse/catalog.ex` | `kinds` and `find`: metadata and word search |
| `lib/glimpse/paths.ex` | Socket, helper, tool (ffmpeg, yt-dlp), `.env` and Drive cache locations |
| `lib/glimpse/google/login.ex` | `glimpse drive login`: browser sign-in, loopback redirect, PKCE |
| `lib/glimpse/google/oauth.ex` | Google OAuth: client from `.env`, sign-in URL, code and refresh grants |
| `lib/glimpse/google/token.ex` | Access tokens from the stored refresh token, cached in the daemon |
| `lib/glimpse/google/drive.ex` | Drive API: links to ids, metadata, image downloads |
| `lib/glimpse/google/drive_proxy.ex` | Loopback proxy that streams Drive files to helpers |
| `lib/glimpse/secrets.ex`, `secrets/keychain.ex` | Secret store; the login Keychain via `security` |
| `lib/glimpse/env_file.ex` | Reads `.env` keys without exposing values |
| `lib/glimpse/http.ex` | HTTPS through `:httpc` with verified TLS |
| `lib/mix/tasks/compile.swift.ex` | Mix compiler for the Swift helpers |
| `native/Shared/GlimpseHost.swift` | Window shell shared by every helper |
| `native/Shared/GlimpseFonts.swift` | House fonts: loads the title font for every helper |
| `native/Shared/GlimpseLoadingOverlay.swift` | Blinking LOADING overlay, or a steady message |
| `native/ImageGlimpse/main.swift` | Image helper |
| `native/WebGlimpse/main.swift` | Web helper: WKWebView, injects the CSS, waits for the load |
| `native/VideoGlimpse/main.swift` | Video helper: picks the player for the source |
| `native/VideoGlimpse/VideoStage.swift` | Video window view: player, overlay, audio modes |
| `native/VideoGlimpse/AVVideo.swift` | Files, URLs and YouTube (via yt-dlp) through AVPlayer |
| `native/VideoGlimpse/RtspVideo.swift` | RTSP through ffmpeg as JPEG frames |
| `native/Shared/GlimpsePanel.swift` | Dark frosted, rounded panel for text glimpses |
| `native/Shared/GlimpseStepText.swift` | Text read upwards: wrapping, line-step scrolling, fade, jumps and dots |
| `native/TranscriptGlimpse/main.swift` | Transcript helper (also for agent sessions: starts at the end, appends) |
| `native/MapGlimpse/MapStage.swift` | Map helper: MapKit map, camera, orbit, pins, routes, outlines |
| `native/MapGlimpse/MapParts.swift` | Map helper: caption, pin view, OpenStreetMap search and building outlines |
| `native/VimGlimpse/Nvim.swift` | Vim helper: `nvim --embed` and its MessagePack-RPC channel |
| `native/VimGlimpse/MsgPack.swift` | Vim helper: MessagePack encoding and stream decoding |
| `native/VimGlimpse/VimScreen.swift` | Vim helper: Neovim's screen from `redraw` events (grid, highlights, cursor) |
| `native/VimGlimpse/VimView.swift` | Vim helper: draws the screen; keys, clicks and scrolling to Neovim |
| `lib/glimpse/occt.ex` | Finds uv and an OpenCASCADE script in `priv/scripts` for a helper to run |
| `native/Shared/GlimpseOCCT.swift` | Runs that script with uv; its output or its error |
| `lib/glimpse/agenda.ex` | Parses a day's events from JSON: validated, all-day first, then by start |
| `lib/glimpse/kinds/agenda.ex` | Agenda glimpse: reads the JSON file; focus an event |
| `native/AgendaGlimpse/DayView.swift` | Agenda helper: the timeline, past and current events, the now mark |
| `native/AgendaGlimpse/main.swift` | Agenda helper: sizes the window to the day, scrolls when it is longer |
| `lib/glimpse/kinds/drawing.ex` | Drawing glimpse: STEP path, hidden lines |
| `priv/scripts/step_views.py` | Hidden-line projection of front, top, right and isometric views |
| `native/DrawingGlimpse/DrawingView.swift` | Drawing helper: third-angle layout, labels, zoom and pan |
| `native/DrawingGlimpse/main.swift` | Drawing helper: projects behind the loading overlay, then shows the views |
| `lib/glimpse/kinds/model.ex` | Model glimpse: STL or STEP path, uv and the meshing script; view, spin |
| `priv/scripts/step_mesh.py` | Meshes STEP into STL with OpenCASCADE; prints solids, volume, area |
| `native/ModelGlimpse/STL.swift` | Model helper: reads STL; size, volume, area; smoothed normals |
| `native/ModelGlimpse/ModelView.swift` | Model helper: SceneKit view, camera views, turntable, name and stats |
| `native/ModelGlimpse/main.swift` | Model helper: meshes STEP behind the loading overlay, then shows it |
| `native/EmailGlimpse/EmailView.swift` | Email helper: fixed header above the step text |
| `priv/fonts/` | Font files the helpers load |
| `bin/glimpse` | CLI wrapper: runs the escript with the pinned Erlang |
| `skill/glimpse/SKILL.md` | The skill that tells Claude how to use the tools |
| `scripts/` | Install and uninstall the LaunchAgent, CLI link and skill |
| `test/support/` | Fake glimpse and helper for tests |

## Adding a glimpse

The image glimpse is the template. For a new glimpse, say `text`:

1. **Elixir:** `lib/glimpse/kinds/text.ex` implementing `Glimpse`:
   `name/0`, `description/0` and `tags/0` (how Claude finds it: say what it
   shows and when to use it, and tag it with the words Claude would search
   for), plus `helper/0`, `cli_args/0`, `cli_switches/0` and `validate/1`.
   Nothing to register: `Glimpse.Kinds` finds it, and its tests check the
   metadata. Write its tests first, like `test/glimpse/kinds/image_test.exs`.
   For actions on an open window, also `actions/0` and `act/3`: `act/3`
   checks an action against the window's content in the daemon and returns
   the helper command and the result.
2. **Swift:** `native/TextGlimpse/main.swift` that calls
   `GlimpseHost.run(TextContent.self) { content in ... }` and returns the view
   and its natural size. The host provides the window, drag, right-click Close
   and the protocol. A glimpse with actions also sets `onCommand` to receive
   their commands.
3. **Build:** add `{"text-glimpse", "native/TextGlimpse"}` to `:swift_helpers`
   in `mix.exs`.
4. **Docs:** a row in the table above. The skill needs no change: Claude
   finds the glimpse with `glimpse find`.
5. **Install:** re-run `scripts/install-service.sh`.
6. **Ship:** its own branch and pull request against `main`.
