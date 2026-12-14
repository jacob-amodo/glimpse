defmodule Glimpse.Kinds.Map do
  @moduledoc """
  Map glimpse: a place on a 3D map (Apple Maps, through MapKit), seen at an
  angle with buildings as simple blocks, in the dark house look.

  Parameters:

    * `"place"` (required): a place to search for ("King's Cross, London",
      an address) or coordinates `"LAT,LON"` in degrees. Names are searched
      with MapKit, then OpenStreetMap's Nominatim if MapKit's best match has
      another name (MapKit knows few buildings by name).
    * `"pitch"`: degrees from straight down, 0 to 80 (default 60).
    * `"heading"`: compass degrees the camera faces (default 0, north).
    * `"distance"`: metres from the camera to the place, 50 to 40 000 000
      (default 1200).
    * `"orbit"`: `true` to circle the place slowly.

  Content sent to the helper: `"target"` (`%{"place" => text}` or
  `%{"lat" => .., "lon" => ..}`), `"label"`, `"pitch"`, `"heading"`,
  `"distance"` and `"orbit"`.

  Actions and their helper commands:

    * `fly PLACE [--pitch --heading --distance]`: `{"cmd": "fly", "target",
      "label", camera fields given}`; the camera moves there.
    * `view [--pitch --heading --distance]`: `{"cmd": "view", ...}`; turns or
      tilts the camera where it is.
    * `orbit [--speed DEG_PER_S] [--stop]`: `{"cmd": "orbit", "speed": s}`,
      speed 0 to stop (default 6; negative goes the other way).
    * `pin PLACE [--label TEXT]`: `{"cmd": "pin", "target", "label"}`.
    * `route --from A --to B [--via "C; D"] [--by walk|cycle|drive]`: directions
      along streets, `{"cmd": "route", "stops": [target, ...], "by": ...}`;
      or `route --path "LAT,LON; LAT,LON; ..."`: a line through the points,
      `{"cmd": "route", "points": [[lat, lon], ...]}`. The view fits the route.
    * `highlight PLACE [--label TEXT]`: `{"cmd": "highlight", "target",
      "label"}`; draws the building there as a translucent blue block (its
      outline and height from OpenStreetMap's Nominatim, so the helper sends
      the place's coordinates there) and flies to it.
    * `clear`: `{"cmd": "clear"}` removes pins, routes and highlights.
  """

  @behaviour Glimpse

  @keys ~w(place pitch heading distance orbit)
  @camera ~w(pitch heading distance)
  @coordinates ~r/^\s*(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)\s*$/

  @impl true
  def name, do: "map"

  @impl true
  def description,
    do:
      "Shows a place on a 3D map (Apple Maps) seen at an angle, buildings as simple blocks, " <>
        "optionally circling it; Claude can fly to places, add pins and draw routes. Use for " <>
        "locations, addresses, sites, neighbourhoods, directions and journeys."

  @impl true
  def tags,
    do:
      ~w(map maps place location address site city street area building buildings 3d coordinates geography route routes directions journey walk drive pin)

  @impl true
  def helper, do: "map-glimpse"

  @impl true
  def cli_args, do: [{"place", :string}]

  @impl true
  def cli_switches, do: [pitch: :float, heading: :float, distance: :float, orbit: :boolean]

  @impl true
  def actions,
    do: [
      {"fly", [{"place", :string}], camera_switches()},
      {"view", [], camera_switches()},
      {"orbit", [], [speed: :float, stop: :boolean]},
      {"pin", [{"place", :string}], [label: :string]},
      {"highlight", [{"place", :string}], [label: :string]},
      {"route", [], [from: :string, to: :string, via: :string, by: :string, path: :string]},
      {"clear", [], []}
    ]

  defp camera_switches, do: [pitch: :float, heading: :float, distance: :float]

  @impl true
  def validate(%{"place" => place} = params) when is_binary(place) do
    with :ok <- only_keys(params, @keys),
         {:ok, target, label} <- target(place),
         {:ok, camera} <- camera(params),
         {:ok, orbit} <- orbit_flag(Map.get(params, "orbit", false)) do
      {:ok,
       Map.merge(
         %{"pitch" => 60, "heading" => 0, "distance" => 1200},
         camera
       )
       |> Map.merge(%{"target" => target, "label" => label, "orbit" => orbit})}
    end
  end

  def validate(_params),
    do: {:error, "map: place is required (a place name, an address or \"LAT,LON\")"}

  @impl true
  def act("fly", %{"place" => place} = params, _content) when is_binary(place) do
    with :ok <- only_keys(params, ["place" | @camera]),
         {:ok, target, label} <- target(place),
         {:ok, camera} <- camera(params) do
      {:ok, Map.merge(%{"cmd" => "fly", "target" => target, "label" => label}, camera),
       %{"flying_to" => label}}
    end
  end

  def act("fly", _params, _content), do: {:error, "map: fly needs a place"}

  def act("view", params, _content) do
    with :ok <- only_keys(params, @camera),
         {:ok, camera} <- camera(params) do
      if camera == %{},
        do: {:error, "map: view takes --pitch, --heading or --distance"},
        else: {:ok, Map.put(camera, "cmd", "view"), camera}
    end
  end

  def act("orbit", params, _content) do
    with :ok <- only_keys(params, ~w(speed stop)) do
      case params do
        %{"stop" => true} ->
          {:ok, %{"cmd" => "orbit", "speed" => 0}, %{"orbiting" => false}}

        %{"speed" => speed} when is_number(speed) and abs(speed) <= 90 ->
          {:ok, %{"cmd" => "orbit", "speed" => speed},
           %{"orbiting" => speed != 0, "speed" => speed}}

        %{"speed" => speed} ->
          {:error, "map: orbit speed must be -90 to 90 degrees a second, got #{inspect(speed)}"}

        _default ->
          {:ok, %{"cmd" => "orbit", "speed" => 6}, %{"orbiting" => true, "speed" => 6}}
      end
    end
  end

  def act(action, %{"place" => place} = params, _content)
      when action in ["pin", "highlight"] and is_binary(place) do
    label = Map.get(params, "label")

    with :ok <- only_keys(params, ~w(place label)),
         {:ok, target, default_label} <- target(place) do
      label = if is_binary(label) and label != "", do: label, else: default_label
      result = if action == "pin", do: %{"pinned" => label}, else: %{"highlighted" => label}
      {:ok, %{"cmd" => action, "target" => target, "label" => label}, result}
    end
  end

  def act(action, _params, _content) when action in ["pin", "highlight"],
    do: {:error, "map: #{action} needs a place"}

  def act("route", %{"path" => path} = params, _content) when is_binary(path) do
    with :ok <- only_keys(params, ["path"]),
         {:ok, points} <- path_points(path) do
      {:ok, %{"cmd" => "route", "points" => points},
       %{"route" => "path", "points" => length(points)}}
    end
  end

  def act("route", %{"from" => from, "to" => to} = params, _content)
      when is_binary(from) and is_binary(to) do
    via = params |> Map.get("via", "") |> split_list()
    by = Map.get(params, "by", "walk")

    with :ok <- only_keys(params, ~w(from to via by)),
         :ok <- travel_mode(by),
         {:ok, stops} <- targets([from | via] ++ [to]) do
      labels = Enum.map(stops, &elem(&1, 1))

      {:ok, %{"cmd" => "route", "stops" => Enum.map(stops, &elem(&1, 0)), "by" => by},
       %{"route" => by, "stops" => labels}}
    end
  end

  def act("route", _params, _content),
    do:
      {:error,
       "map: route takes --from A --to B (and --via, --by walk|cycle|drive), or --path \"LAT,LON; ...\""}

  def act("clear", params, _content) do
    with :ok <- only_keys(params, []), do: {:ok, %{"cmd" => "clear"}, %{"cleared" => true}}
  end

  def act(action, _params, _content), do: {:error, "map: unknown action #{inspect(action)}"}

  @doc """
  A place or `"LAT,LON"` as a helper target, with a label for it.

      iex> Glimpse.Kinds.Map.target("51.53, -0.124")
      {:ok, %{"lat" => 51.53, "lon" => -0.124}, "51.5300° N, 0.1240° W"}

      iex> Glimpse.Kinds.Map.target(" King's Cross ")
      {:ok, %{"place" => "King's Cross"}, "King's Cross"}
  """
  @spec target(String.t()) :: {:ok, map(), String.t()} | {:error, String.t()}
  def target(text) do
    case Regex.run(@coordinates, text) do
      [_all, lat, lon] -> coordinates(number(lat), number(lon))
      nil -> place(String.trim(text))
    end
  end

  defp place(""), do: {:error, "map: place is empty"}
  defp place(place), do: {:ok, %{"place" => place}, place}

  defp coordinates(lat, lon) when abs(lat) <= 90 and abs(lon) <= 180 do
    label =
      "#{format(abs(lat))}° #{if lat < 0, do: "S", else: "N"}, " <>
        "#{format(abs(lon))}° #{if lon < 0, do: "W", else: "E"}"

    {:ok, %{"lat" => lat, "lon" => lon}, label}
  end

  defp coordinates(lat, lon),
    do: {:error, "map: coordinates out of range: #{lat}, #{lon} (latitude ±90, longitude ±180)"}

  defp number(text) do
    case Float.parse(text) do
      {value, ""} -> value
      _other -> String.to_integer(text) * 1.0
    end
  end

  defp format(value), do: :erlang.float_to_binary(value * 1.0, decimals: 4)

  defp targets(places) do
    Enum.reduce_while(places, {:ok, []}, fn place, {:ok, acc} ->
      case target(place) do
        {:ok, target, label} -> {:cont, {:ok, acc ++ [{target, label}]}}
        {:error, message} -> {:halt, {:error, message}}
      end
    end)
  end

  defp path_points(path) do
    points =
      path
      |> split_list()
      |> Enum.map(&Regex.run(@coordinates, &1))

    cond do
      Enum.any?(points, &is_nil/1) ->
        {:error, "map: path must be \"LAT,LON; LAT,LON; ...\""}

      length(points) < 2 ->
        {:error, "map: a path needs at least two points"}

      true ->
        points
        |> Enum.map(fn [_all, lat, lon] -> coordinates(number(lat), number(lon)) end)
        |> Enum.reduce_while({:ok, []}, fn
          {:ok, %{"lat" => lat, "lon" => lon}, _label}, {:ok, acc} ->
            {:cont, {:ok, acc ++ [[lat, lon]]}}

          {:error, message}, _acc ->
            {:halt, {:error, message}}
        end)
    end
  end

  defp split_list(text),
    do: text |> String.split(";") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))

  defp travel_mode(by) when by in ["walk", "cycle", "drive"], do: :ok
  defp travel_mode(by), do: {:error, "map: --by must be walk, cycle or drive, got #{inspect(by)}"}

  # The camera fields given, checked.
  defp camera(params) do
    @camera
    |> Enum.filter(&Map.has_key?(params, &1))
    |> Enum.reduce_while({:ok, %{}}, fn key, {:ok, acc} ->
      case check(key, params[key]) do
        {:ok, value} -> {:cont, {:ok, Map.put(acc, key, value)}}
        {:error, message} -> {:halt, {:error, message}}
      end
    end)
  end

  defp check("pitch", value) when is_number(value) and value >= 0 and value <= 80,
    do: {:ok, value}

  defp check("heading", value) when is_number(value), do: {:ok, :math.fmod(value * 1.0, 360.0)}

  defp check("distance", value) when is_number(value) and value >= 50 and value <= 40_000_000,
    do: {:ok, value}

  defp check("pitch", value),
    do: {:error, "map: pitch must be 0 to 80 degrees, got #{inspect(value)}"}

  defp check("heading", value),
    do: {:error, "map: heading must be a number of degrees, got #{inspect(value)}"}

  defp check("distance", value),
    do: {:error, "map: distance must be 50 to 40000000 metres, got #{inspect(value)}"}

  defp orbit_flag(value) when is_boolean(value), do: {:ok, value}
  defp orbit_flag(value), do: {:error, "map: orbit must be true or false, got #{inspect(value)}"}

  defp only_keys(params, allowed) do
    case Map.keys(params) -- allowed do
      [] -> :ok
      extra -> {:error, "map: unknown parameters #{Enum.map_join(extra, ", ", &inspect/1)}"}
    end
  end
end
