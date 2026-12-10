defmodule Glimpse.Test.FakeGlimpse do
  @moduledoc """
  A glimpse for tests. Its helper, `test/support/bin/fake-glimpse`, draws
  nothing and behaves according to the `"mode"` parameter:

    * `"ok"` reports ready and waits for a close command or end of stdin
    * `"error"` reports an error and exits 1
    * `"crash"` exits 3 without output
    * `"hang"` never reports ready
    * `"user_close"` reports ready, then closes as if the user chose Close
    * `"follow"` is `"ok"`, and `follow/1` sends it a `tick` command each time
    * `"send"` reports ready, sends a `send` and a `message` event and waits
  """

  @behaviour Glimpse

  @modes ~w(ok error crash hang user_close follow send)

  @impl true
  def name, do: "fake"

  @impl true
  def description,
    do: "Test glimpse that draws nothing; its helper behaves as its mode parameter says."

  @impl true
  def tags, do: ~w(test fake)

  @impl true
  def helper, do: "fake-glimpse"

  @impl true
  def cli_args, do: [{"mode", :string}]

  @impl true
  def cli_switches, do: [delay: :float]

  # In mode "follow", every call sends the helper a "tick" command.
  @impl true
  def follow(%{"mode" => "follow"} = content),
    do: {:ok, Map.update(content, "ticks", 1, &(&1 + 1)), [%{"cmd" => "tick"}]}

  def follow(content), do: {:ok, content, []}

  @impl true
  def validate(%{"mode" => mode} = params) when mode in @modes and map_size(params) == 1,
    do: {:ok, params}

  def validate(_params), do: {:error, "fake: mode must be one of #{Enum.join(@modes, ", ")}"}

  @impl true
  def actions, do: [{"echo", [{"word", :string}], [times: :integer]}]

  @impl true
  def act("echo", %{"word" => word} = params, %{"mode" => mode}),
    do:
      {:ok, %{"cmd" => "echo", "word" => word},
       %{"echoed" => word, "times" => Map.get(params, "times", 1), "mode" => mode}}

  def act(action, _params, _content), do: {:error, "fake: no action #{action}"}
end
