defmodule Mix.Tasks.Compile.Swift do
  @shortdoc "Builds the native Swift window helpers"
  @moduledoc """
  Mix compiler that builds each helper listed in the project's `:swift_helpers`
  (`[{executable_name, source_folder}]`) into `priv/native/bin/`, compiling the
  folder's `.swift` files together with `native/Shared`. A helper is rebuilt
  only when one of its sources is newer than the executable. Needs `swiftc`
  (Xcode Command Line Tools).

  A folder's `Info.plist`, if it has one, is embedded in the executable (its
  `__TEXT,__info_plist` section), for privacy prompts such as the
  microphone's, which macOS refuses without a usage description.
  """

  use Mix.Task.Compiler

  @shared_dir "native/Shared"
  @out_dir "priv/native/bin"
  @swiftc_flags ~w(-O -swift-version 5 -warnings-as-errors)

  @impl true
  def run(_args) do
    helpers = Mix.Project.config() |> Keyword.get(:swift_helpers, [])
    File.mkdir_p!(@out_dir)

    results = Enum.map(helpers, fn {name, dir} -> build(name, dir) end)

    cond do
      Enum.any?(results, &match?({:error, _}, &1)) ->
        {:error, for({:error, diagnostic} <- results, do: diagnostic)}

      Enum.member?(results, :ok) ->
        {:ok, []}

      true ->
        {:noop, []}
    end
  end

  defp build(name, dir) do
    sources =
      Path.wildcard(Path.join(dir, "*.swift")) ++ Path.wildcard(Path.join(@shared_dir, "*.swift"))

    plist = Path.join(dir, "Info.plist")
    plists = if File.exists?(plist), do: [plist], else: []
    out = Path.join(@out_dir, name)

    if Mix.Utils.stale?(sources ++ plists, [out]) do
      Mix.shell().info("Compiling Swift helper #{name}")

      embed =
        Enum.flat_map(
          plists,
          &~w(-Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker #{&1})
        )

      {output, status} =
        System.cmd("swiftc", @swiftc_flags ++ embed ++ ["-o", out | sources],
          stderr_to_stdout: true
        )

      if status == 0, do: :ok, else: {:error, diagnostic(name, dir, output)}
    else
      :noop
    end
  end

  defp diagnostic(name, dir, output) do
    Mix.shell().error(output)

    %Mix.Task.Compiler.Diagnostic{
      compiler_name: "swift",
      file: Path.expand(dir),
      position: 0,
      message: "swiftc failed to build #{name}",
      severity: :error
    }
  end
end
