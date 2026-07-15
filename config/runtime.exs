import Config

if config_env() == :prod do
  support_dir =
    System.get_env("AGENT_AVATAR_SUPPORT_DIR") ||
      Path.join(System.user_home!(), "Library/Application Support/AgentAvatar")

  File.mkdir_p!(support_dir)

  secret_path = Path.join(support_dir, "secret_key_base")

  secret_key_base =
    case File.read(secret_path) do
      {:ok, secret} ->
        String.trim(secret)

      {:error, :enoent} ->
        secret = :crypto.strong_rand_bytes(64) |> Base.url_encode64(padding: false)
        File.write!(secret_path, secret, [:write])
        File.chmod!(secret_path, 0o600)
        secret
    end

  database_path =
    System.get_env("DATABASE_PATH") || Path.join(support_dir, "agent_avatar.db")

  port = String.to_integer(System.get_env("PORT") || "0")

  config :agent_avatar, AgentAvatar.Repo,
    database: database_path,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "5")

  config :agent_avatar, :dns_cluster_query, nil

  config :agent_avatar, AgentAvatarWeb.Endpoint,
    server: true,
    url: [host: "127.0.0.1", port: port, scheme: "http"],
    http: [ip: {127, 0, 0, 1}, port: port],
    secret_key_base: secret_key_base
end
