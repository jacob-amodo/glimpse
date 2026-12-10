defmodule Glimpse.Secrets.Keychain do
  @moduledoc """
  Secrets in the user's login Keychain, as generic passwords with service
  `com.amodo.glimpse`, through `/usr/bin/security`. The secret is written on
  security's stdin (its interactive mode, which runs until end of input, so
  `head -n 1` passes it one line), never as a command-line argument or a
  file, and read from its stdout. Items it creates trust `security` itself, so
  reading them never prompts.
  """

  @behaviour Glimpse.Secrets

  @service "com.amodo.glimpse"
  @security "/usr/bin/security"
  # Characters that need no quoting in security's interactive mode. OAuth
  # tokens use only these.
  @safe ~r/\A[A-Za-z0-9._~\/+=-]+\z/
  @not_found 44

  @impl true
  def get(name) do
    case System.cmd(@security, ["find-generic-password", "-s", @service, "-a", name, "-w"],
           stderr_to_stdout: true
         ) do
      {output, 0} ->
        {:ok, String.trim_trailing(output, "\n")}

      {_output, @not_found} ->
        :not_found

      {_output, status} ->
        {:error, "keychain: reading #{name} failed (security exited #{status})"}
    end
  end

  @impl true
  def put(name, secret) do
    if name =~ @safe and secret =~ @safe do
      run_interactive("add-generic-password -U -s #{@service} -a #{name} -w #{secret}\n")

      case get(name) do
        {:ok, ^secret} -> :ok
        _other -> {:error, "keychain: storing #{name} failed"}
      end
    else
      {:error, "keychain: #{name} has characters the keychain store doesn't accept"}
    end
  end

  @impl true
  def delete(name) do
    case System.cmd(@security, ["delete-generic-password", "-s", @service, "-a", name],
           stderr_to_stdout: true
         ) do
      {_output, status} when status in [0, @not_found] ->
        :ok

      {_output, status} ->
        {:error, "keychain: deleting #{name} failed (security exited #{status})"}
    end
  end

  # Runs one `security -i` command line; waits for it to finish.
  defp run_interactive(line) do
    port =
      Port.open({:spawn_executable, "/bin/sh"}, [
        :binary,
        :exit_status,
        args: ["-c", "/usr/bin/head -n 1 | #{@security} -i"]
      ])

    true = Port.command(port, line)
    await_exit(port)
  end

  defp await_exit(port) do
    receive do
      {^port, {:exit_status, _status}} -> :ok
      {^port, {:data, _prompt}} -> await_exit(port)
    after
      10_000 ->
        Port.close(port)
        :ok
    end
  end
end
