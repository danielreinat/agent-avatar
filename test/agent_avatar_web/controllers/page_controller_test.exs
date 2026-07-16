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
    assert has_element?(codex, "#usage-codex .usage-track")
    refute has_element?(codex, "#usage-codex .usage-copy")
    refute has_element?(codex, "#provider-claude")
    refute has_element?(codex, "#audio-toggle")

    {:ok, claude, _html} = live(conn, ~p"/?provider=claude")
    assert has_element?(claude, "#provider-claude")
    assert has_element?(claude, ".provider-claude.state-sleeping")
    assert has_element?(claude, "#usage-claude .usage-track")
    refute has_element?(claude, "#usage-claude .usage-copy")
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

  test "shows concurrent sessions and advances their pending notices independently", %{conn: conn} do
    for {session_id, iterm_session_id, cwd} <- [
          {"claude-one", "w0t0p0:ONE", "/tmp/project-one"},
          {"claude-two", "w0t0p1:TWO", "/tmp/project-two"}
        ] do
      Tracker.ingest("claude", iterm_session_id, %{
        "hook_event_name" => "Stop",
        "session_id" => session_id,
        "cwd" => cwd
      })
    end

    state = Tracker.snapshot()
    {:ok, claude, _html} = live(conn, ~p"/?provider=claude")

    assert has_element?(claude, ".session-count", "2")
    assert has_element?(claude, ".bubble-source", "1/2")
    assert has_element?(claude, ".speech-bubble .bubble-action", "quedan 2 avisos")

    claude |> element(".session-count") |> render_click()
    assert has_element?(claude, ".bubble-source", "2/2")

    first_event = state.sessions[{"claude", "claude-one"}].event
    assert :ok = Tracker.acknowledge(first_event.id)

    assert has_element?(claude, ".session-count", "2")
    refute has_element?(claude, ".speech-bubble .bubble-action", "quedan 2 avisos")
    assert has_element?(claude, ".speech-bubble")
  end

  for provider <- ~w(claude codex) do
    test "defaults to the first working #{provider} session", %{conn: conn} do
      provider = unquote(provider)
      provider_name = if provider == "claude", do: "Claude", else: "Codex"

      Tracker.ingest(provider, "w0t0p0:DONE", %{
        "hook_event_name" => "Stop",
        "session_id" => "#{provider}-completed",
        "cwd" => "/tmp/completed-project"
      })

      Tracker.ingest(provider, "w0t0p1:WORKING", %{
        "hook_event_name" => "UserPromptSubmit",
        "session_id" => "#{provider}-working",
        "cwd" => "/tmp/working-project"
      })

      Tracker.snapshot()
      {:ok, avatar, _html} = live(conn, "/?provider=#{provider}")

      assert has_element?(avatar, ".provider-#{provider}.state-working")
      assert has_element?(avatar, ".speech-bubble", "#{provider_name} está trabajando")
      assert has_element?(avatar, ".bubble-source", "2/2")
    end
  end
end
