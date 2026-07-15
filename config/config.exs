# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

user_id =
  System.get_env("UID") ||
    case System.cmd("/usr/bin/id", ["-u"], stderr_to_stdout: true) do
      {uid, 0} -> String.trim(uid)
      _ -> "unknown"
    end

config :agent_avatar,
  ecto_repos: [AgentAvatar.Repo],
  generators: [timestamp_type: :utc_datetime],
  socket_path:
    System.get_env("AGENT_AVATAR_SOCKET") ||
      Path.join(System.user_home!(), "Library/Application Support/AgentAvatar/events.sock"),
  inbox_path:
    System.get_env("AGENT_AVATAR_INBOX") ||
      Path.join(["/tmp", "agent-avatar-#{user_id}", "inbox"]),
  usage_cache_path:
    System.get_env("AGENT_AVATAR_USAGE_CACHE") ||
      Path.join(System.user_home!(), "Library/Application Support/AgentAvatar/usage.json"),
  sound_dir:
    System.get_env("AGENT_AVATAR_SOUND_DIR") ||
      Path.join(System.user_home!(), ".claude/plugins/claude-sounds/sounds"),
  desktop_enabled: config_env() != :test,
  audio_enabled: config_env() != :test

# Configures the endpoint
config :agent_avatar, AgentAvatarWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: AgentAvatarWeb.ErrorHTML, json: AgentAvatarWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: AgentAvatar.PubSub,
  live_view: [signing_salt: "K6BvDRp4"]

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  agent_avatar: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.1.7",
  agent_avatar: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__)
  ]

# Configures Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
