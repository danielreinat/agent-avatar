defmodule AgentAvatar.Audio do
  @moduledoc false
  use GenServer

  @sounds %{
    "session_started" => "session-start.mp3",
    "needs_confirmation" => "alarm.mp3",
    "needs_input" => "alarm.mp3",
    "agent_started" => "acknowledged.mp3",
    "agent_finished" => "task-complete.mp3",
    "completed" => "task-complete.mp3",
    "reminder" => "acknowledged.mp3",
    "task_completed" => "task-complete.mp3",
    "failed" => "error.mp3"
  }

  def start_link(_opts), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  def notify(event), do: GenServer.cast(__MODULE__, {:notify, event})

  @doc false
  def sound_due?(nil, _now, _debounce), do: true
  def sound_due?(last, now, debounce), do: now - last >= debounce

  @impl true
  def init(_) do
    {:ok,
     %{
       enabled: Application.get_env(:agent_avatar, :audio_enabled, true),
       sound_dir: Application.fetch_env!(:agent_avatar, :sound_dir),
       last_played: %{}
     }}
  end

  @impl true
  def handle_cast({:notify, event}, %{enabled: true} = state) do
    case @sounds[event.kind] do
      nil -> {:noreply, state}
      filename -> maybe_play(event, filename, state)
    end
  end

  def handle_cast({:notify, _event}, state), do: {:noreply, state}

  defp maybe_play(event, filename, state) do
    key = {event.provider, event.session_id, event.kind}
    now = System.monotonic_time(:millisecond)
    last = Map.get(state.last_played, key)
    debounce = if event.kind == "agent_started", do: 2_000, else: 750

    if sound_due?(last, now, debounce) do
      path = Path.join(state.sound_dir, filename)

      if File.regular?(path) do
        Task.Supervisor.start_child(AgentAvatar.TaskSupervisor, fn ->
          System.cmd("/usr/bin/afplay", [path], stderr_to_stdout: true)
        end)
      end

      {:noreply, %{state | last_played: Map.put(state.last_played, key, now)}}
    else
      {:noreply, state}
    end
  end
end
