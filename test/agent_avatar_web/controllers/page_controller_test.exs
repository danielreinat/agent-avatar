defmodule AgentAvatarWeb.PageControllerTest do
  use AgentAvatarWeb.ConnCase

  test "GET /", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, "#avatar-app")
    assert has_element?(view, "#provider-codex")
    assert has_element?(view, "#provider-claude")
    assert has_element?(view, "#audio-toggle")
  end
end
