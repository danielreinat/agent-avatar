defmodule AgentAvatar.AudioTest do
  use ExUnit.Case, async: true

  alias AgentAvatar.Audio

  test "the first alert is never suppressed by a negative monotonic clock" do
    assert Audio.sound_due?(nil, -8_000_000, 750)
    refute Audio.sound_due?(-8_000_000, -7_999_500, 750)
    assert Audio.sound_due?(-8_000_000, -7_999_250, 750)
  end
end
