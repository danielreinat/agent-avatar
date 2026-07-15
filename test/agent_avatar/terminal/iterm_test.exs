defmodule AgentAvatar.Terminal.ITermTest do
  use ExUnit.Case, async: true

  alias AgentAvatar.Terminal.ITerm

  test "builds an iTerm reveal URL for the exact pane" do
    assert {:ok, url} = ITerm.reveal_url("w0t0p2:ABC DEF")
    assert url == "iterm2:///reveal?sessionid=w0t0p2%3AABC+DEF"
  end

  test "rejects an absent pane id" do
    assert {:error, :missing_session} = ITerm.reveal_url(nil)
    assert {:error, :missing_session} = ITerm.reveal_url("")
  end
end
