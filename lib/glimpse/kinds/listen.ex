defmodule Glimpse.Kinds.Listen do
  @moduledoc """
  Listen glimpse: the microphone, transcribed live by macOS's own on-device
  speech model (the Speech framework's `SpeechAnalyzer` and
  `SpeechTranscriber`; nothing leaves the Mac). It reads like the transcript
  glimpse: the words being spoken form the bottom line, white and large,
  revised as the model hears more; each finished phrase moves up, fading to
  grey, labelled with its speaker (`Speaker 1: ...`), told apart by voice
  (pitch and timbre, a heuristic: similar voices can merge).

  The first time, macOS asks to allow the microphone for `listen-glimpse`, and
  may download the speech model for the language.

  Parameters (string keys):

    * `"locale"`: language to transcribe, such as `"en-GB"` or `"es"`;
      default the Mac's language.
    * `"save"`: absolute path of a text file to append each finished phrase
      to, as `[HH:MM:SS] Speaker N: text` lines (`Glimpse.Transcript` reads them). Its
      folder must exist. Read it to know what was said.
    * `"speakers"`: most voices to tell apart, 1 to 8 (1: no labels);
      default 4.
    * `"lines"`, `"size"`: as for `Glimpse.Kinds.Transcript`.

  Content sent to the helper: `"locale"` (or nil), `"save"` (or nil),
  `"speakers"`, `"lines"` and `"size"`.

  ## Actions

    * `pause`: `{"cmd": "pause"}`; stops listening (the microphone is off).
    * `resume`: `{"cmd": "resume"}`; listens again.
    * `name NAME --speaker N`: `{"cmd": "name", "speaker": N, "name": NAME}`;
      labels speaker N's phrases, past and future, with NAME (in the saved
      file too). Use what is said to tell who is who ("Joe, what do you
      think?").
    * `merge --speaker N --into M`: `{"cmd": "merge", "speaker": N, "into":
      M}`; speaker N was M all along: relabels N's phrases, and later
      phrases in either voice go to M.

  Results include `"save"` when there is one.
  """

  @behaviour Glimpse

  alias Glimpse.Kinds.Transcript

  @keys ~w(locale save speakers lines size)
  @default_speakers 4
  # As Glimpse.Transcript reads speaker labels back from the saved file.
  @name ~r/\A[\p{Lu}\d][\p{L}\d.'’-]*(?: [\p{Lu}\d][\p{L}\d.'’-]*){0,2}\z/u
  @locale ~r/\A[a-zA-Z]{2,3}(?:[-_][a-zA-Z0-9]{2,8})*\z/

  @impl true
  def name, do: "listen"

  @impl true
  def description,
    do:
      "Transcribes the microphone live with the Mac's on-device speech model, shown like " <>
        "the transcript glimpse as the words are spoken, labelled by speaker; can save what " <>
        "was said to a file."

  @impl true
  def tags,
    do:
      ~w(listen microphone mic speech dictation live transcript captions subtitles voice audio talk speakers)

  @impl true
  def helper, do: "listen-glimpse"

  @impl true
  def cli_args, do: []

  @impl true
  def cli_switches,
    do: [locale: :string, save: :string, speakers: :integer, lines: :integer, size: :float]

  @impl true
  def actions,
    do: [
      {"pause", [], []},
      {"resume", [], []},
      {"name", [{"name", :string}], [speaker: :integer]},
      {"merge", [], [speaker: :integer, into: :integer]}
    ]

  @impl true
  def act(action, params, content) when action in ["pause", "resume"] do
    if params == %{} do
      {:ok, %{"cmd" => action}, with_save(%{"listening" => action == "resume"}, content)}
    else
      {:error, "listen: #{action} takes no parameters"}
    end
  end

  def act("name", %{"speaker" => n, "name" => name} = params, content)
      when is_integer(n) and n >= 1 and is_binary(name) do
    name = String.trim(name)

    cond do
      map_size(params) != 2 ->
        {:error, "listen: name takes a name and --speaker N"}

      byte_size(name) > 32 or not Regex.match?(@name, name) ->
        {:error,
         "listen: a speaker's name is one to three words, up to 32 characters, " <>
           "got #{inspect(name)}"}

      true ->
        {:ok, %{"cmd" => "name", "speaker" => n, "name" => name},
         with_save(%{"speaker" => n, "name" => name}, content)}
    end
  end

  def act("name", _params, _content), do: {:error, "listen: name needs a name and --speaker N"}

  def act("merge", %{"speaker" => n, "into" => m} = params, content)
      when is_integer(n) and is_integer(m) and n >= 1 and m >= 1 and n != m and
             map_size(params) == 2 do
    {:ok, %{"cmd" => "merge", "speaker" => n, "into" => m},
     with_save(%{"speaker" => n, "into" => m}, content)}
  end

  def act("merge", _params, _content),
    do: {:error, "listen: merge needs --speaker N --into M, two different speakers"}

  def act(action, _params, _content), do: {:error, "listen: unknown action #{inspect(action)}"}

  defp with_save(result, %{"save" => save}) when is_binary(save),
    do: Map.put(result, "save", save)

  defp with_save(result, _content), do: result

  @impl true
  def validate(params) when is_map(params) do
    with :ok <- only_keys(params),
         {:ok, locale} <- locale(Map.get(params, "locale")),
         {:ok, save} <- save(Map.get(params, "save")),
         {:ok, speakers} <- speakers(Map.get(params, "speakers", @default_speakers)),
         {:ok, view} <- Transcript.check_view(params, "listen") do
      {:ok, Map.merge(view, %{"locale" => locale, "save" => save, "speakers" => speakers})}
    end
  end

  defp locale(nil), do: {:ok, nil}

  defp locale(locale) when is_binary(locale) do
    if Regex.match?(@locale, locale),
      do: {:ok, locale},
      else: {:error, "listen: locale must look like en-GB or es, got #{inspect(locale)}"}
  end

  defp locale(locale), do: {:error, "listen: locale must be a string, got #{inspect(locale)}"}

  defp speakers(n) when is_integer(n) and n in 1..8, do: {:ok, n}

  defp speakers(n),
    do: {:error, "listen: speakers must be a whole number from 1 to 8, got #{inspect(n)}"}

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
