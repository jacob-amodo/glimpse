defmodule Glimpse.Kinds.Model do
  @moduledoc """
  Model glimpse: a 3D part from an STL or STEP file on the frosted panel,
  with its name in the top left and small stats in the bottom left (size,
  volume, surface area, solids, triangles). Drag to rotate, scroll or pinch
  to zoom; a right-drag moves the window.

  STL is read by the helper. STEP is first meshed by
  `priv/scripts/step_mesh.py` (OpenCASCADE, the `cadquery-ocp-novtk` wheel,
  run with `uv` on Python 3.12, which fetches it on first use), behind a
  loading overlay; its volume, area and solid count come from the solid
  model. Units are millimetres (STL has none; it is taken as mm).

  Parameters (string keys):

    * `"path"` (required): absolute path to a `.stl`, `.step` or `.stp` file.
    * `"spin"`: `true` to turn slowly on a turntable; default `false`.

  Content sent to the helper: `"path"`, `"name"` (the file name without
  extension), `"format"` (`"stl"` or `"step"`), `"spin"`, and for STEP
  `"mesher"`: `%{"uv" => path, "script" => path}`.

  ## Actions

    * `view NAME`: `{"cmd": "view", "view": NAME}`; looks from `iso`, `front`,
      `back`, `left`, `right`, `top` or `bottom` (Z up, front looks along +Y),
      fitting the part.
    * `spin [--stop]`: `{"cmd": "spin", "on": bool}`; turntable on or off.
  """

  @behaviour Glimpse

  alias Glimpse.Paths

  @keys ~w(path spin)
  @views ~w(iso front back left right top bottom)
  @formats %{".stl" => "stl", ".step" => "step", ".stp" => "step"}
  @max_bytes 500_000_000

  @impl true
  def name, do: "model"

  @impl true
  def description,
    do:
      "Shows a 3D part from an STL or STEP file: drag to rotate, scroll to zoom, with its " <>
        "name and stats (size, volume, area, triangles). Claude can turn it to a view or spin it."

  @impl true
  def tags,
    do:
      ~w(model 3d stl step stp cad part mesh solid print render object geometry mechanical enclosure)

  @impl true
  def helper, do: "model-glimpse"

  @impl true
  def cli_args, do: [{"path", :path}]

  @impl true
  def cli_switches, do: [spin: :boolean]

  @impl true
  def actions, do: [{"view", [{"view", :string}], []}, {"spin", [], [stop: :boolean]}]

  @impl true
  def act("view", %{"view" => view} = params, _content) when map_size(params) == 1 do
    if view in @views,
      do: {:ok, %{"cmd" => "view", "view" => view}, %{"view" => view}},
      else: {:error, "model: view is one of #{Enum.join(@views, ", ")}, got #{inspect(view)}"}
  end

  def act("view", _params, _content),
    do: {:error, "model: view needs a view: #{Enum.join(@views, ", ")}"}

  def act("spin", params, _content) do
    case params do
      %{"stop" => stop} when is_boolean(stop) and map_size(params) == 1 ->
        {:ok, %{"cmd" => "spin", "on" => not stop}, %{"spinning" => not stop}}

      empty when empty == %{} ->
        {:ok, %{"cmd" => "spin", "on" => true}, %{"spinning" => true}}

      _other ->
        {:error, "model: spin takes only --stop"}
    end
  end

  def act(action, _params, _content), do: {:error, "model: unknown action #{inspect(action)}"}

  @impl true
  def validate(%{"path" => path} = params) when is_binary(path) do
    with :ok <- only_keys(params),
         {:ok, format} <- format(path),
         :ok <- readable(path),
         {:ok, spin} <- spin(Map.get(params, "spin", false)),
         {:ok, mesher} <- mesher(format) do
      content = %{
        "path" => path,
        "name" => Path.basename(path, Path.extname(path)),
        "format" => format,
        "spin" => spin
      }

      {:ok, if(mesher, do: Map.put(content, "mesher", mesher), else: content)}
    end
  end

  def validate(_params), do: {:error, "model: path is required (an STL or STEP file)"}

  defp format(path) do
    cond do
      Path.type(path) != :absolute ->
        {:error, "model: path must be absolute, got #{path}"}

      format = @formats[String.downcase(Path.extname(path))] ->
        {:ok, format}

      true ->
        {:error, "model: not an STL or STEP file (.stl, .step, .stp): #{path}"}
    end
  end

  defp readable(path) do
    case File.stat(path) do
      {:ok, %File.Stat{type: :regular, size: size}} when size > 0 and size <= @max_bytes -> :ok
      {:ok, %File.Stat{type: :regular}} -> {:error, "model: #{path} is empty or over 500 MB"}
      {:ok, %File.Stat{}} -> {:error, "model: not a regular file: #{path}"}
      {:error, reason} -> {:error, "model: cannot read #{path}: #{:file.format_error(reason)}"}
    end
  end

  defp spin(value) when is_boolean(value), do: {:ok, value}
  defp spin(value), do: {:error, "model: spin must be true or false, got #{inspect(value)}"}

  defp mesher("stl"), do: {:ok, nil}

  defp mesher("step") do
    case Paths.executable("uv") do
      nil ->
        {:error,
         "model: STEP files need uv (to run OpenCASCADE), not found in PATH or ~/.local/bin"}

      uv ->
        {:ok,
         %{"uv" => uv, "script" => Application.app_dir(:glimpse, "priv/scripts/step_mesh.py")}}
    end
  end

  defp only_keys(params) do
    case Map.keys(params) -- @keys do
      [] -> :ok
      extra -> {:error, "model: unknown parameters #{Enum.map_join(extra, ", ", &inspect/1)}"}
    end
  end
end
