defmodule AgentAvatar.DisplayState do
  @moduledoc false

  @sleep_after_seconds 45
  @settled_kinds ~w(completed task_completed agent_finished session_started notification session_ended)

  def kind(nil, _session, _now), do: "sleeping"

  def kind(event, %{unread: false, updated_at: updated_at}, %DateTime{} = now)
      when event.kind in @settled_kinds do
    if elapsed?(updated_at, now), do: "sleeping", else: event.kind
  end

  def kind(event, _session, _now), do: event.kind

  defp elapsed?(%DateTime{} = updated_at, now),
    do: DateTime.diff(now, updated_at, :second) >= @sleep_after_seconds

  defp elapsed?(_, _), do: false
end
