defmodule AgentAvatar.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children =
      [
        AgentAvatarWeb.Telemetry,
        AgentAvatar.Repo,
        {Ecto.Migrator,
         repos: Application.fetch_env!(:agent_avatar, :ecto_repos), skip: skip_migrations?()},
        {DNSCluster, query: Application.get_env(:agent_avatar, :dns_cluster_query) || :ignore},
        {Phoenix.PubSub, name: AgentAvatar.PubSub},
        {Task.Supervisor, name: AgentAvatar.TaskSupervisor},
        AgentAvatar.Audio,
        AgentAvatar.Tracker,
        AgentAvatar.UnixSocket,
        AgentAvatarWeb.Endpoint
      ] ++ desktop_children()

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: AgentAvatar.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp desktop_children do
    if Application.get_env(:agent_avatar, :desktop_enabled, false) do
      [
        {Desktop.Window,
         [
           app: :agent_avatar,
           id: AgentAvatar.Window,
           title: "Agent Avatar",
           size: {660, 520},
           min_size: {420, 320},
           url: &AgentAvatarWeb.Endpoint.desktop_url/0
         ]},
        AgentAvatar.WindowStyler
      ]
    else
      []
    end
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    AgentAvatarWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp skip_migrations?() do
    # By default, sqlite migrations are run when using a release
    System.get_env("RELEASE_NAME") == nil
  end
end
