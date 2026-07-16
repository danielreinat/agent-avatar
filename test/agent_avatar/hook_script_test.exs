defmodule AgentAvatar.HookScriptTest do
  use ExUnit.Case, async: true

  @script Path.expand("../../scripts/avatar-hook.sh", __DIR__)

  test "prefers the controlling TTY over a stale inherited iTerm session id" do
    inbox = temporary_inbox()

    run_hook(inbox,
      ITERM_SESSION_ID: "w0t0p0:STALE",
      AGENT_AVATAR_TTY: "/dev/ttys004"
    )

    assert [event] = File.ls!(inbox)
    assert ["codex", "tty:/dev/ttys004", json] = read_event(inbox, event)
    assert Jason.decode!(json)["session_id"] == "hook-test"
  end

  test "falls back to ITERM_SESSION_ID when no controlling TTY is available" do
    inbox = temporary_inbox()

    run_hook(inbox,
      ITERM_SESSION_ID: "w1t2p0:CURRENT",
      AGENT_AVATAR_TTY: "not-a-device"
    )

    assert [event] = File.ls!(inbox)
    assert ["codex", "w1t2p0:CURRENT", _json] = read_event(inbox, event)
  end

  defp run_hook(inbox, environment) do
    payload = Jason.encode!(%{"hook_event_name" => "Stop", "session_id" => "hook-test"})
    payload_path = inbox <> ".json"
    File.write!(payload_path, payload)
    on_exit(fn -> File.rm(payload_path) end)

    env =
      [{"AGENT_AVATAR_INBOX", inbox}, {"AGENT_AVATAR_SOCKET", "/missing/socket"}] ++
        Enum.map(environment, fn {key, value} -> {to_string(key), value} end)

    assert {_output, 0} =
             System.cmd(
               "/bin/sh",
               [
                 "-c",
                 ~s(exec "$1" codex < "$2"),
                 "agent-avatar-hook-test",
                 @script,
                 payload_path
               ],
               env: env
             )
  end

  defp temporary_inbox do
    path =
      Path.join(
        System.tmp_dir!(),
        "agent-avatar-hook-#{System.unique_integer([:positive, :monotonic])}"
      )

    on_exit(fn -> File.rm_rf!(path) end)
    path
  end

  defp read_event(inbox, event) do
    inbox
    |> Path.join(event)
    |> File.read!()
    |> String.split("\n", parts: 3)
  end
end
