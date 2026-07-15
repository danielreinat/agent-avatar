defmodule AgentAvatar.EventNormalizerTest do
  use ExUnit.Case, async: true

  alias AgentAvatar.EventNormalizer

  test "normalizes permission requests without retaining secrets" do
    payload = %{
      "hook_event_name" => "PermissionRequest",
      "session_id" => "session-1",
      "permission_mode" => "default",
      "tool_name" => "Bash",
      "tool_input" => %{
        "command" => "API_TOKEN=very-secret curl --token abc123 https://example.com",
        "description" => "Access the network"
      }
    }

    event = EventNormalizer.normalize("codex", "w0t0p0:ABC", payload)

    assert event.kind == "needs_confirmation"
    assert event.severity == "warning"
    assert event.iterm_session_id == "w0t0p0:ABC"
    assert event.permission_mode == "default"
    assert event.detail =~ "API_TOKEN=[redacted]"
    assert event.detail =~ "--token [redacted]"
    refute event.detail =~ "very-secret"
    refute event.detail =~ "abc123"
  end

  test "maps subagent lifecycle independently from the provider" do
    payload = %{
      "hook_event_name" => "SubagentStart",
      "session_id" => "session-2",
      "agent_id" => "agent-1",
      "agent_type" => "explorer"
    }

    assert %{kind: "agent_started", agent_id: "agent-1", agent_type: "explorer"} =
             EventNormalizer.normalize("claude", "pane", payload)
  end

  test "labels Claude idle prompts as reminders instead of repeated completions" do
    payload = %{
      "hook_event_name" => "Notification",
      "notification_type" => "idle_prompt",
      "session_id" => "session-idle"
    }

    event = EventNormalizer.normalize("claude", "pane", payload)

    assert event.kind == "reminder"
    assert event.title == "Claude sigue esperando tu atención"
    assert event.detail =~ "Recordatorio"
  end
end
