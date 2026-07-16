defmodule AgentAvatar.Terminal.ITerm do
  @moduledoc false
  require Logger

  alias AgentAvatar.MacTransparency

  @select_session_script """
  on run argv
    set targetSessionId to item 1 of argv

    tell application "iTerm2"
      repeat with terminalWindow in windows
        repeat with terminalTab in tabs of terminalWindow
          repeat with terminalSession in sessions of terminalTab
            if (unique ID of terminalSession as text) is targetSessionId then
              tell terminalSession to select
              tell terminalTab to select
              tell terminalWindow to select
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

  def reveal_url(session_id) do
    {:ok, "iterm2:///reveal?sessionid=#{URI.encode_www_form(session_id)}"}
  end

  def reveal(session_id) do
    with {:ok, _url} <- reveal_url(session_id) do
      Task.Supervisor.start_child(AgentAvatar.TaskSupervisor, fn ->
        select_window_and_tab(session_id)
        MacTransparency.activate_iterm()
        Process.sleep(80)
        select_window_and_tab(session_id)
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
  def select_window_and_tab(session_id) do
    case session_uuid(session_id) do
      nil ->
        :ok

      uuid ->
        case System.cmd("/usr/bin/osascript", ["-e", @select_session_script, uuid],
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
