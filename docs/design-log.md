# Design log

Hard decisions for Glimpse (formerly ClaudeDisplay), newest first. Kept in the repo because no
design log for this project was found in Notion (project code PDEV); move these
entries there if one is created, and link it from the README.

## 2026-12-21: Agenda glimpse reads a JSON day written by Claude, not the calendar API

> **User prompt**
> Can you get my google calendar? Make a day overview glimpse, as a vertical line with events each with title and time, and in subtitle participants/location.

**Context:** The events come from Google Calendar; the glimpse needs them in a form the helper can draw.
**Options considered:**
- Claude fetches through its Google Calendar connector and writes a small JSON file (no new credentials; works with any calendar source) vs. the daemon calling the Calendar API itself (reuses the Drive OAuth client, but adds a scope, sign-in and token handling).
- Layout: events evenly spaced (legible, 15-minute standups don't collapse) vs. spaced by time (shows gaps, but short meetings crowd).
**Decision:** JSON file parsed by `Glimpse.Agenda`; evenly spaced rows, with time conveyed by the times, the fade of past events, the lit current event and a pulsing now dot.
**Why:** Keeps secrets out of the glimpse and the kind source-agnostic. Decided by Claude.
**Revisit if:** the agenda should refresh by itself during the day (then follow the file, or fetch in the daemon).

## 2026-12-21: Drawing glimpse draws HLR views natively, sharing the OCCT runner

> **User prompt**
> Using the knowledge from /amodo-drawings:amodo-drawings , create a glimpse with the same views, but no border or text fields (text of the drawing /views itself are exempt)

**Context:** The amodo-drawings skill derives a drawing's views from the solid with OCCT hidden-line removal and lays them out in third angle on an Amodo sheet.
**Options considered:**
- Run the skill's `drawing` CLI and show its SVG (needs build123d and the plugin's install path; brings the sheet we must strip) vs. our own script with the same projection (`HLRBRep_PolyAlgo`, same camera frames, visible plus tangent edges) and native drawing.
- Views: the skill's fixed set (front, top, right, isometric) vs. also sections (part-specific; need a chosen plane).
**Decision:** `priv/scripts/step_views.py` prints polylines per view; the Swift helper places them in third angle at one scale and labels each, on the frosted panel, with zoom and pan. Sections left out. The uv runner is shared by model and drawing (`Glimpse.OCCT`, `GlimpseOCCT.swift`).
**Why:** No dependency on the plugin's location or build123d; lines stay crisp at any zoom. Decided by Claude.
**Revisit if:** sections or dimensions are wanted on the glimpse.

## 2026-12-21: Model glimpse in SceneKit; STEP meshed by OpenCASCADE through uv

> **User prompt**
> Create a glimpse for STEP/STL 3D files, that supports rotation, zoom, and has the name, and in the lower right or left corner small stats

