import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :agent_avatar, AgentAvatar.Repo,
  database: Path.expand("../agent_avatar_test.db", __DIR__),
  pool_size: 5,
  pool: Ecto.Adapters.SQL.Sandbox

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :agent_avatar, AgentAvatarWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "gumRGsCRz4eq4d/HJySrXJUHU2mmwvw35rZVoZf+61Ilz/lFHDsjdEeY6VKekjil",
  server: false

config :agent_avatar,
  desktop_enabled: false,
  audio_enabled: false,
  socket_path: Path.join(System.tmp_dir!(), "agent_avatar_test.sock"),
  inbox_path: Path.join(System.tmp_dir!(), "agent_avatar_test_inbox"),
  usage_cache_path: nil

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true
