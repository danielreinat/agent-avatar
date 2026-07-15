defmodule AgentAvatar.UsageCountdownTest do
  use ExUnit.Case, async: true

  alias AgentAvatar.UsageCountdown

  @now ~U[2026-07-15 11:00:00Z]

  test "shows hours and minutes remaining in a short window" do
    reset = @now |> DateTime.add(4 * 3_600 + 20 * 60) |> DateTime.to_unix()
    assert UsageCountdown.short(reset, @now) == "4 h 20 min"
  end

  test "shows days and hours remaining in a weekly window" do
    reset = @now |> DateTime.add(6 * 86_400 + 18 * 3_600) |> DateTime.to_unix()
    assert UsageCountdown.short(reset, @now) == "6 d 18 h"
  end

  test "handles ISO timestamps and imminent resets" do
    assert UsageCountdown.short("2026-07-15T11:00:45Z", @now) == "<1 min"
    assert UsageCountdown.short("2026-07-15T10:59:00Z", @now) == "reiniciando"
  end
end
