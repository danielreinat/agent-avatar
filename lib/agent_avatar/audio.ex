defmodule AgentAvatar.Audio do
  @moduledoc false
  use GenServer

  @sounds %{
    "session_started" => "session-start.mp3",
    "needs_confirmation" => "alarm.mp3",
    "needs_input" => "alarm.mp3",
    "agent_started" => "acknowledged.mp3",
    "completed" => "task-complete.mp3",
    "task_completed" => "task-complete.mp3",
    "failed" => "error.mp3"
  }

  def start_link(_opts), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  def notify(event), do: GenServer.cast(__MODULE__, {:notify, event})
  def enabled?, do: GenServer.call(__MODULE__, :enabled?)
  def toggle, do: GenServer.call(__MODULE__, :toggle)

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
  def handle_call(:enabled?, _from, state), do: {:reply, state.enabled, state}

  def handle_call(:toggle, _from, state) do
    state = %{state | enabled: not state.enabled}
    {:reply, state.enabled, state}
  end

  @impl true
  def handle_cast({:notify, %{kind: "agent_finished"}}, state), do: {:noreply, state}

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
    last = Map.get(state.last_played, key, 0)
    debounce = if event.kind == "agent_started", do: 2_000, else: 750

    if now - last >= debounce do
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
