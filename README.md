# ClaudeDisplay

Display tools Claude calls through a skill: native, borderless macOS windows
that show the user something. Claude opens, lists and closes them with the
`claude-display` command; the user can drag a window to move it, and close it
from its right-click menu.

Project code: PDEV. Design decisions: [docs/design-log.md](docs/design-log.md).

## Design principles

Every change is judged against these four.

| Principle | In this repo |
| --- | --- |
| **Composition** | A display is assembled from shared parts: the `DisplayHost` window shell, a kind's content view, `DisplayFonts`. Several windows combine into one layout instead of special cases. |
| **Modularity** | One goal per unit, contract first. Each kind is an Elixir module plus a Swift helper; units depend only on each other's contracts. |
| **Reusability** | Shared code exists once (`DisplayHost`, `DisplayFonts`, `WindowOptions`, the protocol). A new kind supplies only its content. |
| **Adaptability** | Nothing assumes one screen setup, kind or font: displays are measured at run time, kinds are registered, the protocol takes new commands without breaking old ones. |

## Display tools

| Kind    | Shows | Arguments |
| ------- | ----- | --------- |
| `image` | One image file (PNG, JPEG, GIF, TIFF, BMP, HEIC, WebP), scaled to the window, aspect kept | `PATH` |

`image` is the basic tool and the template for the others (see
[Adding a display kind](#adding-a-display-kind)).

### Image display

A borderless window containing an image. Right-click brings up a menu with
**Close**. Claude mostly manages these windows itself: it gives each a title,
closes the ones that are no longer relevant, and replaces old versions (rules
in [skill/claude-display/SKILL.md](skill/claude-display/SKILL.md)).

```bash
claude-display open image plot.png --title "Loss curve"
claude-display open image photo.jpg --x 100 --y 80 --width 400 --on-top
claude-display list
claude-display close image-7
claude-display close --all
```

Each command prints one line of JSON; exit status 1 means `{"error": "..."}`.
Positions and sizes are in screen points from the top-left of the primary
screen. Without a size the window takes the image's natural size, at most 80 %
of the screen; give one of `--width`/`--height` to keep the aspect ratio.
Without a position it is centred. `--on-top` keeps it above other apps;
otherwise it goes behind whichever app the user clicks next.

### Fonts

Titles and subtitles in display windows use **Draft Extended**
(`priv/fonts/DraftExtended-Regular.otf`), a font traced from Nebiolo's 1952
Microgramma Extended specimen in the Fonts project. It has capitals, figures and
basic punctuation only, so Swift code gets it through `DisplayFonts.title(size:)`
and upper-cases text with `DisplayFonts.titleText(_:)`. Re-copy the `.otf` from
the Fonts project when it changes.

## Install (daemon, CLI and skill)

The daemon always runs in the background, so commands answer in about 0.2 s.

```bash
scripts/install-service.sh
```

This builds everything, then installs:

- the daemon as a launchd LaunchAgent, `com.amodo.claude-display` (starts at
  login, restarted if it dies; log in `~/.claude-display/daemon.log`),
- the CLI as `~/.local/bin/claude-display` (a link to `bin/claude-display`),
- the Claude skill as `~/.claude/skills/claude-display`.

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

Tests use a fake helper (`test/support/bin/fake-display`), so they run without
a screen. To try the daemon without installing it, run it on another socket:

```sh
export CLAUDE_DISPLAY_SOCKET=/tmp/cd-dev.sock
mix run --no-halt &                      # the daemon
MIX_ENV=prod mix escript.build           # the CLI, into _build/escript
bin/claude-display open image some.png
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
    Claude["Claude<br/>(skill/claude-display)"] -->|runs| CLI["bin/claude-display<br/>ClaudeDisplay.CLI (escript)"]
    CLI -->|"JSON lines<br/>~/.claude-display/daemon.sock"| Server

    subgraph Daemon["Daemon: OTP release under launchd"]
        Server["SocketServer<br/>+ Protocol"] --> Windows["Windows<br/>(open/list/close)"]
        Windows -->|validate| Displays["Displays registry<br/>Display behaviour<br/>Displays.Image"]
        Windows -->|start_child| Sup["WindowSupervisor"]
        Sup --> W1["Window<br/>(one per window)"]
        Registry["WindowRegistry<br/>id → info"] -.- W1
    end

    W1 <-->|"port: JSON lines<br/>stdin / stdout"| Helper["image-display<br/>(Swift: DisplayHost + ImageDisplay)"]
    User((User)) -->|right-click Close, drag| Helper
```

Lifecycle: `open` validates the parameters in Elixir, starts a `Window`
process, which starts the helper and waits for its `ready` event (with the
actual frame). If the user closes the window, the helper exits and the
`Window` process ends with it. If the daemon dies, each helper sees end of
stdin and closes, so no window outlives its daemon. The helper protocol is
documented in [lib/claude_display/display.ex](lib/claude_display/display.ex).

| Path | Purpose |
| ---- | ------- |
| `lib/claude_display/cli.ex` | `claude-display` command: parses arguments, prints JSON |
| `lib/claude_display/client.ex` | Sends one request to the daemon |
| `lib/claude_display/socket_server.ex` | Daemon side of the Unix socket |
| `lib/claude_display/protocol.ex` | Request/response format and dispatch |
| `lib/claude_display/windows.ex` | Window manager API: open, list, close |
| `lib/claude_display/window.ex` | One window: owns the helper's port |
| `lib/claude_display/window_options.ex` | Options every kind shares: position, size, on top, title |
| `lib/claude_display/display.ex` | Behaviour each display kind implements; helper protocol |
| `lib/claude_display/displays.ex` | Registry of display kinds |
| `lib/claude_display/displays/image.ex` | Image kind: validates the path |
| `lib/claude_display/paths.ex` | Socket and helper locations |
| `lib/mix/tasks/compile.swift.ex` | Mix compiler for the Swift helpers |
| `native/Shared/DisplayHost.swift` | Window shell shared by every helper |
| `native/Shared/DisplayFonts.swift` | House fonts: loads the title font for every helper |
| `native/ImageDisplay/main.swift` | Image helper |
| `priv/fonts/` | Font files the helpers load |
| `bin/claude-display` | CLI wrapper: runs the escript with the pinned Erlang |
| `skill/claude-display/SKILL.md` | The skill that tells Claude how to use the tools |
| `scripts/` | Install and uninstall the LaunchAgent, CLI link and skill |
| `test/support/` | Fake display kind and helper for tests |

## Adding a display kind

Image display is the template. For a new kind, say `text`:

1. **Elixir:** `lib/claude_display/displays/text.ex` implementing
   `ClaudeDisplay.Display` (`kind/0`, `helper/0`, `cli_args/0`,
   `cli_switches/0`, `validate/1`), and add it to the default list in
   `lib/claude_display/displays.ex`. Write its tests first, like
   `test/claude_display/displays/image_test.exs`.
2. **Swift:** `native/TextDisplay/main.swift` that calls
   `DisplayHost.run(TextContent.self) { content in ... }` and returns the view
   and its natural size. The host provides the window, drag, right-click Close
   and the protocol.
3. **Build:** add `{"text-display", "native/TextDisplay"}` to `:swift_helpers`
   in `mix.exs`.
4. **Docs:** a row in the table above, and the command in
   `skill/claude-display/SKILL.md`.
5. **Install:** re-run `scripts/install-service.sh`.
