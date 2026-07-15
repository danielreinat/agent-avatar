defmodule AgentAvatar.TrackerTest do
  use AgentAvatar.DataCase

  alias AgentAvatar.{Event, Tracker}

  setup do
    Tracker.clear_history()
    on_exit(fn -> Tracker.clear_history() end)
    :ok
  end

  test "does not repeat a completion that was already opened" do
    ingest("Stop")
    completed = current_event()
    assert completed.kind == "completed"

    assert :ok = Tracker.acknowledge(completed.id)
    ingest("Notification", "idle_prompt")

    assert current_event().id == completed.id
    assert current_event().acknowledged
    assert Repo.aggregate(Event, :count) == 1
  end

  test "keeps a completion acknowledged after the tracker restarts" do
    ingest("Stop")
    completed = current_event()
    assert :ok = Tracker.acknowledge(completed.id)

    previous = Process.whereis(Tracker)
    Process.exit(previous, :kill)
    wait_for_restart(previous)

    ingest("Notification", "idle_prompt")
    assert current_event().id == completed.id
    assert current_event().acknowledged
    assert Repo.aggregate(Event, :count) == 1
  end

  test "turns an unread idle prompt into an explicit reminder" do
    ingest("Stop")
    ingest("Notification", "idle_prompt")

    reminder = current_event()
    assert reminder.kind == "reminder"
    assert reminder.title == "Claude sigue esperando tu atención"
    assert reminder.detail =~ "Recordatorio"
    assert Repo.aggregate(Event, :count) == 2
  end

  test "coalesces repeated Stop hooks until new work begins" do
    ingest("Stop")
    ingest("Stop")
    assert Repo.aggregate(Event, :count) == 1

    ingest("UserPromptSubmit")
    ingest("Stop")
    assert Repo.aggregate(Event, :count) == 3
  end

  defp ingest(event_name, notification_type \\ nil) do
    payload = %{
      "hook_event_name" => event_name,
      "notification_type" => notification_type,
      "session_id" => "claude-session"
    }

    Tracker.ingest("claude", "iterm-session", payload)
    Tracker.snapshot()
  end

  defp current_event do
    Tracker.snapshot().sessions[{"claude", "claude-session"}].event
  end

  defp wait_for_restart(previous, attempts \\ 50)

  defp wait_for_restart(_previous, 0), do: flunk("Tracker did not restart")

  defp wait_for_restart(previous, attempts) do
    case Process.whereis(Tracker) do
      pid when is_pid(pid) and pid != previous ->
        :ok

      _ ->
        Process.sleep(10)
        wait_for_restart(previous, attempts - 1)
    end
  end
end
