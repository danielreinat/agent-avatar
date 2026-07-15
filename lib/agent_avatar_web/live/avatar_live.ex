defmodule AgentAvatarWeb.AvatarLive do
  use AgentAvatarWeb, :live_view

  alias AgentAvatar.{Audio, Tracker}
  alias AgentAvatar.Terminal.ITerm

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Tracker.subscribe()
    state = Tracker.snapshot()

    {:ok,
     socket
     |> assign(:page_title, "Agent Avatar")
     |> assign(:state, state)
     |> assign(:providers, providers(state))
     |> assign(:audio_enabled, Audio.enabled?())
     |> stream(:events, Enum.take(state.history, 8))}
  end

  @impl true
  def handle_info({:avatar_state, state}, socket) do
    {:noreply,
     socket
     |> assign(:state, state)
     |> assign(:providers, providers(state))
     |> stream(:events, Enum.take(state.history, 8), reset: true)}
  end

  @impl true
  def handle_event("focus", %{"provider" => provider}, socket) do
    case Enum.find(socket.assigns.providers, &(&1.provider == provider)) do
      %{event: %{id: id}, iterm_session_id: session_id} ->
        ITerm.reveal(session_id)
        Tracker.acknowledge(id)

      _ ->
        :ok
    end

    {:noreply, socket}
  end

  def handle_event("focus-event", %{"id" => id}, socket) do
    with {id, ""} <- Integer.parse(id),
         event when not is_nil(event) <- Enum.find(socket.assigns.state.history, &(&1.id == id)) do
      ITerm.reveal(event.iterm_session_id)
      Tracker.acknowledge(id)
    else
      _ -> :ok
    end

    {:noreply, socket}
  end

  def handle_event("acknowledge", %{"id" => id}, socket) do
    with {id, ""} <- Integer.parse(id), do: Tracker.acknowledge(id)
    {:noreply, socket}
  end

  def handle_event("toggle-audio", _, socket) do
    {:noreply, assign(socket, :audio_enabled, Audio.toggle())}
  end

  def handle_event("move-window", %{"dx" => dx, "dy" => dy}, socket)
      when is_integer(dx) and is_integer(dy) do
    AgentAvatar.WindowStyler.move_by(dx, dy)
    {:noreply, socket}
  end

  def handle_event("clear-history", _, socket) do
    Tracker.clear_history()
    {:noreply, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <main id="avatar-app" class="avatar-shell">
        <header id="window-drag-handle" class="app-header" phx-hook="DragWindow">
          <div>
            <p class="eyebrow">iTerm2 companion</p>
            <h1>Agent Avatar</h1>
          </div>
          <div class="header-actions">
            <button
              id="audio-toggle"
              class={"icon-button #{if @audio_enabled, do: "is-on"}"}
              phx-click="toggle-audio"
              title="Activar o silenciar sonidos"
            >
              <span>{if @audio_enabled, do: "♪", else: "×"}</span>
            </button>
            <span class="drag-hint">arrástrame</span>
          </div>
        </header>

        <section class="avatars" aria-label="Estado de agentes">
          <.provider_avatar :for={provider <- @providers} provider={provider} />
        </section>

        <section class="activity-panel">
          <div class="activity-heading">
            <div>
              <p class="eyebrow">Actividad reciente</p>
              <h2>{activity_title(@state.history)}</h2>
            </div>
            <button
              :if={@state.history != []}
              id="clear-history"
              class="text-button"
              phx-click="clear-history"
            >
              Limpiar
            </button>
          </div>

          <div :if={@state.history == []} id="empty-state" class="empty-state">
            <span class="empty-orbit"></span>
            <p>
              Aún no hay actividad. Los avatares despertarán cuando Codex o Claude empiecen a trabajar.
            </p>
          </div>

          <div
            :if={@state.history != []}
            id="event-list"
            class="event-list"
            phx-update="stream"
          >
            <article
              :for={{id, event} <- @streams.events}
              id={id}
              class={"event-row severity-#{event.severity} #{if event.acknowledged, do: "is-seen"}"}
            >
              <button class="event-main" phx-click="focus-event" phx-value-id={event.id}>
                <span class={"provider-dot provider-#{event.provider}"}></span>
                <span class="event-copy">
                  <strong>{event.title}</strong>
                  <small>{event.detail}</small>
                </span>
                <time>{relative_time(event.occurred_at)}</time>
              </button>
              <button
                :if={!event.acknowledged}
                class="ack-button"
                phx-click="acknowledge"
                phx-value-id={event.id}
                title="Marcar como visto"
              >
                ✓
              </button>
            </article>
          </div>
        </section>
      </main>
    </Layouts.app>
    """
  end

  attr :provider, :map, required: true

  defp provider_avatar(assigns) do
    ~H"""
    <button
      id={"provider-#{@provider.provider}"}
      class={"provider-card provider-#{@provider.provider} state-#{@provider.kind} #{if @provider.unread, do: "has-alert"}"}
      phx-click="focus"
      phx-value-provider={@provider.provider}
      disabled={is_nil(@provider.event)}
    >
      <div class="avatar-stage">
        <span :if={@provider.agent_count > 0} class="agent-count">{@provider.agent_count}</span>
        <div class="orbit orbit-one"></div>
        <div class="orbit orbit-two"></div>
        <div class="face">
          <div class="brow brow-left"></div>
          <div class="brow brow-right"></div>
          <div class="eye eye-left"><span></span></div>
          <div class="eye eye-right"><span></span></div>
          <div class="mouth"></div>
        </div>
      </div>

      <div class="speech">
        <div class="speech-meta">
          <span>{@provider.label}</span>
          <span class="status-pill">{status_label(@provider.kind)}</span>
        </div>
        <strong>{@provider.title}</strong>
        <p>{@provider.detail}</p>
        <small :if={@provider.event}>Clic para abrir iTerm2</small>
      </div>
    </button>
    """
  end

  defp providers(state) do
    Enum.map(["codex", "claude"], fn provider ->
      sessions = state.sessions |> Map.values() |> Enum.filter(&(&1.provider == provider))
      top = Enum.min_by(sessions, &sort_key/1, fn -> nil end)
      event = top && (top.blocking || top.event)

      %{
        provider: provider,
        label: if(provider == "codex", do: "CODEX", else: "CLAUDE CODE"),
        event: event,
        kind: if(event, do: event.kind, else: "idle"),
        title: if(event, do: event.title, else: "En espera"),
        detail: if(event, do: event.detail, else: "Sin sesiones activas"),
        unread: Enum.any?(sessions, & &1.unread),
        agent_count:
          sessions |> Enum.flat_map(&MapSet.to_list(&1.agents)) |> Enum.uniq() |> length(),
        iterm_session_id: top && top.iterm_session_id,
        session_count: length(sessions)
      }
    end)
  end

  defp sort_key(session) do
    event = session.blocking || session.event

    {priority(event.kind), if(session.unread, do: 0, else: 1),
     -DateTime.to_unix(session.updated_at, :microsecond)}
  end

  defp priority(kind) do
    Enum.find_index(
      ~w(needs_confirmation needs_input failed completed agent_started working session_started idle),
      &(&1 == kind)
    ) || 99
  end

  defp status_label("needs_confirmation"), do: "CONFIRMAR"
  defp status_label("needs_input"), do: "RESPONDER"
  defp status_label("failed"), do: "ERROR"
  defp status_label("completed"), do: "TERMINADO"
  defp status_label("agent_started"), do: "AGENTE"
  defp status_label("agent_finished"), do: "AGENTE LISTO"
  defp status_label("working"), do: "TRABAJANDO"
  defp status_label("session_started"), do: "LISTO"
  defp status_label(_), do: "EN ESPERA"

  defp activity_title([]), do: "Todo tranquilo"
  defp activity_title(history), do: "#{length(history)} eventos"

  defp relative_time(datetime) do
    seconds = max(DateTime.diff(DateTime.utc_now(), datetime, :second), 0)

    cond do
      seconds < 10 -> "ahora"
      seconds < 60 -> "#{seconds}s"
      seconds < 3_600 -> "#{div(seconds, 60)}m"
      true -> "#{div(seconds, 3_600)}h"
    end
  end
end