**Context:** STL is a mesh macOS can draw; STEP is a solid (B-rep) that must be triangulated first, and nothing in macOS reads it.
**Options considered:**
- STEP: OpenCASCADE in Python (`cadquery-ocp-novtk` wheel, run by `uv`, already in the user's cache) vs. linking KiCad's bundled OCCT dylibs from Swift (no Swift API, fragile paths) vs. FreeCAD or gmsh (not installed).
- Rendering: SceneKit (built-in orbit camera, scroll and pinch zoom, not deprecated in this SDK) vs. RealityKit (newer, but camera controls need SwiftUI and are thinner on macOS).
**Decision:** SceneKit with its turntable camera controller; STL parsed in Swift (stats from the mesh, normals smoothed under 30°); STEP meshed by `priv/scripts/step_mesh.py` (deflection 0.05 % of the part's size) behind the loading overlay, with exact volume, area and solids from OCCT. Z is up, as in CAD.
**Why:** No new build dependency for the helper; STEP costs about half a second once the wheel is cached. Decided by Claude.
**Revisit if:** STEP colours or assembly structure are wanted (read them through XCAF), or SceneKit is deprecated.

## 2026-12-14: Vim glimpse draws Neovim's UI protocol itself

> **User prompt**
> Can we have a vim glimpse for text? (literally nvim in a borderless console that Claude can also control.

**Context:** Neovim in a glimpse window, with the user's config, that both the user and Claude can drive.
**Options considered:**
- A terminal emulator view (SwiftTerm) running `nvim` in a pty: exact terminal rendering, but a large third-party dependency the swiftc-only helper build can't take as a package, and Claude would control it through keystrokes only.
- `nvim --embed` with our own renderer of its UI protocol (as Neovim GUIs do): a small MessagePack codec and grid renderer, house look (frosted panel shows through the default background), API control of the same instance.
**Decision:** `nvim --embed --listen SOCKET`, drawn by the helper from `ext_linegrid` redraw events. Actions go to the helper (`nvim_input`, `nvim_command`); every result carries the socket, so Claude reads state with `nvim --server SOCKET --remote-expr`, keeping `act` free of I/O. Non-ASCII cells are drawn one by one so fallback-font glyphs keep the grid aligned. Left-drag goes to Neovim (mouse), right-drag moves the window.
**Why:** No dependency, the house look, and full API control. Decided by Claude.
**Revisit if:** Terminal features beyond Neovim are wanted (a shell glimpse), or rendering speed suffers on big screens.

## 2026-12-10: Map glimpse on MapKit; right-drag moves windows

> **User prompt**
> Yes, you can use MapKit. Give it the same vibe we use for other glimpses.
> (in the agent window) allow claude to create routes on it ... and to show buildings in the map ... you can use dearing house as an example
> I like the map, it's great. Can we hide street names?
> Allow me to move the map rather than the window. I can move the window by pressing the right click while dragging
> make it highlight the building rather than the perimeter ... Also allow me to rotate the map ... maybe shift+drag?

**Context:** A map glimpse with 3D building shapes that Claude can drive: fly, pin, route, outline buildings.
**Options considered:**
- MapKit (native helper): Apple's map and 3D buildings, no key, MapKit directions; little control over styling (street names cannot be hidden).
- MapLibre in the web glimpse with OpenStreetMap tiles: full styling, but a style, tile source and JavaScript to maintain.
**Decision:** MapKit, chosen by the user. Standard map, flat elevation (buildings as blocks), muted emphasis, no points of interest, dark appearance; rounded corners and a title-font caption. Place names: MapKit search, then OpenStreetMap's Nominatim when MapKit's best match has another name (it knew "Dearing House" only as Dearing Close, Lyndhurst). Highlighted buildings: outline and height from Nominatim's reverse search (Overpass servers timed out), drawn over the map as a translucent blue block projected from the camera, since MapKit cannot recolour its own buildings. Left-drag pans the map, shift-drag turns and tilts it; right-drag moves any glimpse window, a right-click without dragging still opens the menu.
**Why:** The user's choice of MapKit; Nominatim fills its gaps for named buildings without a key. Right-drag frees left-drag for content that needs it.
**Revisit if:** Street names must go, or a custom style is wanted: switch to MapLibre.

## 2026-12-10: Markdown in agent windows; clicked links open in a glimpse

> **User prompt**
> Parse markdown for agent transcripts (links, etc). Make links open in a glimpse.

**Context:** Claude's replies are Markdown; the agent window showed the raw text with marks stripped, and links could not be followed.
**Options considered:**
- Parse Markdown in the Swift helper: one place, but untested and Swift-only.
- Parse in Elixir into styled runs (`Glimpse.Markdown`) and draw the runs in the shared view: testable, and any text glimpse can send runs.
- For source-file links: a generated HTML page with line numbers in the web glimpse (built, then dropped at the user's request: a source glimpse will come later).
**Decision:** Elixir parses into runs (`text`, `style` bold/code/link, `url`); utterances carry `"runs"` when there is markup. `GlimpseStepTextView` wraps and draws runs (bold brighter, code monospaced in its own case, links blue and underlined) and emits `{"event": "open", "url"}` on a click. The daemon picks the glimpse (`Glimpse.Links`: video, image or web) and opens it 40 points below and right of the window. Relative links resolve against the session's `cwd`.
**Why:** Same pattern as the rest of the daemon: decisions in Elixir, drawing in Swift. Decided by Claude; source files left out by the user.
**Revisit if:** A source glimpse exists (route code files to it), or links need opening in the browser instead.

## 2026-12-10: Agent tool calls drawn quietly; earlier lines lighter

> **User prompt** (typed in the agent window)
> Also in the agent glimpse, the bash lines are slightly polluting. Can we make them less so?
> Make the grey text more readable, whiter, slightly bigger

**Context:** In an agent window, tool calls (`BASH: ...`) outnumber the conversation and drown it; earlier lines were hard to read.
**Options considered:**
- Drop tool calls: cleanest, but the user loses what Claude is doing.
- Collapse runs of tool calls into one line: compact, but a followed session would keep rewriting its last line.
- Mark them and draw them small and dim: keeps them, out of the way.
**Decision:** `Glimpse.AgentLog` marks tool utterances `"tool": true` and drops bookkeeping calls (task lists, tool loading, task stops); the step-text view draws such "quiet" items at 62 % size and 55 % brightness. Earlier lines go from 80 % size and 0.58-0.22 white to 88 % and 0.82-0.48, in every step-text glimpse.
**Why:** The conversation reads first; tool calls stay visible. Decided by Claude, from the user's requests.
**Revisit if:** Tool lines still crowd the window: then collapse runs of them.

## 2026-12-10: Agent glimpses get an input line; typed messages go through the inbox

> **User prompt**
> Allow to send messages through those glimpses. The last line is now a cursor

**Context:** The user wants to talk to Claude from the text glimpses (transcript, email, agent), with the bottom line as a text cursor.
**Options considered:**
- A native text field (`NSTextField`) at the bottom: full editing for free, but its look and font fight the drawn panel.
- Drawing the input line in `GlimpseStepTextView` and handling keys there: matches the panel, simple editing only (type, delete, paste, Return, Esc).
**Decision:** Drawn input line with a blinking cursor, in agent windows only (the user had it removed from email: there is nothing to talk to there; the view takes `input:`); clicking it activates the helper and takes the keyboard. Return sends a `message` event, with the current selection as context; the daemon posts it to the inbox with `"type": "message"` (selections now carry `"type": "selection"`). Agent windows echo the message as a `You` line, since the session records it only as tool output.
**Why:** Same route to Claude as selections, so the background `glimpse inbox --wait` covers both. Decided by Claude.
**Revisit if:** Longer messages need editing (cursor movement, multiple lines): then switch to a text field styled like the panel.

## 2026-12-10: The agent glimpse follows Claude Code session files through a follow callback

> **User prompt**
> New glimpse: agent transcript glimpse

**Context:** Show a Claude Code session the way the transcript glimpse shows a meeting, including while it is still running. "Agent transcript" was taken to mean Claude Code sessions (`~/.claude/projects/*/*.jsonl`); the user can redirect.
**Options considered:**
- Re-open the window to refresh: loses the reading position.
- Watch the file in the helper (Swift): parsing would be duplicated in Swift and untestable from Elixir.
- A generic `follow/1` callback that the window calls every second: the glimpse reads what was appended and returns commands for the helper, and actions see the updated content.
**Decision:** `follow/1`. `Glimpse.AgentLog` reads complete lines from a byte offset, keeping prompts, replies and tool calls (tool name plus a one-field summary) and dropping thinking, tool output and tagged blocks. Subagents write their own files (all "sidechain" lines); those open too, with the brief as `Task` and replies as `Agent`. The agent kind reuses the transcript helper, which gained `start: "end"` and an `append` command; it moves along with new lines only if the newest line was showing.
**Why:** Reuses the transcript view and actions; following is available to any future glimpse. Decided by Claude.
**Revisit if:** Subagents should appear inside the main session's window, tool output should show, or sessions get too large to read in one go at open (this session: 42 MB opened in about 0.4 s).

## 2026-12-10: Text the user sends to Claude waits in a daemon inbox

> **User prompt**
> One more capability: analysis. From these emails, I can select something to send back to claude.

**Context:** The user selects text in a glimpse and wants Claude to get it. Glimpses run in their own processes; Claude only acts when a turn runs.
**Options considered:**
- Copy to the clipboard and let the user paste: no daemon work, but the user does the sending.
- A Claude Code hook that adds pending selections to the next prompt: needs the user's settings changed, and Claude only sees it when the user types.
- A daemon inbox, read by `glimpse inbox --wait` running in the background: Claude is woken the moment the user sends.
**Decision:** The inbox. Helpers send a `send` event; `Window` posts it to `Glimpse.Inbox` with the window's id, kind and title. Reading is at least once: `pending` then `ack`, so a waiting CLI killed mid-wait loses nothing. Selection is by whole lines (drag; double-click for an item), drawn in the shared `GlimpseStepTextView`, so transcripts get it too; sending is in the right-click menu. A drag on text selects; elsewhere it still moves the window (`GlimpseMouseTarget`).
**Why:** Matches "send back to Claude" without extra steps for the user. Decided by Claude.
**Revisit if:** Word-level selection is wanted, or several Claude sessions wait at once (each gets every entry).

## 2026-12-10: The email glimpse reuses the transcript's view and actions

> **User prompt**
> Do an email glimpse, with a similar design to the transcript. Keep title, sender & date at the top

**Context:** A second text glimpse with the transcript's look, plus a fixed header.
**Options considered:**
- Copy the transcript helper and actions: fast, two copies to keep in step.
- Generalise the transcript glimpse with an email mode: one kind doing two jobs, muddled arguments.
- Extract the shared parts: `Glimpse.TextNav` (goto, find, unmark over a list of texts) and, in Swift, `GlimpsePanel` (frosted panel) and `GlimpseStepTextView` (line-step text); each glimpse keeps only its parsing and layout.
**Decision:** Extract. The email file is a header block (Subject, From, Date) and the body, written by Claude from the Gmail connector. Hard-wrapped plain-text lines are rejoined when they run near the body's longest line and don't end a sentence. Paragraphs get a blank line between them, never current when scrolling. The email opens with its first lines filling the panel, not the first line alone at the bottom: an email is read from the top. Helper commands now say `item`/`items` for both glimpses.
**Why:** Composition and reuse, per the design principles. Decided by Claude.
**Revisit if:** Rich (HTML) mail matters, or threads should show as one glimpse.

## 2026-12-10: The transcript glimpse reads a text file and scrolls by whole lines

> **User prompt**
> Instead, let's build one for a past transcript. Width of around 10 words, height of around 10-20 lines, slightly translucent, scrolling does not scroll like regular scroll, rather in fixed steps that are equal to the line height so it looks like the text itself is scrolling. The last line is white text, larger. The previous lines are gray/dark grey, slighly smaller.

**Context:** The user wants Notion meeting transcripts shown teleprompter-style. Live reading was checked first and is unproven: Notion's API doesn't say whether transcripts can be read while recording, so this is for past meetings.
**Options considered:**
- Fetch from Notion in the daemon: needs a Notion integration token; transcripts come only through the connector today.
- Reuse the web glimpse with HTML and CSS: smooth scrolling and font fallback fight the line-step look.
- A text-file glimpse with its own helper: Claude fetches through the connector and saves a file; any transcript source works.
**Decision:** `transcript PATH`, parsed in Elixir (`Glimpse.Transcript`), drawn by a custom view: lines wrapped in the larger font so any line fits when it becomes current; the bottom line current, earlier lines fading to dark grey; trackpad travel turned into whole-line steps. Dark blur behind the text (an `NSVisualEffectView` with a tint) for "slightly translucent": a plain translucent fill let the desktop's text compete. Opens at the first utterance. Actions: `goto` (utterance or fraction), `find` (marks all matches), `unmark`; a jump makes the utterance's first line current and marks it with a dot in the left margin.
**Why:** Keeps the helper simple and testable, and the look the user described. Decided by Claude; the user approved the look.
**Revisit if:** Notion's API serves transcripts during recording (then a live mode), or keyboard scrolling is wanted (windows don't take focus on click today).

## 2026-12-10: Claude acts on open windows through glimpse actions, checked in the daemon

> **User prompt**
> Make sure you can jump to a specific part, search for a specific word (not me, Claude). So if I tell you, jump halfway through, you can still affect the glimpse and mark the line with a small dot on the left or right for instance
> generic act should be the first pr I think

**Context:** Windows could only be opened and closed. The transcript glimpse needs Claude to move an open window (jump, search, mark), and other glimpses will want similar controls.
**Options considered:**
- A transcript-only command: quick, but every glimpse would add its own.
- Forward raw JSON to the helper (`glimpse send ID JSON`): generic, but no validation, no result for Claude, and searches would run in Swift.
- Optional `actions/0` and `act/3` on the `Glimpse` behaviour: the daemon checks each action against the window's content, sends the helper a command, and answers with a result at once.
**Decision:** The behaviour callbacks, `glimpse act ID ACTION`, protocol op `act`, and `onCommand` in `GlimpseHost`. The CLI reads an action's arguments from the kind in the window id. `kinds` lists actions.
**Why:** One mechanism for all glimpses; Claude gets errors and results (such as search matches) without a round trip to the helper; logic stays in tested Elixir. The user asked for it as its own PR, first. Design decided by Claude.
**Revisit if:** an action needs state only the helper knows (such as where the user has scrolled); then helpers need to answer commands.

## 2026-12-10: Google Drive files stream through a daemon proxy with Glimpse's own sign-in

> **User prompt**
> build the Google Drive API integration. In the .env I have provided GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET. Do not handle these directly.

**Context:** Claude's Drive connector refuses files over 10 MB and can't stream, so long Drive videos can't play. The user set up a Google OAuth client and wants Glimpse to use the Drive API.
**Options considered:**
- Hand helpers a signed URL or the access token: tokens expire after an hour, mid-video, and would leave the daemon.
- Download whole files, then play: slow start, disk use, same 1-hour problem for big files.
- A loopback proxy in the daemon that adds a fresh token to each range request: helpers play it like any URL, no Swift changes, tokens stay in the daemon.
**Decision:** The proxy (127.0.0.1, random port, a secret path per start), relaying with back-pressure. OAuth Desktop client with PKCE and a loopback redirect, scope `drive.readonly`. Refresh token in the login Keychain, written through `security -i` on stdin so it never appears in argv. Client id and secret read at runtime from `.env` (`GLIMPSE_ENV_FILE`); never copied or logged. Images are still downloaded whole, then shown. The connector stays in the skill as the fallback when not signed in.
**Why:** The proxy is the only option that plays any size, starts at once and survives token expiry. Decided by Claude; the user chose the Drive API route.
**Revisit if:** another user on the same Mac needs isolation from the proxy, or Drive adds native streaming URLs.

## 2026-12-10: Google Drive images and videos go through Claude's connector

Superseded by the entry above for signed-in use; kept as the fallback.

> **User prompt**
> Add support for Google drive videos/images using your connector

**Context:** The user wants Drive images and videos shown in glimpses. Drive files need the user's sign-in; only Claude holds that, through its Google Drive connector.
**Options considered:**
- A `drive` source in the daemon: needs its own Google OAuth app and stored tokens; not the connector.
- Opening the Drive `viewUrl` in the web glimpse: WKWebView has no Google session, so it shows a sign-in page.
- Claude downloads with the connector, then opens the local file: no new code. Tested: `download_file_content` saves images and videos to a local file and gives its path; files over 10 MB are refused (a 39 MB video was).
**Decision:** Skill instructions only: search, check size, download, open with the image or video glimpse. Over 10 MB, Claude says so and gives the Drive link.
**Why:** The user asked for the connector; it already handles sign-in. Decided by Claude.
**Revisit if:** the connector raises its limit or can stream, or long Drive videos are needed (then a daemon-side Drive source with its own credentials).

## 2026-12-08: YouTube plays from its HLS playlist, at up to 720p

> **User prompt**
> Can you work on that load delay?

> **User prompt**
> Clearly 1080p is overkill unless told otherwise.

**Context:** YouTube videos took 40 s to over 2 min to start. AVFoundation reads a whole fragmented MP4 (YouTube's separate video and audio files) before playing, and YouTube throttles open-ended range requests (`bytes=0-`, as AVFoundation sends) to about 50 KB/s, against about 4 MB/s for bounded ranges.
**Options considered:**
- Lower resolution only: smaller files, but a 480p file still took 74 s.
- A resource loader fetching bounded 4 MB ranges: started in about 10 s, but still read the whole file first, and playback of the joined composition stalled.
- YouTube's HLS playlist (yt-dlp `manifest_url`): AVPlayer streams small segments and switches quality itself; started in under 4 s. Not every video may have one.
**Decision:** Play the HLS playlist, capped with `preferredMaximumResolution` at `--max-height` (default 720, 144 to 2160). Without a playlist, fall back to the joined files as before.
**Why:** Fastest start, least code. Default height from the user; the rest by Claude.
**Revisit if:** yt-dlp stops returning HLS playlists for ordinary videos.

## 2026-12-08: Video glimpse: AVPlayer, yt-dlp for YouTube, ffmpeg for RTSP

> **User prompt**
> New glimpse: video, with different sources: youtube/local file/rtsp. While it loads, display a blinking overlay, no spinning thing.

> **User prompt**
> Audio can be set between always on/ only on hover. By default not at max.

> **User prompt**
> Try using ytdlp

**Context:** One glimpse must play local files, YouTube and RTSP cameras, with a loading state and audio control.
**Options considered:**
- YouTube: the IFrame player in a WKWebView (no dependency, but YouTube refused playback with errors 150/152 for every origin tried); yt-dlp resolving stream URLs for AVPlayer (needs yt-dlp; breaks when YouTube changes until yt-dlp updates). Chose yt-dlp, H.264 up to 1080p; separate video and audio streams are joined in an AVMutableComposition.
- RTSP: AVFoundation can't; VLCKit (large framework); ffmpeg re-encoding to MJPEG on stdout, decoded frame by frame (simple, no sound, some CPU). Chose ffmpeg over TCP.
- Loading indicator: spinner (rejected by the user); blinking LOADING in Draft Extended, discrete on/off at 1 Hz. A failure leaves a steady message.
- When to show the window: files and URLs are checked first, so a bad one is an error Claude sees; YouTube and RTSP take longer than the daemon's 5 s ready timeout, so they connect behind the overlay.
- Audio: `--audio hover` (default), `always`, `off`; `--volume` 0–1, default 0.5.
**Decision:** `glimpse open video SOURCE [--audio MODE] [--volume V] [--loop]`. Elixir classifies the source and passes the yt-dlp/ffmpeg path, found by `Glimpse.Paths.executable/1` (config, `PATH`, `~/.local/bin`, `/usr/local/bin`), since the LaunchAgent's `PATH` is minimal. The overlay is shared Swift (`GlimpseLoadingOverlay`) for future glimpses.
**Why:** Sources, overlay style and audio modes from the user; yt-dlp chosen by the user after the embed failed; the rest by Claude.
**Revisit if:** RTSP sound is needed, CPU use of MJPEG matters, or yt-dlp stops resolving playable H.264.

## 2026-12-08: Web glimpse: WKWebView with injected CSS, loaded before showing

> **User prompt**
> Create a web glimpse, with custom CSS

> **User prompt**
> So a glimpse to display stylised web sites

**Context:** Claude needs to show web pages and HTML reports, restyled to the user's taste.
**Options considered:**
- CSS input: a file only (Claude must write one); inline text only (awkward for long sheets); both, `--style` after `--css`. Chose both.
- Injection point: document start (page styles later in the document win ties) or document end (ours wins ties). Chose end; the load wait hides the unstyled flash.
- Showing: open the window at once (load errors invisible to Claude) or load first, up to 4 s (under the daemon's 5 s ready timeout). Chose load first; a slow page is shown anyway, a failed one is an error.
- Interaction: a browser (clicks follow links) or a display (clicks drag, like every glimpse). Chose display; the wheel still scrolls.
**Decision:** `glimpse open web URL [--css FILE] [--style CSS]`. URL is http(s), `file://` or a path. New CLI types: `:url` arguments (kept if they have a scheme, else expanded as a path) and `:path` switches (expanded). Right-click handling moves from the container view to the window, so a content view (WKWebView has its own menu) can't hide Close.
**Why:** Decided by Claude.
**Revisit if:** users want to click links or type into pages, or pages routinely need more than 4 s.

## 2026-12-08: Glimpses describe themselves; Claude finds them with `glimpse find`

> **User prompt**
> Make glimpses modular, each has a name, description, and tags. So Claude can find one easily

**Context:** Claude had only `glimpse kinds` (name and arguments) to choose a glimpse, and every new glimpse had to be added to a list in `Glimpse.Kinds` and to the skill.
**Options considered:**
- Metadata in a separate file (JSON/YAML) per glimpse: editable without code, but can drift from the module.
- Callbacks on the `Glimpse` behaviour: checked at compile time and by tests, one place per glimpse.
- Search in the daemon (`{"op": "find"}`): one code path, but fails when the daemon is down.
- Search in the CLI: works without the daemon; the escript holds the same modules.
- Keep `kind/0` and add a display name: two names for one thing.
**Decision:** The behaviour gains `name/0` (replaces `kind/0`; windows and requests still call the field `"kind"`), `description/0` and `tags/0`. `Glimpse.Kinds` finds every module declaring `@behaviour Glimpse`, sorted by name, and `Kinds.check/1` enforces the metadata (name format, non-blank description, unique lowercase one-word tags). `Glimpse.Catalog` serves `glimpse kinds` and `glimpse find WORDS` locally in the CLI; the daemon's `kinds` op is removed. `find` scores each query word by its best match (name 3, tag 2, description word 1, plurals allowed), ignores words under three letters and filler ("show", "the"), and returns best first.
**Why:** Decided by Claude: metadata lives with the code it describes, adding a glimpse touches no shared file, and Claude can pick a glimpse before the daemon is running.
**Revisit if:** there are enough glimpses that word matching picks the wrong one, or glimpses come from outside this repo.

## 2026-12-08: The project is called Glimpse

> **User prompt**
> What project name goes with Glimpse?

> **User prompt**
> Rename the project to Glimpse

**Context:** Units were renamed to glimpses; "ClaudeDisplay" no longer matched.
**Options considered:** Glimpse for both product and unit (one word everywhere); a separate container name (Lantern, Aperture, Shutter, Periscope).
**Decision:** App `:glimpse`, modules `Glimpse.*`, CLI and skill `glimpse`, LaunchAgent `com.amodo.glimpse`, socket `~/.glimpse/daemon.sock`, env `GLIMPSE_SOCKET`. The behaviour moves into the top module `Glimpse` (like `Plug`); the registry becomes `Glimpse.Kinds` with `Glimpse.Kinds.Image`, avoiding `Glimpse.Glimpse`. The repo folder is `GLIMPSE`.
**Why:** The user chose it.
**Revisit if:** `glimpse` clashes with another command on the user's machines.

## 2026-12-08: "Glimpse" names the display units

> **User prompt**
> We need a modern word for widget

> **User prompt**
> I know. A 'glipmse'.

**Context:** "Display kind" was clumsy and clashed with "display" meaning a monitor.
**Options considered:** card, tile, panel, pane, view (all overloaded in UI code); glimpse (short, says it is brief).
**Decision:** A display unit is a **glimpse**. `ClaudeDisplay.Glimpse` (behaviour), `ClaudeDisplay.Glimpses` (registry), `Glimpses.Image`; helpers `image-glimpse`, Swift `GlimpseHost`/`GlimpseFonts`. A glimpse's type stays `kind` ("image"). The product, CLI, repo and `Window`/`Windows` (OS windows) keep their names.
**Why:** The user chose it.
**Revisit if:** the product itself is renamed.

## 2026-12-08: Draft Extended (Microgramma) is the title and subtitle font

> **User prompt**
> Take the MICROGRAMMA (I think) font from here, this will be the official title/subtitel font for displaying text.

**Context:** Display windows need a house font for titles and subtitles. The
Fonts project has Draft Extended, traced from the 1952 Microgramma Extended
specimen; "Microgramma" itself is a Monotype trademark.
**Options considered:**
- Install the font system-wide: one step for the user, but every machine needs it.
- Copy the `.otf` into `priv/fonts` and register it per helper process
  (`CTFontManagerRegisterFontsForURL`, process scope): self-contained, ships with
  the release; the copy has to be refreshed by hand.
**Decision:** The copy in `priv/fonts`, loaded by `DisplayFonts` in the shared
Swift code. Text is upper-cased first, because the font has no lowercase; other
missing characters (`@`, `#`) fall back to the system font.
**Why:** Chosen by the user; packaging decided by Claude.
**Revisit if:** the Fonts project adds lowercase or other weights, or publishes
the font somewhere the helpers can load it from directly.

## 2026-12-08: Image display, the template for every display kind

> **User prompt**
> This repo will contain several display tools for Claude to call using a skill. Start with a basic one, which will serve as the template for others. Call it image display. It will be a borderless window with an image. Right click brings up a menu by which it can be closed. But claude will mostly manage this itself. Write this in the README, and work on this using /software-design

**Context:** Each display tool needs a native window, and Claude must open, list
and close windows from shell commands.
**Options considered:**
- A standalone program per tool, started by Claude directly: simplest, but nothing
  tracks open windows, and every tool repeats the window code.
- A daemon that owns every window, with a thin CLI: one place to list and close
  windows; costs a background process.
**Decision:** A daemon (`ClaudeDisplay.Windows`) runs one supervised process per
window. A display kind is an Elixir module implementing `ClaudeDisplay.Display`
(validates parameters before a window opens) plus a Swift helper built on the
shared `DisplayHost` (borderless window, drag to move, right-click Close). The
daemon talks to helpers in JSON lines over stdin/stdout. If the daemon dies, a
helper sees end of stdin and closes, so no orphan windows.
**Why:** Adding a kind then means one small Elixir module and one small Swift
file. Validation in Elixir gives Claude clear errors without opening anything.
Decided by Claude.
**Revisit if:** a kind needs two-way interaction (for example input from the
user); the protocol already allows more commands and events.

## 2026-12-08: Windows are drawn by a native Swift helper, not wx

**Context:** Erlang here was built `--without-wx`, so Elixir cannot draw windows.
**Options considered:**
- Rebuild wxWidgets and Erlang from source, draw in Elixir: one language, but a
  long build, and wx looks less native on macOS.
- A small Swift/AppKit executable per window, driven over a port: native look and
  behaviour, builds with the installed Command Line Tools; adds a second language.
**Decision:** Swift helper, compiled by a Mix compiler (`mix compile`).
**Why:** Decided by the user, on Claude's recommendation.
**Revisit if:** the tools must run on Linux or Windows.

## 2026-12-08: The daemon is always running, under launchd

> **User prompt**
> By the way, I expect the display tool server to always be running in the background, to make it quicker.

**Context:** Starting the BEAM for each command costs time, and the daemon must
outlive any one Claude session.
**Options considered:**
- CLI starts the daemon on first use: no install step, but the first call is slow
  and a crash leaves it down until the next call.
- A launchd LaunchAgent with `KeepAlive`: always up, restarted on crash, started at
  login.
**Decision:** LaunchAgent running the Mix release; `scripts/install-service.sh`
installs it. The CLI (an escript) talks to it over a Unix socket in
`~/.claude-display/` (directory mode 0700), one JSON request per line, and
reports clearly when the daemon is not running.
**Why:** Asked for by the user. A Unix socket needs no port number and is private
to the user.
**Revisit if:** escript start-up (about 0.2 s) becomes the bottleneck; a native
client could replace it without touching the daemon.

## 2026-12-08: Window positions use a top-left origin

**Context:** AppKit places windows from the bottom-left of the screen; people and
screenshots measure from the top-left.
**Decision:** `x`/`y` in requests and reported frames are points from the
top-left of the main screen; the Swift host converts.
**Why:** Matches how Claude reads screenshots. Decided by Claude.
**Revisit if:** multi-monitor placement needs per-screen coordinates.

## 2026-12-08: Naming follows Elixir conventions, not Amodo camelCase
**Context:** Amodo's guidelines ask for camelCase functions and variables in every
language except Python.
**Options considered:**
- camelCase: matches the wiki, but fights the language. Credo flags it, and every
  library and the standard library use snake_case.
- snake_case for functions and variables, CamelCase for modules (Elixir's
  convention): idiomatic and lint-clean.
**Decision:** Follow Elixir's conventions, the same exception the guidelines make
for Python. Units still go in names (`temp_C` becomes `temp_c`, `pressure_kpa`).
**Why:** Decided by the top-level agent while scaffolding; a reader of Elixir code
expects snake_case, and Credo enforces it.
**Consequences / revisit if:** the wiki gains an Elixir page that says otherwise.

## 2026-12-08: Tooling: formatter, Credo (strict), Dialyxir, warnings as errors
**Context:** The software-design skill requires linting, formatting and type
checking from the first commit.
**Options considered:**
- `mix format` only: no lint rules, no type checking.
- Credo + Dialyxir (Dialyzer): the de facto standard pair in the Elixir ecosystem.
- Elixir's built-in set-theoretic type checker only: improving, but not a
  replacement for specs checked by Dialyzer yet.
**Decision:** `mix format`, Credo in strict mode, Dialyxir with `:underspecs`,
`:missing_return`, `:extra_return` and `:error_handling`, and compiler warnings as
errors. `mix check` runs them all plus the tests; a pre-commit hook runs the fast
ones.
**Why:** Types (via `@spec`) are the contract between modules built in parallel;
Dialyzer is what checks them. Decided by the top-level agent.
**Consequences / revisit if:** Dialyzer PLT builds become a CI bottleneck (cache
`priv/plts`), or the built-in type checker covers specs well enough to drop it.

## 2026-12-08: Toolchain: Erlang 28 + Elixir 1.20 via asdf, OpenSSL built locally
**Context:** Elixir wasn't installed. The Mac has no Homebrew, and the user does not
want Homebrew used. Without OpenSSL, Erlang builds without `crypto`/`ssl`, and
Elixir 1.20's `mix` cannot run at all.
**Options considered:**
- Homebrew OpenSSL: ruled out by the user.
- Precompiled OTP builds: not asdf-managed.
- OpenSSL 3.5.10 (LTS) built from source, static, into `~/.local/openssl-3.5`, and
  Erlang built by asdf against it.
**Decision:** The last option. Versions are pinned in `.tool-versions`: Erlang
28.5.0.9 and Elixir 1.20.5-otp-28.
**Why:** Keeps everything in asdf without sudo or Homebrew. OpenSSL 3.5 is the LTS
line, and Erlang 28 supports OpenSSL 3. Decided with the user.
**Consequences / revisit if:** OpenSSL 3.5 needs a security update (rebuild it,
then rebuild Erlang), or the team standardises on another way to install Erlang.
