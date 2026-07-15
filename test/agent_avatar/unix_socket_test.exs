defmodule AgentAvatar.UnixSocketTest do
  use AgentAvatar.DataCase, async: false

  alias AgentAvatar.{Repo, Tracker}

  setup do
    Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})
    Tracker.clear_history()
    :ok
  end

  test "accepts a hook event over the local Unix socket" do
    path = Application.fetch_env!(:agent_avatar, :socket_path)
    wait_until(fn -> File.exists?(path) end)

    {:ok, socket} = :socket.open(:local, :stream, :default)
    :ok = :socket.connect(socket, %{family: :local, path: path})

    payload =
      Jason.encode!(%{
        "hook_event_name" => "Stop",
        "session_id" => "socket-session",
        "cwd" => "/tmp/socket-test"
      })

    :ok = :socket.send(socket, "codex\nw0t0p0:SOCKET\n" <> payload)
    :ok = :socket.shutdown(socket, :write)
    :ok = :socket.close(socket)

    wait_until(fn ->
      Enum.any?(Tracker.snapshot().history, &(&1.session_id == "socket-session"))
    end)

    event = Enum.find(Tracker.snapshot().history, &(&1.session_id == "socket-session"))
    assert event.kind == "completed"
    assert event.iterm_session_id == "w0t0p0:SOCKET"
  end

  test "accepts a sandbox-safe hook event from the file inbox" do
    inbox = Application.fetch_env!(:agent_avatar, :inbox_path)
    File.mkdir_p!(inbox)

    payload =
      Jason.encode!(%{
        "hook_event_name" => "UserPromptSubmit",
        "session_id" => "inbox-session",
        "cwd" => "/tmp/inbox-test"
      })

    temporary = Path.join(inbox, ".event-#{System.unique_integer([:positive])}")
    ready = temporary <> ".ready"
    File.write!(temporary, "codex\nw0t0p0:INBOX\n" <> payload)
    File.rename!(temporary, ready)

    wait_until(fn ->
      Enum.any?(Tracker.snapshot().history, &(&1.session_id == "inbox-session"))
    end)

    event = Enum.find(Tracker.snapshot().history, &(&1.session_id == "inbox-session"))
    assert event.kind == "working"
    assert event.iterm_session_id == "w0t0p0:INBOX"
  end

  defp wait_until(fun, attempts \\ 50)

  defp wait_until(fun, attempts) when attempts > 0 do
    if fun.() do
      :ok
    else
      Process.sleep(20)
      wait_until(fun, attempts - 1)
    end
  end

  defp wait_until(_fun, 0), do: flunk("condition did not become true")
end
