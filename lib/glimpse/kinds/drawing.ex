defmodule Glimpse.Kinds.Drawing do
  @moduledoc """
  Drawing glimpse: a STEP part as the views of its Amodo manufacture drawing,
  on the frosted panel: front, top and right in third-angle position at one
  scale, plus an isometric, each labelled. No sheet border, title block,
  notes or dimensions. The lines trace themselves in; under the pointer,
  dashed projection lines run to the same point in the other views. Click a
  view to fly to it, click again to fly back; scroll or pinch zooms, drag
  pans; a right-drag moves the window.

  The views come from OpenCASCADE hidden-line removal in
  `priv/scripts/step_views.py` (see `Glimpse.OCCT`), the same projection as
  the amodo-drawings skill, run behind a loading overlay.

  Parameters (string keys):

    * `"path"` (required): absolute path to a `.step` or `.stp` file.
    * `"hidden"`: `true` to draw hidden lines dashed; default `false`.

  Content sent to the helper: `"path"`, `"hidden"` and `"projector"`
  (`%{"uv" => path, "script" => path}`).

  ## Actions

    * `hidden [--off]`: `{"cmd": "hidden", "on": bool}`; hidden lines on or off.
    * `focus VIEW`: `{"cmd": "focus", "view": VIEW}`; flies to `front`, `top`,
      `right` or `iso`, or back to `all`.
  """

  @behaviour Glimpse

  alias Glimpse.OCCT

  @keys ~w(path hidden)
  @views ~w(front top right iso all)
  @max_bytes 500_000_000

  @impl true
  def name, do: "drawing"

  @impl true
  def description,
    do:
      "Shows a STEP part as the views of its manufacture drawing: front, top, right " <>
        "(third angle) and isometric, labelled, without border or title block. Zoom and pan."

  @impl true
  def tags,
    do:
      ~w(drawing views orthographic projection thirdangle isometric step stp cad part technical engineering manufacture blueprint)

  @impl true
  def helper, do: "drawing-glimpse"

  @impl true
  def cli_args, do: [{"path", :path}]

  @impl true
  def cli_switches, do: [hidden: :boolean]

  @impl true
  def actions, do: [{"hidden", [], [off: :boolean]}, {"focus", [{"view", :string}], []}]

  @impl true
  def act("focus", %{"view" => view} = params, _content) when map_size(params) == 1 do
    if view in @views,
      do: {:ok, %{"cmd" => "focus", "view" => view}, %{"focus" => view}},
      else: {:error, "drawing: focus is one of #{Enum.join(@views, ", ")}, got #{inspect(view)}"}
  end

  def act("focus", _params, _content),
    do: {:error, "drawing: focus needs a view: #{Enum.join(@views, ", ")}"}

  def act("hidden", params, _content) do
    case params do
      %{"off" => off} when is_boolean(off) and map_size(params) == 1 ->
        {:ok, %{"cmd" => "hidden", "on" => not off}, %{"hidden" => not off}}

      empty when empty == %{} ->
        {:ok, %{"cmd" => "hidden", "on" => true}, %{"hidden" => true}}

      _other ->
        {:error, "drawing: hidden takes only --off"}
    end
  end

  def act(action, _params, _content), do: {:error, "drawing: unknown action #{inspect(action)}"}

  @impl true
  def validate(%{"path" => path} = params) when is_binary(path) do
    with :ok <- only_keys(params),
         :ok <- step(path),
         :ok <- readable(path),
         {:ok, hidden} <- hidden(Map.get(params, "hidden", false)),
         {:ok, projector} <- projector() do
      {:ok, %{"path" => path, "hidden" => hidden, "projector" => projector}}
    end
  end

  def validate(_params), do: {:error, "drawing: path is required (a STEP file)"}

  defp step(path) do
    cond do
      Path.type(path) != :absolute -> {:error, "drawing: path must be absolute, got #{path}"}
      String.downcase(Path.extname(path)) in ~w(.step .stp) -> :ok
      true -> {:error, "drawing: not a STEP file (.step, .stp): #{path}"}
    end
  end

  defp readable(path) do
    case File.stat(path) do
      {:ok, %File.Stat{type: :regular, size: size}} when size > 0 and size <= @max_bytes -> :ok
      {:ok, %File.Stat{type: :regular}} -> {:error, "drawing: #{path} is empty or over 500 MB"}
      {:ok, %File.Stat{}} -> {:error, "drawing: not a regular file: #{path}"}
      {:error, reason} -> {:error, "drawing: cannot read #{path}: #{:file.format_error(reason)}"}
    end
  end

  defp hidden(value) when is_boolean(value), do: {:ok, value}
  defp hidden(value), do: {:error, "drawing: hidden must be true or false, got #{inspect(value)}"}

  defp projector do
    with {:error, reason} <- OCCT.runner("step_views.py"), do: {:error, "drawing: " <> reason}
  end

  defp only_keys(params) do
    case Map.keys(params) -- @keys do
      [] -> :ok
      extra -> {:error, "drawing: unknown parameters #{Enum.map_join(extra, ", ", &inspect/1)}"}
    end
  end
end
