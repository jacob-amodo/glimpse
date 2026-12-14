defmodule Glimpse.Kinds.Listen do
  @moduledoc """
  Listen glimpse: the microphone, transcribed live by macOS's own on-device
  speech model (the Speech framework's `SpeechAnalyzer` and
  `SpeechTranscriber`; nothing leaves the Mac). It reads like the transcript
  glimpse: the words being spoken form the bottom line, white and large,
  revised as the model hears more; each finished phrase moves up, fading to
  grey.

  The first time, macOS asks to allow the microphone for `listen-glimpse`, and
  may download the speech model for the language.

  Parameters (string keys):

    * `"locale"`: language to transcribe, such as `"en-GB"` or `"es"`;
      default the Mac's language.
    * `"save"`: absolute path of a text file to append each finished phrase
      to, as `[HH:MM:SS] text` lines (`Glimpse.Transcript` reads them). Its
      folder must exist. Read it to know what was said.
    * `"lines"`, `"size"`: as for `Glimpse.Kinds.Transcript`.

  Content sent to the helper: `"locale"` (or nil), `"save"` (or nil),
  `"lines"` and `"size"`.

  ## Actions

    * `pause`: `{"cmd": "pause"}`; stops listening (the microphone is off).
    * `resume`: `{"cmd": "resume"}`; listens again.

  Results include `"save"` when there is one.
  """

  @behaviour Glimpse

  alias Glimpse.Kinds.Transcript

  @keys ~w(locale save lines size)
  @locale ~r/\A[a-zA-Z]{2,3}(?:[-_][a-zA-Z0-9]{2,8})*\z/

  @impl true
  def name, do: "listen"

  @impl true
  def description,
    do:
      "Transcribes the microphone live with the Mac's on-device speech model, shown like " <>
        "the transcript glimpse as the words are spoken; can save what was said to a file."

  @impl true
  def tags,
    do:
      ~w(listen microphone mic speech dictation live transcript captions subtitles voice audio talk)

  @impl true
  def helper, do: "listen-glimpse"

  @impl true
  def cli_args, do: []

  @impl true
  def cli_switches, do: [locale: :string, save: :string, lines: :integer, size: :float]

  @impl true
  def actions, do: [{"pause", [], []}, {"resume", [], []}]

  @impl true
  def act(action, params, content) when action in ["pause", "resume"] do
    if params == %{} do
      result = %{"listening" => action == "resume"}

      {:ok, %{"cmd" => action},
       if(content["save"], do: Map.put(result, "save", content["save"]), else: result)}
    else
      {:error, "listen: #{action} takes no parameters"}
    end
  end

  def act(action, _params, _content), do: {:error, "listen: unknown action #{inspect(action)}"}

  @impl true
  def validate(params) when is_map(params) do
    with :ok <- only_keys(params),
         {:ok, locale} <- locale(Map.get(params, "locale")),
         {:ok, save} <- save(Map.get(params, "save")),
         {:ok, view} <- Transcript.check_view(params, "listen") do
      {:ok, Map.merge(view, %{"locale" => locale, "save" => save})}
    end
  end

  defp locale(nil), do: {:ok, nil}

  defp locale(locale) when is_binary(locale) do
    if Regex.match?(@locale, locale),
      do: {:ok, locale},
      else: {:error, "listen: locale must look like en-GB or es, got #{inspect(locale)}"}
  end

  defp locale(locale), do: {:error, "listen: locale must be a string, got #{inspect(locale)}"}

  defp save(nil), do: {:ok, nil}

  defp save(path) when is_binary(path) do
    cond do
      Path.type(path) != :absolute ->
        {:error, "listen: save must be an absolute path, got #{path}"}

      File.dir?(path) ->
        {:error, "listen: save is a folder, not a file: #{path}"}

      not File.dir?(Path.dirname(path)) ->
        {:error, "listen: no such folder #{Path.dirname(path)}"}

      true ->
        {:ok, path}
    end
  end

  defp save(path), do: {:error, "listen: save must be a path, got #{inspect(path)}"}

  defp only_keys(params) do
    case Map.keys(params) -- @keys do
      [] -> :ok
      extra -> {:error, "listen: unknown parameters #{Enum.map_join(extra, ", ", &inspect/1)}"}
    end
  end
end
