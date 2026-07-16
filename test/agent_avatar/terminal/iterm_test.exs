defmodule AgentAvatar.Terminal.ITermTest do
  use ExUnit.Case, async: true

  alias AgentAvatar.Terminal.ITerm

  test "builds an iTerm reveal URL for the exact pane" do
    assert {:ok, url} = ITerm.reveal_url("w0t0p2:ABC DEF")
    assert url == "iterm2:///reveal?sessionid=w0t0p2%3AABC+DEF"
  end

  test "keeps the full iTerm window, tab and pane coordinates in the reveal URL" do
    session_id = "w3t4p2:12345678-ABCD-EF01-2345-6789ABCDEF01"

    assert {:ok, url} = ITerm.reveal_url(session_id)
    assert URI.decode_query(URI.parse(url).query) == %{"sessionid" => session_id}
  end

  test "rejects an absent pane id" do
    assert {:error, :missing_session} = ITerm.reveal_url(nil)
    assert {:error, :missing_session} = ITerm.reveal_url("")
  end

  test "does not send TTY references through iTerm's UUID reveal URL" do
    assert {:error, :unsupported_reference} = ITerm.reveal_url("tty:/dev/ttys004")
  end

  test "extracts the stable iTerm session UUID used by AppleScript" do
    assert ITerm.session_uuid("w0t0p2:ABC-DEF") == "ABC-DEF"
    assert ITerm.session_uuid("ABC-DEF") == "ABC-DEF"
  end

  test "targets the exact iTerm pane by controlling TTY when available" do
    assert ITerm.session_target("tty:/dev/ttys004") == {:ok, {"tty", "/dev/ttys004"}}
    assert ITerm.session_target("tty:not-a-device") == {:error, :missing_session}
  end

  test "keeps UUID references compatible with previously stored events" do
    assert ITerm.session_target("w2t3p1:ABC-DEF") == {:ok, {"uuid", "ABC-DEF"}}
  end

  test "selects the window and tab before selecting the exact split pane" do
    script = ITerm.selection_script()

    assert position(script, "select terminalWindow") <
             position(script, "select terminalTab")

    assert position(script, "select terminalTab") <
             position(script, "select terminalSession")
  end

  defp position(text, pattern) do
    {position, _length} = :binary.match(text, pattern)
    position
  end
end
