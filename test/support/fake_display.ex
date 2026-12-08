defmodule ClaudeDisplay.Test.FakeDisplay do
  @moduledoc """
  A display kind for tests. Its helper, `test/support/bin/fake-display`, draws
  nothing and behaves according to the `"mode"` parameter:

    * `"ok"` reports ready and waits for a close command or end of stdin
    * `"error"` reports an error and exits 1
    * `"crash"` exits 3 without output
    * `"hang"` never reports ready
    * `"user_close"` reports ready, then closes as if the user chose Close
  """

  @behaviour ClaudeDisplay.Display

  @modes ~w(ok error crash hang user_close)

  @impl true
  def kind, do: "fake"

  @impl true
  def helper, do: "fake-display"

  @impl true
  def cli_args, do: [{"mode", :string}]

  @impl true
  def cli_switches, do: [delay: :float]

  @impl true
  def validate(%{"mode" => mode} = params) when mode in @modes and map_size(params) == 1,
    do: {:ok, params}

  def validate(_params), do: {:error, "fake: mode must be one of #{Enum.join(@modes, ", ")}"}
end
