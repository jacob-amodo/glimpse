# Design log

Hard decisions for ClaudeDisplay, newest first. Kept in the repo because no
design log for this project was found in Notion (project code PDEV); move these
entries there if one is created, and link it from the README.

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
