defmodule Glimpse.Windows do
  @moduledoc """
  The window manager API used by the daemon: open, list, act on and close
  windows.
  Windows run under `Glimpse.WindowSupervisor` and are found through
  `Glimpse.WindowRegistry`.
  """

  alias Glimpse.{Kinds, Window, WindowOptions}

  @registry Glimpse.WindowRegistry
  @supervisor Glimpse.WindowSupervisor

  @doc """
  Validates `params` (window options plus the kind's content parameters, string
  keys) and opens a window. Returns once the window is on screen. Ids look like
  `"image-7"` and are unique for the daemon's lifetime.
  """
  @spec open(String.t(), map()) :: {:ok, Window.info()} | {:error, String.t()}
  def open(kind, params) when is_binary(kind) and is_map(params) do
    {window_params, content_params} = WindowOptions.split(params)

    with {:ok, glimpse} <- Kinds.fetch(kind),
         {:ok, window} <- WindowOptions.validate(window_params),
         {:ok, content} <- glimpse.validate(content_params) do
      id = "#{kind}-#{System.unique_integer([:positive, :monotonic])}"

      case DynamicSupervisor.start_child(@supervisor, {Window, {id, glimpse, window, content}}) do
        {:ok, pid} -> {:ok, info!(pid, id)}
        {:error, {:shutdown, message}} -> {:error, message}
        {:error, reason} -> {:error, "could not open window: #{inspect(reason)}"}
      end
    end
  end

  @doc "Open windows, oldest first."
  @spec list() :: [Window.info()]
  def list do
    @registry
    |> Registry.select([{{:_, :_, :"$1"}, [], [:"$1"]}])
    |> Enum.sort_by(&sequence(&1.id))
  end

  @doc "Runs `action` on window `id`; see `Glimpse.Window.act/3`."
  @spec act(String.t(), String.t(), map()) :: {:ok, map()} | {:error, String.t()}
  def act(id, action, params) do
    case Registry.lookup(@registry, id) do
      [{pid, _info}] -> Window.act(pid, action, params)
      [] -> {:error, "no open window with id #{inspect(id)}"}
    end
  end

  @doc "Closes window `id`."
  @spec close(String.t()) :: :ok | {:error, String.t()}
  def close(id) do
    case Registry.lookup(@registry, id) do
      [{pid, _info}] -> Window.close(pid)
      [] -> {:error, "no open window with id #{inspect(id)}"}
    end
  end

  @doc "Closes every window and returns how many were open."
  @spec close_all() :: non_neg_integer()
  def close_all do
    pids = Registry.select(@registry, [{{:_, :"$1", :_}, [], [:"$1"]}])

    pids
    |> Task.async_stream(&Window.close/1, timeout: :infinity)
    |> Stream.run()

    length(pids)
  end

  defp info!(pid, id) do
    [{^pid, info}] = Registry.lookup(@registry, id)
    info
  end

  defp sequence(id), do: id |> String.split("-") |> List.last() |> String.to_integer()
end
