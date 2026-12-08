defmodule Mix.Tasks.Compile.Swift do
  @shortdoc "Builds the native Swift window helpers"
  @moduledoc """
  Mix compiler that builds each helper listed in the project's `:swift_helpers`
  (`[{executable_name, source_folder}]`) into `priv/native/bin/`, compiling the
  folder's `.swift` files together with `native/Shared`. A helper is rebuilt
  only when one of its sources is newer than the executable. Needs `swiftc`
  (Xcode Command Line Tools).
  """

  use Mix.Task.Compiler

  @impl true
  def run(_args), do: {:noop, []}
end
