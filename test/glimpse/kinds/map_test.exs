defmodule Glimpse.Kinds.MapTest do
  use ExUnit.Case, async: true

  alias Glimpse.Kinds.Map, as: MapKind

  doctest MapKind

  test "metadata" do
    assert MapKind.name() == "map"
    assert MapKind.helper() == "map-glimpse"
    assert :ok = Glimpse.Kinds.check(MapKind)
  end

  test "validate: a place with the default camera" do
    assert MapKind.validate(%{"place" => "Dearing House"}) ==
             {:ok,
              %{
                "target" => %{"place" => "Dearing House"},
                "label" => "Dearing House",
                "pitch" => 60,
                "heading" => 0,
                "distance" => 1200,
                "orbit" => false
              }}
  end

  test "validate: coordinates and camera options" do
    assert {:ok, content} =
             MapKind.validate(%{
               "place" => "-33.857,151.215",
               "pitch" => 45,
               "heading" => 370,
               "distance" => 500,
               "orbit" => true
             })

    assert content["target"] == %{"lat" => -33.857, "lon" => 151.215}
    assert content["label"] == "33.8570° S, 151.2150° E"
    assert %{"pitch" => 45, "heading" => 10.0, "distance" => 500, "orbit" => true} = content
  end

  test "validate: errors" do
    assert {:error, "map: place is required" <> _} = MapKind.validate(%{})
    assert {:error, "map: place is empty"} = MapKind.validate(%{"place" => " "})

    assert {:error, "map: pitch must be" <> _} =
             MapKind.validate(%{"place" => "x", "pitch" => 85})

    assert {:error, "map: distance must be" <> _} =
             MapKind.validate(%{"place" => "x", "distance" => 1})

    assert {:error, "map: coordinates out of range" <> _} = MapKind.validate(%{"place" => "91,0"})

    assert {:error, "map: unknown parameters \"zoom\""} =
             MapKind.validate(%{"place" => "x", "zoom" => 1})
  end

  test "fly, view and orbit" do
    assert MapKind.act("fly", %{"place" => "Paris", "distance" => 800}, %{}) ==
             {:ok,
              %{
                "cmd" => "fly",
                "target" => %{"place" => "Paris"},
                "label" => "Paris",
                "distance" => 800
              }, %{"flying_to" => "Paris"}}

    assert MapKind.act("view", %{"heading" => 90}, %{}) ==
             {:ok, %{"cmd" => "view", "heading" => 90.0}, %{"heading" => 90.0}}

    assert {:error, _} = MapKind.act("view", %{}, %{})
    assert {:ok, %{"cmd" => "orbit", "speed" => 6}, _} = MapKind.act("orbit", %{}, %{})

    assert {:ok, %{"cmd" => "orbit", "speed" => 0}, _} =
             MapKind.act("orbit", %{"stop" => true}, %{})

    assert {:error, _} = MapKind.act("orbit", %{"speed" => 200}, %{})
  end

  test "pin, route and clear" do
    assert MapKind.act("pin", %{"place" => "51.5,0"}, %{}) ==
             {:ok,
              %{
                "cmd" => "pin",
                "target" => %{"lat" => 51.5, "lon" => 0.0},
                "label" => "51.5000° N, 0.0000° E"
              }, %{"pinned" => "51.5000° N, 0.0000° E"}}

    assert {:ok, %{"label" => "Office"}, _} =
             MapKind.act("pin", %{"place" => "x", "label" => "Office"}, %{})

    assert MapKind.act(
             "route",
             %{"from" => "A", "to" => "B", "via" => "C; D", "by" => "drive"},
             %{}
           ) ==
             {:ok,
              %{
                "cmd" => "route",
                "by" => "drive",
                "stops" => [
                  %{"place" => "A"},
                  %{"place" => "C"},
                  %{"place" => "D"},
                  %{"place" => "B"}
                ]
              }, %{"route" => "drive", "stops" => ["A", "C", "D", "B"]}}

    assert {:ok, %{"cmd" => "route", "points" => [[51.5, -0.1], [51.6, -0.2]]}, _} =
             MapKind.act("route", %{"path" => "51.5,-0.1; 51.6,-0.2"}, %{})

    assert {:error, "map: a path needs at least two points"} =
             MapKind.act("route", %{"path" => "1,2"}, %{})

    assert {:error, "map: --by must be" <> _} =
             MapKind.act("route", %{"from" => "A", "to" => "B", "by" => "fly"}, %{})

    assert {:error, "map: route takes" <> _} = MapKind.act("route", %{"from" => "A"}, %{})

    assert MapKind.act("highlight", %{"place" => "Dearing House"}, %{}) ==
             {:ok,
              %{
                "cmd" => "highlight",
                "target" => %{"place" => "Dearing House"},
                "label" => "Dearing House"
              }, %{"highlighted" => "Dearing House"}}

    assert {:error, "map: highlight needs a place"} = MapKind.act("highlight", %{}, %{})
    assert MapKind.act("clear", %{}, %{}) == {:ok, %{"cmd" => "clear"}, %{"cleared" => true}}
    assert {:error, "map: unknown action \"zoom\""} = MapKind.act("zoom", %{}, %{})
  end
end
