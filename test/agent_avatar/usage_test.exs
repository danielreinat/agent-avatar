defmodule AgentAvatar.UsageTest do
  use ExUnit.Case, async: true

  alias AgentAvatar.Usage

  test "Claude prefers the short-term limit over the weekly limit" do
    payload = %{
      "rate_limits" => %{
        "five_hour" => %{"used_percentage" => 28.4, "resets_at" => 1_800_000_000},
        "seven_day" => %{"used_percentage" => 63.1, "resets_at" => 1_800_100_000}
      }
    }

    usage = Usage.normalize("claude", payload)

    assert usage.used_percent == 28.4
    assert_in_delta usage.remaining_percent, 71.6, 0.001
    assert usage.window == "5 h"
    assert usage.resets_at == 1_800_000_000
  end

  test "Claude never displays the weekly limit if short-term usage is unavailable" do
    payload = %{
      "rate_limits" => %{
        "seven_day" => %{"used_percentage" => 63.1, "resets_at" => 1_800_100_000}
      }
    }

    assert Usage.normalize("claude", payload) == nil
  end

  test "Codex normalizes the weekly limit emitted in token_count events" do
    payload = %{
      "rate_limits" => %{
        "primary" => %{
          "used_percent" => 48.0,
          "window_minutes" => 10_080,
          "resets_at" => 1_800_000_000
        }
      }
    }

    usage = Usage.normalize("codex", payload)

    assert usage.used_percent == 48.0
    assert usage.remaining_percent == 52.0
    assert usage.window == "7 d"
  end

  test "falls back to context usage while no Claude plan limit is available" do
    usage = Usage.normalize("claude", %{"context_window" => %{"used_percentage" => 17}})

    assert usage.used_percent == 17
    assert usage.remaining_percent == 83
    assert usage.window == "contexto"
  end
end
