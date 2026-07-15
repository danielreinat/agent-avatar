defmodule AgentAvatar.DisplayStateTest do
  use ExUnit.Case, async: true

  alias AgentAvatar.DisplayState

  test "shows providers without an active session as sleeping" do
    assert DisplayState.kind(nil, nil, ~U[2026-07-15 14:30:00Z]) == "sleeping"
  end

  test "settles completed visual states into sleep after inactivity" do
    now = ~U[2026-07-15 14:30:00Z]
    session = %{unread: false, updated_at: DateTime.add(now, -46, :second)}

    assert DisplayState.kind(%{kind: "agent_finished"}, session, now) == "sleeping"
    assert DisplayState.kind(%{kind: "completed"}, session, now) == "sleeping"
  end

  test "keeps unread notices awake" do
    now = ~U[2026-07-15 14:30:00Z]
    session = %{unread: true, updated_at: DateTime.add(now, -120, :second)}

    assert DisplayState.kind(%{kind: "completed"}, session, now) == "completed"
  end

  test "keeps working states active regardless of elapsed time" do
    now = ~U[2026-07-15 14:30:00Z]
    session = %{unread: false, updated_at: DateTime.add(now, -600, :second)}

    assert DisplayState.kind(%{kind: "working"}, session, now) == "working"
  end
end
