defmodule AgentAvatar.UsageCacheTest do
  use ExUnit.Case, async: false

  alias AgentAvatar.UsageCache

  setup do
    original = Application.get_env(:agent_avatar, :usage_cache_path)
    path = Path.join(System.tmp_dir!(), "agent-avatar-usage-#{System.unique_integer()}.json")
    Application.put_env(:agent_avatar, :usage_cache_path, path)

    on_exit(fn ->
      Application.put_env(:agent_avatar, :usage_cache_path, original)
      File.rm(path)
    end)

    :ok
  end

  test "restores the latest normalized quota after an application restart" do
    usage = %{
      used_percent: 63.0,
      remaining_percent: 37.0,
      window: "5 h",
      resets_at: 1_800_000_000,
      updated_at: ~U[2026-07-15 10:00:00Z]
    }

    assert :ok = UsageCache.put("claude", usage)
    assert %{"claude" => ^usage} = UsageCache.load()
  end

  test "discards a legacy weekly Claude value" do
    usage = %{
      used_percent: 63.0,
      remaining_percent: 37.0,
      window: "7 d",
      resets_at: 1_800_000_000,
      updated_at: ~U[2026-07-15 10:00:00Z]
    }

    assert :ok = UsageCache.put("claude", usage)
    refute Map.has_key?(UsageCache.load(), "claude")
  end
end
