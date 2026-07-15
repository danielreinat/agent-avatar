defmodule AgentAvatarWeb.AvatarLive do
  use AgentAvatarWeb, :live_view

  alias AgentAvatar.Tracker
  alias AgentAvatar.Terminal.ITerm
  alias AgentAvatar.UsageCountdown
  alias AgentAvatar.DisplayState

  @usage_tick 30_000
  @display_tick 5_000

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
     |> assign(:provider, provider_state(state, provider, now))}
  end

  @impl true
  def handle_info({:avatar_state, state}, socket) do
    {:noreply,
     socket
     |> assign(:state, state)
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
     |> assign(:provider, provider_state(socket.assigns.state, socket.assigns.provider_name, now))}
  end

  @impl true
  def handle_event("focus", %{"provider" => provider}, socket) do
    case socket.assigns.provider do
      %{provider: ^provider, event: %{id: id}, iterm_session_id: session_id} ->
        ITerm.reveal(session_id)
        Tracker.acknowledge(id)

      _ ->
        :ok
    end

    {:noreply, socket}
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
        >
          <span class="bubble-topline">
            <span class="bubble-source">
              <i></i>
              <strong>{@provider.label}</strong>
            </span>
            <span class="status-chip">{status_label(@provider.kind)}</span>
          </span>
          <span class="bubble-title">{@provider.title}</span>
          <span class="bubble-detail">{@provider.detail}</span>
          <span class="bubble-action">
            <small>Abrir sesión</small>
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
        title={if(@provider.event, do: "Abrir la sesión en iTerm2", else: @provider.label)}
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
    </article>
    """
  end

  defp provider_state(state, provider, now) do
    sessions = state.sessions |> Map.values() |> Enum.filter(&(&1.provider == provider))
    top = Enum.min_by(sessions, &sort_key/1, fn -> nil end)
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
     -DateTime.to_unix(session.updated_at, :microsecond)}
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
