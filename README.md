# ClaudeDisplay

An Elixir/OTP application. **Status: scaffold only.** The supervision tree is
empty and `ClaudeDisplay.hello/0` is a placeholder until the real modules are
designed.

Project code: PDEV. Design decisions: [docs/design-log.md](docs/design-log.md).

## What it does

TODO: describe the purpose of ClaudeDisplay once it is decided.

## Development setup

### Tools

| Tool    | Version        | Pinned in        |
| ------- | -------------- | ---------------- |
| Erlang  | 28.5.0.9       | `.tool-versions` |
| Elixir  | 1.20.5-otp-28  | `.tool-versions` |
| OpenSSL | 3.5.x (for Erlang's `crypto`/`ssl`) | build flag below |

Versions are managed with [asdf](https://asdf-vm.com). Make sure its shims are on
your `PATH` (for example in `~/.zshrc`):

```sh
export PATH="$HOME/.asdf/shims:$PATH"
```

Erlang needs OpenSSL headers to build `crypto`, and Elixir's `mix` won't run
without `crypto`. Without Homebrew, build OpenSSL from source first:

```sh
# from an unpacked openssl-3.5.x source tarball (check its .sha256)
./Configure darwin64-arm64-cc no-shared no-tests no-docs \
  --prefix="$HOME/.local/openssl-3.5" --openssldir="$HOME/.local/openssl-3.5/ssl"
make -j"$(sysctl -n hw.ncpu)" && make install_sw
```

Then install Erlang and Elixir:

```sh
asdf plugin add erlang && asdf plugin add elixir
export KERL_CONFIGURE_OPTIONS="--with-ssl=$HOME/.local/openssl-3.5 --disable-dynamic-ssl-lib --without-javac --without-wx --without-odbc"
asdf install            # reads .tool-versions
mix local.hex --force && mix local.rebar --force
```

### Build, test, check

```sh
mix deps.get
mix test               # unit tests and doctests
mix check              # format check, warnings-as-errors compile, Credo, Dialyzer, tests
iex -S mix             # run the app in a shell
```

The first `mix dialyzer` run builds the PLT in `priv/plts/` (git-ignored) and takes
a few minutes. Later runs are fast.

### Pre-commit hook

Enable it once per clone:

```sh
git config core.hooksPath .githooks
```

It refuses a commit that fails `mix format --check-formatted`, a warnings-as-errors
compile or `mix credo --strict`.

### Conventions

The Amodo software guidelines apply, with Elixir naming in place of camelCase
(snake_case functions and variables, CamelCase modules); see the design log.
Units go in names: `temp_c`, `pressure_kpa`, `flowrate_m3_h`. Every public
function gets an `@spec`.

## Architecture

```mermaid
flowchart TD
    App["ClaudeDisplay.Application<br/>(OTP application)"] --> Sup["ClaudeDisplay.Supervisor<br/>one_for_one"]
    Sup -.-> Workers["worker processes<br/>(none yet)"]
    API["ClaudeDisplay<br/>(public API)"]
```

| Path | Purpose |
| ---- | ------- |
| `lib/claude_display.ex` | Public API (placeholder) |
| `lib/claude_display/application.ex` | OTP application; starts the top-level supervisor |
| `test/` | ExUnit tests and doctests |
| `docs/design-log.md` | Design decisions and why |
| `.credo.exs`, `.formatter.exs` | Lint and format config |
| `.githooks/pre-commit` | Format, compile and Credo checks before each commit |
