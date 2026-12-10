defmodule Glimpse.Window do
  @moduledoc """
  One open window: a process that owns the native helper through a port.

  The process lives exactly as long as the window. It stops normally when the
  helper exits (for example the user chose Close from the right-click menu),
  and the helper sees end of stdin and exits if this process dies. While open,
  it is registered in `Glimpse.WindowRegistry` under its id, with its
  `t:info/0` as the value.
  """

  use GenServer, restart: :temporary

  require Logger

  alias Glimpse.{Inbox, Links, Paths}

  @max_line 1_048_576

  @typedoc "What `list` and `open` report about a window."
  @type info :: %{
          id: String.t(),
          kind: String.t(),
          title: String.t() | nil,
          frame: %{optional(String.t()) => number()},
          opened_at: String.t()
        }

  @typedoc "Start argument: id, glimpse module, validated window options and content."
  @type start_arg ::
          {id :: String.t(), glimpse :: module(), Glimpse.WindowOptions.t(), content :: map()}

  @doc """
  Starts the helper and blocks until it reports `ready`. Fails with
  `{:error, message}` if the helper reports an error, exits, is missing, or is
  not ready within the `:ready_timeout_ms` application env (default 5000).
  """
  @spec start_link(start_arg()) :: GenServer.on_start()
  def start_link(arg), do: GenServer.start_link(__MODULE__, arg)

  @doc """
  Closes the window and waits for the helper to exit. Kills the helper if it
  has not exited within `:close_timeout_ms` (default 2000). Returns `:ok` even
  if the window had already gone.
  """
  @spec close(pid()) :: :ok
  def close(pid) do
    # Wait for the process to end too, so the registry no longer lists it.
    ref = Process.monitor(pid)

    try do
      GenServer.call(pid, :close, close_timeout() + 1_000)
    catch
      :exit, _reason -> :ok
    end

    receive do
      {:DOWN, ^ref, :process, ^pid, _reason} -> :ok
    end
  end

  @doc """
  Runs action `action` of the window's glimpse (`c:Glimpse.act/3`): sends the
  helper its command and returns the result. The helper doesn't answer.
  """
  @spec act(pid(), String.t(), map()) :: {:ok, map()} | {:error, String.t()}
  def act(pid, action, params), do: GenServer.call(pid, {:act, action, params})

  @impl true
  def init({id, glimpse, window, content}) do
    Process.flag(:trap_exit, true)
    helper = Paths.helper(glimpse.helper())

    with :ok <- executable(helper),
         port = open_port(helper, window, content),
         {:ok, frame} <- await_ready(port, ready_timeout()) do
      info = %{
        id: id,
        kind: glimpse.name(),
        title: Map.get(window, "title"),
        frame: frame,
        opened_at: DateTime.utc_now() |> DateTime.to_iso8601()
      }

      {:ok, _owner} = Registry.register(Glimpse.WindowRegistry, id, info)
      if function_exported?(glimpse, :follow, 1), do: schedule_follow()
      {:ok, %{port: port, info: info, closing: nil, glimpse: glimpse, content: content}}
    else
      {:error, message, port} ->
        kill(port)
        {:stop, {:shutdown, message}}

      {:error, message} ->
        {:stop, {:shutdown, message}}
    end
  end

  @impl true
  def handle_call({:act, action, params}, _from, state) do
    reply =
      if function_exported?(state.glimpse, :act, 3) do
        with {:ok, command, result} <- state.glimpse.act(action, params, state.content) do
          send_command(state.port, command)
          {:ok, result}
        end
      else
        {:error, "#{state.info.kind} windows have no actions"}
      end

    {:reply, reply, state}
  end

  def handle_call(:close, from, state) do
    send_command(state.port, %{"cmd" => "close"})
    Process.send_after(self(), :close_timeout, close_timeout())
    {:noreply, %{state | closing: from}}
  end

  @impl true
  def handle_info({port, {:exit_status, status}}, %{port: port} = state) do
    if status != 0, do: Logger.warning("#{state.info.id}: helper exited with status #{status}")
    reply_closed(state)
    {:stop, :normal, state}
  end

  def handle_info({port, {:data, {:eol, line}}}, %{port: port} = state) do
    # "closed" needs no action: the exit status follows. "send" carries
    # selected text: `{"event": "send", "text": ..., "items": [i, ...]}`, items
    # (e.g. paragraphs) from 0. "message" carries what the user typed, with
    # any selection: `{"event": "message", "text": ..., "selection": ...,
    # "items": [...]}`. Both go to the inbox for Claude. "open" is a link the
    # user clicked, `{"event": "open", "url": ...}`: it opens in a glimpse
    # just below and right of this window.
    case JSON.decode(line) do
      {:ok, %{"event" => "send", "text" => text} = event} when is_binary(text) ->
        post(state, "selection", text, event)

      {:ok, %{"event" => "message", "text" => text} = event} when is_binary(text) ->
        post(state, "message", text, event)

      {:ok, %{"event" => "open", "url" => url}} when is_binary(url) ->
        %{"x" => x, "y" => y} = state.info.frame
        Links.open(url, %{"x" => x + 40, "y" => y + 40})

      _other ->
        :ok
    end

    {:noreply, state}
  end

  def handle_info({port, {:data, {:noeol, _partial}}}, %{port: port} = state),
    do: {:noreply, state}

  def handle_info(:follow, state) do
    {:ok, content, commands} = state.glimpse.follow(state.content)
    Enum.each(commands, &send_command(state.port, &1))
    schedule_follow()
    {:noreply, %{state | content: content}}
  end

  def handle_info(:close_timeout, state) do
    Logger.warning("#{state.info.id}: helper ignored close; killing it")
    kill(state.port)
    reply_closed(state)
    {:stop, :normal, state}
  end

  def handle_info({:EXIT, _from, _reason}, state), do: {:noreply, state}

  @impl true
  def terminate(_reason, state), do: kill(state.port)

  defp executable(helper) do
    if File.regular?(helper),
      do: :ok,
      else: {:error, "glimpse helper not found at #{helper}; build it with `mix compile`"}
  end

  defp open_port(helper, window, content) do
    port =
      Port.open({:spawn_executable, helper}, [
        :binary,
        :exit_status,
        :use_stdio,
        {:line, @max_line}
      ])

    send_command(port, %{"window" => window, "content" => content})
    port
  end

  defp await_ready(port, timeout_ms) do
    receive do
      {^port, {:data, {:eol, line}}} ->
        case JSON.decode(line) do
          {:ok, %{"event" => "ready", "frame" => frame}} -> {:ok, frame}
          {:ok, %{"event" => "error", "message" => message}} -> {:error, message, port}
          _other -> await_ready(port, timeout_ms)
        end

      {^port, {:data, {:noeol, _partial}}} ->
        await_ready(port, timeout_ms)

      {^port, {:exit_status, status}} ->
        {:error, "glimpse helper exited with status #{status} before it was ready", port}
    after
      timeout_ms -> {:error, "glimpse helper was not ready within #{timeout_ms} ms", port}
    end
  end

  defp send_command(port, command) do
    Port.command(port, JSON.encode!(command) <> "\n")
  rescue
    ArgumentError -> :closed
  end

  # Unregisters first, so `list` no longer shows the window once close returns
  # (the registry's own cleanup on process exit is asynchronous).
  defp reply_closed(state) do
    :ok = Registry.unregister(Glimpse.WindowRegistry, state.info.id)
    if state.closing, do: GenServer.reply(state.closing, :ok)
    :ok
  end

  # Closing the port ends the helper's stdin; a helper that ignores that is
  # killed by OS pid.
  defp kill(port) do
    case Port.info(port, :os_pid) do
      {:os_pid, os_pid} ->
        Port.close(port)
        System.cmd("kill", ["-9", Integer.to_string(os_pid)], stderr_to_stdout: true)
        :ok

      nil ->
        :ok
    end
  end

  defp post(state, type, text, event) do
    selection = event["selection"]

    %{
      "type" => type,
      "window" => state.info.id,
      "kind" => state.info.kind,
      "title" => state.info.title,
      "text" => text,
      "items" => for(i <- Map.get(event, "items", []), is_integer(i), do: i + 1)
    }
    |> then(&if is_binary(selection), do: Map.put(&1, "selection", selection), else: &1)
    |> Inbox.post()
  end

  defp schedule_follow,
    do:
      Process.send_after(
        self(),
        :follow,
        Application.get_env(:glimpse, :follow_interval_ms, 1_000)
      )

  defp ready_timeout, do: Application.get_env(:glimpse, :ready_timeout_ms, 5_000)
  defp close_timeout, do: Application.get_env(:glimpse, :close_timeout_ms, 2_000)
end
