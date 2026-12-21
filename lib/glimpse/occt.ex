defmodule Glimpse.OCCT do
  @moduledoc """
  Python scripts in `priv/scripts` that read CAD files with OpenCASCADE (the
  `cadquery-ocp-novtk` wheel). Helpers run them with `uv run --python 3.12`,
  which fetches the wheel on first use (see `native/Shared/GlimpseOCCT.swift`).
  """

  alias Glimpse.Paths

  @doc """
  The runner a helper needs for `script` (a file name in `priv/scripts`):
  `%{"uv" => path, "script" => path}`, or an error when `uv` is not found.
  """
  @spec runner(String.t()) :: {:ok, %{String.t() => String.t()}} | {:error, String.t()}
  def runner(script) do
    case Paths.executable("uv") do
      nil ->
        {:error, "STEP files need uv (to run OpenCASCADE), not found in PATH or ~/.local/bin"}

      uv ->
        {:ok,
         %{
           "uv" => uv,
           "script" => Application.app_dir(:glimpse, Path.join("priv/scripts", script))
         }}
    end
  end
end
