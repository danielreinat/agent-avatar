defmodule AgentAvatar.Terminal.ITerm do
  @moduledoc false

  def reveal_url(nil), do: {:error, :missing_session}
  def reveal_url(""), do: {:error, :missing_session}

  def reveal_url(session_id) do
    {:ok, "iterm2:///reveal?sessionid=#{URI.encode_www_form(session_id)}"}
  end

  def reveal(session_id) do
    with {:ok, url} <- reveal_url(session_id) do
      Task.Supervisor.start_child(AgentAvatar.TaskSupervisor, fn ->
        System.cmd("/usr/bin/open", [url], stderr_to_stdout: true)
      end)

      :ok
    end
  end
end
