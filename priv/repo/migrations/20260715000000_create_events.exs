defmodule AgentAvatar.Repo.Migrations.CreateEvents do
  use Ecto.Migration

  def change do
    create table(:events) do
      add :provider, :string, null: false
      add :kind, :string, null: false
      add :severity, :string, null: false
      add :title, :string, null: false
      add :detail, :text
      add :session_id, :string
      add :turn_id, :string
      add :agent_id, :string
      add :agent_type, :string
      add :cwd, :text
      add :iterm_session_id, :text
      add :permission_mode, :string
      add :tool_name, :string
      add :metadata, :map, null: false, default: %{}
      add :acknowledged, :boolean, null: false, default: false
      add :occurred_at, :utc_datetime_usec, null: false

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create index(:events, [:provider, :session_id])
    create index(:events, [:occurred_at])
    create index(:events, [:acknowledged])
  end
end
