defmodule AgentAvatarWeb.PageControllerTest do
  use AgentAvatarWeb.ConnCase

  alias AgentAvatar.Tracker

  setup do
    Tracker.clear_history()
    on_exit(fn -> Tracker.clear_history() end)
    :ok
  end

  test "renders one independent provider per window", %{conn: conn} do
    {:ok, codex, _html} = live(conn, ~p"/?provider=codex")
    assert has_element?(codex, "#avatar-app")
    assert has_element?(codex, "#provider-codex")
    assert has_element?(codex, ".provider-codex.state-sleeping")
    assert has_element?(codex, "#usage-codex", "Calculando")
    refute has_element?(codex, "#provider-claude")
    refute has_element?(codex, "#audio-toggle")

    {:ok, claude, _html} = live(conn, ~p"/?provider=claude")
    assert has_element?(claude, "#provider-claude")
    assert has_element?(claude, ".provider-claude.state-sleeping")
    assert has_element?(claude, "#usage-claude", "Calculando")
    refute has_element?(claude, "#provider-codex")
  end

  test "renders an idle prompt as a reminder", %{conn: conn} do
    payload = %{"hook_event_name" => "Stop", "session_id" => "claude-reminder"}
    Tracker.ingest("claude", "iterm-session", payload)

    reminder = %{
      "hook_event_name" => "Notification",
      "notification_type" => "idle_prompt",
      "session_id" => "claude-reminder"
    }

    Tracker.ingest("claude", "iterm-session", reminder)
    Tracker.snapshot()

    {:ok, claude, _html} = live(conn, ~p"/?provider=claude")
    assert has_element?(claude, ".speech-bubble .status-chip", "RECORDATORIO")
    assert has_element?(claude, ".speech-bubble", "Claude sigue esperando tu atención")
  end
end
