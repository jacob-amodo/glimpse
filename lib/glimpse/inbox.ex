defmodule Glimpse.Inbox do
  @moduledoc """
  What the user sends to Claude from glimpses (for example lines selected in
  an email), kept until Claude has read it.

  Delivery is at least once: `pending/1` returns entries without removing
  them, and the reader `ack/1`s them once it has them. If a reader dies
  between the two (the CLI was killed while waiting), the next reader gets
  the same entries again.

  An entry is the map given to `post/1` plus `"id"` (a positive integer,
  increasing) and `"sent_at"` (ISO 8601, UTC).
  """

  use GenServer

  @typedoc ~s(An inbox entry: whatever was posted, plus "id" and "sent_at".)
  @type entry :: %{required(String.t()) => term()}

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []),
    do: GenServer.start_link(__MODULE__, :ok, Keyword.put_new(opts, :name, __MODULE__))

  @doc "Adds an entry and wakes every waiting reader. Returns the stored entry."
  @spec post(map(), GenServer.server()) :: entry()
  def post(fields, server \\ __MODULE__) when is_map(fields),
    do: GenServer.call(server, {:post, fields})

  @doc """
  Entries not yet acknowledged, oldest first. If there are none, waits up
  to `wait_ms` for one, then returns what has arrived (possibly `[]`).
  """
  @spec pending(non_neg_integer(), GenServer.server()) :: [entry()]
  def pending(wait_ms, server \\ __MODULE__) when is_integer(wait_ms) and wait_ms >= 0,
    do: GenServer.call(server, {:pending, wait_ms}, :infinity)

  @doc "Removes the entries with these ids. Unknown ids are ignored."
  @spec ack([pos_integer()], GenServer.server()) :: :ok
  def ack(ids, server \\ __MODULE__) when is_list(ids), do: GenServer.call(server, {:ack, ids})

  @impl true
  def init(:ok), do: {:ok, %{entries: [], next_id: 1, waiters: %{}}}

  @impl true
  def handle_call({:post, fields}, _from, state) do
    entry =
      Map.merge(fields, %{
        "id" => state.next_id,
        "sent_at" => DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
      })

    entries = state.entries ++ [entry]

    for {from, timer} <- state.waiters do
      Process.cancel_timer(timer)
      GenServer.reply(from, entries)
    end

    {:reply, entry, %{state | entries: entries, next_id: state.next_id + 1, waiters: %{}}}
  end

  def handle_call({:pending, wait_ms}, from, %{entries: []} = state) when wait_ms > 0 do
    timer = Process.send_after(self(), {:timeout, from}, wait_ms)
    {:noreply, put_in(state.waiters[from], timer)}
  end

  def handle_call({:pending, _wait_ms}, _from, state), do: {:reply, state.entries, state}

  def handle_call({:ack, ids}, _from, state),
    do: {:reply, :ok, %{state | entries: Enum.reject(state.entries, &(&1["id"] in ids))}}

  @impl true
  def handle_info({:timeout, from}, state) do
    case Map.pop(state.waiters, from) do
      {nil, _waiters} ->
        {:noreply, state}

      {_timer, waiters} ->
        GenServer.reply(from, state.entries)
        {:noreply, %{state | waiters: waiters}}
    end
  end
end
