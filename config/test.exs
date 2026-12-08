import Config

# Tests start their own socket server on a temporary path, and never draw real
# windows: glimpses run the fake helper in test/support/bin.
config :claude_display,
  start_server: false,
  helper_dir: Path.expand("../test/support/bin", __DIR__),
  glimpses: [ClaudeDisplay.Glimpses.Image, ClaudeDisplay.Test.FakeGlimpse],
  ready_timeout_ms: 1_000,
  close_timeout_ms: 500

config :logger, level: :warning
