defmodule AgentAvatar.Terminal.ITerm do
  @moduledoc false
  require Logger

  alias AgentAvatar.MacTransparency

  @select_session_script """
  on run argv
    set targetKind to item 1 of argv
    set targetValue to item 2 of argv

    tell application "iTerm2"
      repeat with terminalWindow in windows
        repeat with terminalTab in tabs of terminalWindow
          repeat with terminalSession in sessions of terminalTab
            set sessionMatches to false

            if targetKind is "tty" then
              if (tty of terminalSession as text) is targetValue then
                set sessionMatches to true
              end if
            else if targetKind is "uuid" then
              if (unique ID of terminalSession as text) is targetValue then
                set sessionMatches to true
              end if
            end if

            if sessionMatches then
              -- Selecting a tab or window can restore its previously focused
              -- split pane. Select from the outside in and leave the exact
              -- session as the final selection.
              select terminalWindow
              select terminalTab
              select terminalSession
              activate
              return "selected"
            end if
          end repeat
        end repeat
      end repeat

      activate
    end tell

    return "missing"
  end run
  """

  def reveal_url(nil), do: {:error, :missing_session}
  def reveal_url(""), do: {:error, :missing_session}
  def reveal_url("tty:" <> _), do: {:error, :unsupported_reference}

  def reveal_url(session_id) do
    {:ok, "iterm2:///reveal?sessionid=#{URI.encode_www_form(session_id)}"}
  end

  def reveal(session_id) do
    with {:ok, _target} <- session_target(session_id) do
      Task.Supervisor.start_child(AgentAvatar.TaskSupervisor, fn ->
        case select_window_and_tab(session_id) do
          :ok -> :ok
          {:error, _reason} -> reveal_legacy_reference(session_id)
        end
      end)

      :ok
    end
  end

  def activate do
    MacTransparency.activate_iterm()
    :ok
  end

  @doc false
  def session_uuid(session_id) when is_binary(session_id) do
    session_id
    |> String.split(":")
    |> List.last()
    |> case do
      "" -> nil
      uuid -> uuid
    end
  end

  def session_uuid(_), do: nil

  @doc false
  def session_target("tty:" <> tty) do
    case String.trim(tty) do
      "/dev/" <> _ = path -> {:ok, {"tty", path}}
      _ -> {:error, :missing_session}
    end
  end

  def session_target(session_id) when is_binary(session_id) do
    case session_uuid(session_id) do
      nil -> {:error, :missing_session}
      uuid -> {:ok, {"uuid", uuid}}
    end
  end

  def session_target(_), do: {:error, :missing_session}

  @doc false
  def selection_script, do: @select_session_script

  defp reveal_legacy_reference("tty:" <> _), do: :ok

  defp reveal_legacy_reference(session_id) do
    with {:ok, url} <- reveal_url(session_id) do
      open_reveal_url(url)
    end
  end

  @doc false
  def open_reveal_url(url) when is_binary(url) do
    case System.cmd("/usr/bin/open", [url], stderr_to_stdout: true) do
      {_output, 0} ->
        :ok

      {output, status} ->
        Logger.warning(
          "Could not reveal the iTerm2 session URL (#{status}): #{String.trim(output)}"
        )

        {:error, :open_url}
    end
  end

  @doc false
  def select_window_and_tab(session_id) do
    case session_target(session_id) do
      {:error, :missing_session} ->
        {:error, :missing_session}

      {:ok, {target_kind, target_value}} ->
        case System.cmd(
               "/usr/bin/osascript",
               ["-e", @select_session_script, target_kind, target_value],
               stderr_to_stdout: true
             ) do
          {output, 0} ->
            if String.trim(output) == "selected" do
              :ok
            else
              Logger.debug("iTerm2 session was not found by AppleScript")
              {:error, :missing_session}
            end

          {output, status} ->
            Logger.warning(
              "Could not bring the iTerm2 window forward (#{status}): #{String.trim(output)}"
            )

            {:error, :applescript}
        end
    end
  end
end
