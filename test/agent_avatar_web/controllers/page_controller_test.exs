defmodule AgentAvatarWeb.PageControllerTest do
  use AgentAvatarWeb.ConnCase

  test "renders one independent provider per window", %{conn: conn} do
    {:ok, codex, _html} = live(conn, ~p"/?provider=codex")
    assert has_element?(codex, "#avatar-app")
    assert has_element?(codex, "#provider-codex")
    assert has_element?(codex, "#usage-codex", "Calculando")
    refute has_element?(codex, "#provider-claude")
    refute has_element?(codex, "#audio-toggle")

    {:ok, claude, _html} = live(conn, ~p"/?provider=claude")
    assert has_element?(claude, "#provider-claude")
    assert has_element?(claude, "#usage-claude", "Calculando")
    refute has_element?(claude, "#provider-codex")
  end
end
