defmodule AgentAvatar.Event do
  use Ecto.Schema
  import Ecto.Changeset

  @providers ~w(codex claude)

  schema "events" do
    field :provider, :string
    field :kind, :string
    field :severity, :string
    field :title, :string
    field :detail, :string
    field :session_id, :string
    field :turn_id, :string
    field :agent_id, :string
    field :agent_type, :string
    field :cwd, :string
    field :iterm_session_id, :string
    field :permission_mode, :string
    field :tool_name, :string
    field :metadata, :map, default: %{}
    field :acknowledged, :boolean, default: false
    field :occurred_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  @fields ~w(provider kind severity title detail session_id turn_id agent_id agent_type cwd
             iterm_session_id permission_mode tool_name metadata acknowledged occurred_at)a

  def changeset(event, attrs) do
    event
    |> cast(attrs, @fields)
    |> validate_required([:provider, :kind, :severity, :title, :occurred_at])
    |> validate_inclusion(:provider, @providers)
  end
end
