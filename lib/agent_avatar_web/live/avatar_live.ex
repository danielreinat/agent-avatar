defmodule AgentAvatarWeb.AvatarLive do
  use AgentAvatarWeb, :live_view

  alias AgentAvatar.Tracker
  alias AgentAvatar.Terminal.ITerm
  alias AgentAvatar.UsageCountdown
  alias AgentAvatar.DisplayState

  @usage_tick 30_000
  @display_tick 5_000
  @session_fresh_seconds 12 * 60 * 60

  @impl true
  def mount(params, _session, socket) do
    if connected?(socket) do
      Tracker.subscribe()
      Process.send_after(self(), :usage_tick, @usage_tick)
      Process.send_after(self(), :display_tick, @display_tick)
    end

    state = Tracker.snapshot()
    provider = provider_param(params)
    now = DateTime.utc_now()

    {:ok,
     socket
     |> assign(:page_title, "Agent Avatar")
     |> assign(:now, now)
     |> assign(:state, state)
     |> assign(:provider_name, provider)
     |> assign(:selected_session_id, nil)
     |> assign(:provider, provider_state(state, provider, now))}
  end

  @impl true
  def handle_info({:avatar_state, state}, socket) do
    {:noreply,
     socket
     |> assign(:state, state)
     |> assign(:selected_session_id, nil)
     |> assign(:provider, provider_state(state, socket.assigns.provider_name, socket.assigns.now))}
  end

  def handle_info(:usage_tick, socket) do
    Process.send_after(self(), :usage_tick, @usage_tick)
    {:noreply, assign(socket, :now, DateTime.utc_now())}
  end

  def handle_info(:display_tick, socket) do
    Process.send_after(self(), :display_tick, @display_tick)
    now = DateTime.utc_now()

    {:noreply,
     socket
     |> assign(:now, now)
     |> assign(
       :provider,
       provider_state(
         socket.assigns.state,
         socket.assigns.provider_name,
         now,
         socket.assigns.selected_session_id
       )
     )}
  end

  @impl true
  def handle_event("focus", %{"provider" => provider}, socket) do
    case socket.assigns.provider do
      %{provider: ^provider, event: %{id: id}, iterm_session_id: session_id} ->
        case ITerm.reveal(session_id) do
          :ok ->
            Tracker.acknowledge(id)

          {:error, :missing_session} ->
            ITerm.activate()
            Tracker.acknowledge(id)
        end

      _ ->
        :ok
    end

    {:noreply, assign(socket, :selected_session_id, nil)}
  end

  def handle_event("next-session", %{"provider" => provider}, socket) do
    current = socket.assigns.provider

    if current.provider == provider do
      selected_session_id = next_session_id(current.session_ids, current.session_id)

      {:noreply,
       socket
       |> assign(:selected_session_id, selected_session_id)
       |> assign(
         :provider,
         provider_state(
           socket.assigns.state,
           socket.assigns.provider_name,
           socket.assigns.now,
           selected_session_id
         )
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_event("move-window", %{"dx" => dx, "dy" => dy}, socket)
      when is_integer(dx) and is_integer(dy) do
    AgentAvatar.WindowStyler.move_by(socket.assigns.provider_name, dx, dy)
    {:noreply, socket}
  end

  def handle_event("bubble-visibility", %{"visible" => visible?}, socket)
      when is_boolean(visible?) do
    AgentAvatar.WindowStyler.set_bubble(socket.assigns.provider_name, visible?)
    {:noreply, socket}
  end

  def handle_event(
        "acknowledge-transient",
        %{"provider" => provider, "event_id" => event_id},
        socket
      )
      when is_integer(event_id) do
    event = Enum.find(socket.assigns.state.history, &(&1.id == event_id))

    if event && event.provider == provider && event.kind == "working" do
      Tracker.acknowledge(event_id)
    end

    {:noreply, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <main id="avatar-app" class="companion-shell" phx-hook="DragWindow">
        <section class="companions" aria-label={"Compañero de #{@provider.label}"}>
          <.provider_companion provider={@provider} now={@now} />
        </section>
      </main>
    </Layouts.app>
    """
  end

  attr :provider, :map, required: true
  attr :now, DateTime, required: true

  defp provider_companion(assigns) do
    ~H"""
    <article class={[
      "provider-companion",
      "provider-#{@provider.provider}",
      "state-#{@provider.kind}",
      @provider.unread && "has-alert"
    ]}>
      <div
        id={"bubble-slot-#{@provider.provider}"}
        class="bubble-slot"
        phx-hook="BubbleVisibility"
        data-event-id={if(@provider.bubble_event, do: @provider.bubble_event.id, else: "none")}
        data-visible={to_string(!is_nil(@provider.bubble_event))}
        data-sticky={to_string(sticky?(@provider.kind))}
      >
        <button
          :if={@provider.bubble_event}
          id={"bubble-#{@provider.provider}-#{@provider.bubble_event.id}"}
          type="button"
          class={[
            "speech-bubble",
            sticky?(@provider.kind) && "is-sticky",
            !sticky?(@provider.kind) && "is-transient"
          ]}
          phx-hook="AnimatedBubble"
          data-provider={@provider.provider}
          data-event-id={@provider.bubble_event.id}
          data-auto-ack={to_string(@provider.kind == "working")}
        >
          <span class="bubble-chrome" aria-hidden="true"></span>
          <span class="bubble-connector" aria-hidden="true"><i></i></span>
          <span class="bubble-topline">
            <span class="bubble-source">
              <i></i>
              <strong>{@provider.label}</strong>
              <em :if={@provider.session_count > 1}>
                {@provider.session_position}/{@provider.session_count}
              </em>
            </span>
            <span class="status-chip">{status_label(@provider.kind)}</span>
          </span>
          <span class="bubble-title">{@provider.title}</span>
          <span class="bubble-detail">{@provider.detail}</span>
          <span class="bubble-action">
            <small>{bubble_action(@provider)}</small>
            <i>↗</i>
          </span>
        </button>
      </div>

      <button
        id={"provider-#{@provider.provider}"}
        class="robot-button"
        phx-click="focus"
        phx-value-provider={@provider.provider}
        aria-disabled={is_nil(@provider.event)}
        title={provider_title(@provider)}
      >
        <span :if={@provider.agent_count > 0} class="agent-count">{@provider.agent_count}</span>
        <span class="robot-shadow"></span>
        <span class="robot" aria-hidden="true">
          <span class="antenna"><i></i></span>
          <span class="ear ear-left"></span>
          <span class="ear ear-right"></span>
          <span class="robot-head">
            <span class="screen-face">
              <i class="robot-eye eye-left"></i>
              <i class="robot-eye eye-right"></i>
              <i class="robot-mouth"></i>
              <i class="screen-tool"></i>
            </span>
          </span>
          <span class="arm arm-left"></span>
          <span class="arm arm-right"></span>
          <span class="robot-body"><i>{provider_mark(@provider.provider)}</i></span>
          <span class="leg leg-left"></span>
          <span class="leg leg-right"></span>
        </span>
        <span class="nameplate">{@provider.short_label}</span>
        <span
          id={"usage-#{@provider.provider}"}
          class={["usage-meter", "usage-#{usage_level(@provider.usage)}"]}
          title={usage_title(@provider.usage, @now)}
        >
          <span class="usage-copy">
            <strong>{usage_remaining(@provider.usage)}</strong>
            <small>{usage_window(@provider.usage, @now)}</small>
          </span>
          <span class="usage-track" aria-hidden="true">
            <i style={"width: #{usage_available(@provider.usage)}%"}></i>
          </span>
        </span>
      </button>

      <button
        :if={@provider.session_count > 1}
        type="button"
        class={["session-count", @provider.pending_count > 1 && "has-pending"]}
        phx-click="next-session"
        phx-value-provider={@provider.provider}
        title={"Cambiar de sesión · #{session_count_label(@provider)}"}
        aria-label={"Cambiar de sesión. #{session_count_label(@provider)}"}
      >
        <i aria-hidden="true"></i>
        {@provider.session_position}/{@provider.session_count}
      </button>
    </article>
    """
  end

  defp provider_state(state, provider, now, selected_session_id \\ nil) do
    sessions =
      state.sessions
      |> Map.values()
      |> Enum.filter(&(&1.provider == provider))
      |> Enum.filter(&relevant_session?(&1, now))
      |> Enum.sort_by(&sort_key/1)

    top =
      Enum.find(sessions, &(&1.session_id == selected_session_id)) || List.first(sessions)

    event = top && (top.blocking || top.event)
    bubble_event = if event && event.acknowledged, do: nil, else: event
    kind = DisplayState.kind(event, top, now)

    %{
      provider: provider,
      label: if(provider == "codex", do: "CODEX", else: "CLAUDE CODE"),
      short_label: if(provider == "codex", do: "Codex", else: "Claude"),
      event: event,
      bubble_event: bubble_event,
      kind: kind,
      title: if(kind == "sleeping", do: "Descansando", else: event_title(event)),
      detail: if(kind == "sleeping", do: "Sin actividad reciente", else: event_detail(event)),
      unread: Enum.any?(sessions, & &1.unread),
      session_count: length(sessions),
      pending_count: Enum.count(sessions, & &1.unread),
      session_label: session_label(top),
      session_id: top && top.session_id,
      session_ids: Enum.map(sessions, & &1.session_id),
      session_position: session_position(sessions, top),
      agent_count:
        sessions |> Enum.flat_map(&MapSet.to_list(&1.agents)) |> Enum.uniq() |> length(),
      iterm_session_id: top && top.iterm_session_id,
      usage: Map.get(state.usage, provider)
    }
  end

  defp provider_param(%{"provider" => provider}) when provider in ~w(codex claude), do: provider
  defp provider_param(_), do: "codex"

  defp event_title(nil), do: "En espera"
  defp event_title(event), do: event.title

  defp event_detail(nil), do: "Sin sesiones activas"
  defp event_detail(event), do: event.detail

  defp sort_key(session) do
    event = session.blocking || session.event
    event_priority = if event.acknowledged, do: 98, else: priority(event.kind)

    {event_priority, if(session.unread, do: 0, else: 1),
     if(session.iterm_session_id, do: 0, else: 1),
     -DateTime.to_unix(session.updated_at, :microsecond)}
  end

  defp bubble_action(%{iterm_session_id: nil}), do: "Abrir iTerm · sin pestaña exacta"

  defp bubble_action(%{pending_count: count}) when count > 1,
    do: "Abrir · quedan #{count} avisos"

  defp bubble_action(%{session_count: count, session_label: label}) when count > 1,
    do: "Abrir · #{label}"

  defp bubble_action(_provider), do: "Abrir sesión"

  defp provider_title(%{event: nil} = provider), do: provider.label

  defp provider_title(%{iterm_session_id: nil}),
    do: "Esta sesión no está enlazada con una pestaña de iTerm2"

  defp provider_title(provider), do: "Abrir #{provider.session_label} en iTerm2"

  defp session_count_label(%{session_count: count, pending_count: 0}),
    do: "#{count} sesiones detectadas"

  defp session_count_label(%{session_count: count, pending_count: 1}),
    do: "#{count} sesiones · 1 aviso pendiente"

  defp session_count_label(%{session_count: count, pending_count: pending}),
    do: "#{count} sesiones · #{pending} avisos pendientes"

  defp session_label(%{cwd: cwd}) when is_binary(cwd) and cwd != "" do
    case Path.basename(cwd) do
      "." -> "sesión"
      "/" -> "sesión"
      name -> name
    end
  end

  defp session_label(_), do: "sesión"

  defp session_position(_sessions, nil), do: 0

  defp session_position(sessions, top) do
    Enum.find_index(sessions, &(&1.session_id == top.session_id)) + 1
  end

  defp next_session_id([], _current), do: nil

  defp next_session_id(session_ids, current) do
    current_index = Enum.find_index(session_ids, &(&1 == current)) || -1
    Enum.at(session_ids, rem(current_index + 1, length(session_ids)))
  end

  defp relevant_session?(session, now) do
    session.unread or
      (session.event.kind != "session_ended" and
         DateTime.diff(now, session.updated_at, :second) <= @session_fresh_seconds)
  end

  defp priority(kind) do
    Enum.find_index(
      ~w(needs_confirmation needs_input failed reminder completed task_completed agent_started working session_started idle),
      &(&1 == kind)
    ) || 99
  end

  defp sticky?(kind), do: kind in ~w(needs_confirmation needs_input failed)

  defp status_label("needs_confirmation"), do: "CONFIRMAR"
  defp status_label("needs_input"), do: "RESPONDER"
  defp status_label("failed"), do: "ERROR"
  defp status_label("reminder"), do: "RECORDATORIO"
  defp status_label("sleeping"), do: "DESCANSANDO"
  defp status_label(kind) when kind in ~w(completed task_completed), do: "TERMINADO"
  defp status_label("agent_started"), do: "AGENTE ENVIADO"
  defp status_label("agent_finished"), do: "AGENTE LISTO"
  defp status_label("working"), do: "TRABAJANDO"
  defp status_label("session_started"), do: "LISTO"
  defp status_label(_), do: "ACTUALIZACIÓN"

  defp provider_mark("codex"), do: ">_"
  defp provider_mark("claude"), do: "C"

  defp usage_available(%{remaining_percent: percent}),
    do: percent |> round() |> max(0) |> min(100)

  defp usage_available(_), do: 0

  defp usage_remaining(%{remaining_percent: percent}), do: "#{round(percent)}% libre"
  defp usage_remaining(_), do: "Calculando"

  defp usage_window(%{resets_at: resets_at, window: window}, now),
    do: UsageCountdown.short(resets_at, now) || window

  defp usage_window(_, _now), do: "uso"

  defp usage_level(%{remaining_percent: percent}) when percent <= 15, do: "critical"
  defp usage_level(%{remaining_percent: percent}) when percent <= 35, do: "warning"
  defp usage_level(%{}), do: "healthy"
  defp usage_level(_), do: "pending"

  defp usage_title(%{remaining_percent: remaining, window: window, resets_at: resets_at}, now) do
    reset =
      case UsageCountdown.short(resets_at, now) do
        nil -> ""
        "reiniciando" -> " · reiniciando ahora"
        countdown -> " · reinicia en #{countdown}"
      end

    "#{round(remaining)}% disponible en la ventana de #{window}#{reset}"
  end

  defp usage_title(_, _now), do: "Esperando datos de uso"
end
