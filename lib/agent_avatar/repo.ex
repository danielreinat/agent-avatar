defmodule AgentAvatar.Repo do
  use Ecto.Repo,
    otp_app: :agent_avatar,
    adapter: Ecto.Adapters.SQLite3
end
