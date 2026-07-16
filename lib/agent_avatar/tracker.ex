defmodule AgentAvatar.Tracker do
  @moduledoc false
  use GenServer

  import Ecto.Query
  alias AgentAvatar.{Audio, Event, EventNormalizer, Repo, UsageCache}

  @topic "agent-avatar:events"
  @unread_kinds ~w(needs_confirmation needs_input failed completed reminder)

  def start_link(_opts), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  def ingest(provider, iterm_session_id, payload) do
    GenServer.cast(__MODULE__, {:ingest, provider, iterm_session_id, payload})
  end

  def ingest_usage(provider, payload),
    do: GenServer.cast(__MODULE__, {:ingest_usage, provider, payload})

  def subscribe, do: Phoenix.PubSub.subscribe(AgentAvatar.PubSub, @topic)
  def snapshot, do: GenServer.call(__MODULE__, :snapshot)
  def acknowledge(id), do: GenServer.call(__MODULE__, {:acknowledge, id})
  def clear_history, do: GenServer.call(__MODULE__, :clear_history)

  @impl true
  def init(_) do
    history = load_history()

    state =
      history
      |> Enum.reverse()
      |> Enum.reduce(%{sessions: %{}, history: [], usage: UsageCache.load()}, fn event, state ->
        put_event(state, event)
      end)

    {:ok, %{state | history: history}}
  end

  @impl true
  def handle_call(:snapshot, _from, state), do: {:reply, state, state}

  def handle_call({:acknowledge, id}, _from, state) do
    case Repo.get(Event, id) do
      nil ->
        {:reply, {:error, :not_found}, state}

      event ->
        event |> Ecto.Changeset.change(acknowledged: true) |> Repo.update()

        history =
          Enum.map(state.history, &if(&1.id == id, do: %{&1 | acknowledged: true}, else: &1))

        sessions = acknowledge_session_event(state.sessions, id)
        next = %{state | history: history, sessions: sessions}
        broadcast(next)
        {:reply, :ok, next}
    end
  end

  def handle_call(:clear_history, _from, state) do
    Repo.delete_all(Event)
    next = %{state | history: [], sessions: %{}}
    broadcast(next)
    {:reply, :ok, next}
  end

  @impl true
  def handle_cast({:ingest, provider, iterm_session_id, payload}, state) do
    case EventNormalizer.normalize(provider, iterm_session_id, payload) do
      {:error, _} ->
        {:noreply, state}

      attrs ->
        case notice_action(state, attrs) do
          :skip ->
            {:noreply, state}

          :insert ->
            case %Event{} |> Event.changeset(attrs) |> Repo.insert() do
              {:ok, event} ->
                next = put_event(state, event)
                Audio.notify(event)
                broadcast(next)
                {:noreply, next}

              {:error, _changeset} ->
                {:noreply, state}
            end
        end
    end
  end

  def handle_cast({:ingest_usage, provider, payload}, state) do
    case AgentAvatar.Usage.normalize(provider, payload) do
      nil ->
        {:noreply, state}

      usage ->
        UsageCache.put(provider, usage)
        next = %{state | usage: Map.put(state.usage, provider, usage)}
        broadcast(next)
        {:noreply, next}
    end
  end

  defp put_event(state, event) do
    key = {event.provider, event.session_id}
    current = Map.get(state.sessions, key, empty_session(event))
    agents = update_agents(current.agents, event)
    blocking = update_blocking(current.blocking, event)

    session = %{
      current
      | event: event,
        blocking: blocking,
        agents: agents,
        unread: session_unread(current, blocking, event),
        updated_at: event.occurred_at,
        iterm_session_id: event.iterm_session_id || current.iterm_session_id,
        cwd: event.cwd || current.cwd
    }

    %{
      state
      | sessions: Map.put(state.sessions, key, session),
        history: [event | state.history] |> Enum.take(100)
    }
  end

  defp empty_session(event) do
    %{
      provider: event.provider,
      session_id: event.session_id,
      event: event,
      blocking: nil,
      agents: MapSet.new(),
      unread: false,
      updated_at: event.occurred_at,
      iterm_session_id: event.iterm_session_id,
      cwd: event.cwd
    }
  end

  defp update_agents(agents, %{kind: "agent_started", agent_id: id}),
    do: MapSet.put(agents, id || "unknown")

  defp update_agents(agents, %{kind: "agent_finished", agent_id: id}),
    do: MapSet.delete(agents, id || "unknown")

  defp update_agents(agents, _), do: agents

  defp update_blocking(_blocking, %{kind: kind} = event)
       when kind in ~w(needs_confirmation needs_input) and not event.acknowledged,
       do: event

  defp update_blocking(_blocking, %{kind: kind, acknowledged: true})
       when kind in ~w(needs_confirmation needs_input),
       do: nil

  defp update_blocking(_blocking, %{kind: kind})
       when kind in ~w(working completed failed session_ended), do: nil

  defp update_blocking(blocking, _), do: blocking

  # A new working/session lifecycle event resolves an older notice from that
  # same session. Informational events keep the previous unread state because
  # they may arrive between a completion and its acknowledgement.
  defp session_unread(_current, blocking, _event) when not is_nil(blocking), do: true

  defp session_unread(_current, _blocking, %{kind: kind, acknowledged: acknowledged?})
       when kind in @unread_kinds,
       do: not acknowledged?

  defp session_unread(_current, _blocking, %{kind: kind})
       when kind in ~w(working session_started session_ended),
       do: false

  defp session_unread(current, _blocking, _event), do: current.unread

  # Claude emits Stop when work finishes and may emit Notification/idle_prompt
  # one minute later. They are one lifecycle notice, not two completions. Keep
  # the reminder only while the original completion is still unread, and never
  # replay duplicate Stop events without intervening work.
  defp notice_action(state, %{kind: "working", provider: provider, session_id: session_id}) do
    case Map.get(state.sessions, {provider, session_id}) do
      %{event: %{kind: "working"}} -> :skip
      _ -> :insert
    end
  end

  defp notice_action(state, %{kind: kind, provider: provider, session_id: session_id})
       when kind in ~w(completed reminder) do
    case Map.get(state.sessions, {provider, session_id}) do
      %{event: %{kind: previous_kind, acknowledged: acknowledged?}}
      when previous_kind in ~w(completed reminder) ->
        cond do
          acknowledged? -> :skip
          kind == previous_kind -> :skip
          kind == "reminder" -> :insert
          true -> :skip
        end

      _ ->
        :insert
    end
  end

  defp notice_action(_state, _attrs), do: :insert

  defp acknowledge_session_event(sessions, id) do
    Map.new(sessions, fn {key, session} ->
      event =
        if session.event.id == id, do: %{session.event | acknowledged: true}, else: session.event

      blocking = if session.blocking && session.blocking.id == id, do: nil, else: session.blocking
      unread = blocking != nil or (event.kind in @unread_kinds and not event.acknowledged)
      {key, %{session | event: event, blocking: blocking, unread: unread}}
    end)
  end

  defp load_history do
    Event |> order_by([e], desc: e.occurred_at) |> limit(100) |> Repo.all()
  rescue
    _ -> []
  end

  defp broadcast(state),
    do: Phoenix.PubSub.broadcast(AgentAvatar.PubSub, @topic, {:avatar_state, state})
end
