defmodule AgentAvatarWeb.PageController do
  use AgentAvatarWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
