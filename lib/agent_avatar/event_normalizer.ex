defmodule AgentAvatar.EventNormalizer do
  @moduledoc false

  alias AgentAvatar.Redactor

  def normalize(provider, iterm_session_id, payload) when provider in ["codex", "claude"] do
    event_name = payload["hook_event_name"] || "Unknown"
    notification = payload["notification_type"]
    kind = kind(event_name, notification)
    tool_name = payload["tool_name"]

    %{
      provider: provider,
      kind: kind,
      severity: severity(kind),
      title: title(provider, kind, payload),
      detail: detail(kind, payload),
      session_id: payload["session_id"] || "unknown",
      turn_id: payload["turn_id"] || payload["prompt_id"],
      agent_id: payload["agent_id"],
      agent_type: payload["agent_type"],
      cwd: payload["cwd"],
      iterm_session_id: blank_to_nil(iterm_session_id),
      permission_mode: payload["permission_mode"],
      tool_name: tool_name,
      metadata: compact_metadata(payload),
      acknowledged: false,
      occurred_at: DateTime.utc_now()
    }
  end

  def normalize(_, _, _), do: {:error, :invalid_provider}

  defp kind("SessionStart", _), do: "session_started"
  defp kind("UserPromptSubmit", _), do: "working"
  defp kind("PermissionRequest", _), do: "needs_confirmation"
  defp kind("Notification", "permission_prompt"), do: "needs_confirmation"
  defp kind("Notification", "agent_needs_input"), do: "needs_input"
  defp kind("Notification", "idle_prompt"), do: "reminder"
  defp kind("Notification", "agent_completed"), do: "completed"
  defp kind("Notification", _), do: "notification"
  defp kind("PreToolUse", _), do: "working"
  defp kind("PostToolUse", _), do: "working"
  defp kind("PostToolUseFailure", _), do: "failed"
  defp kind("SubagentStart", _), do: "agent_started"
  defp kind("SubagentStop", _), do: "agent_finished"
  defp kind("TaskCreated", _), do: "agent_started"
  defp kind("TaskCompleted", _), do: "task_completed"
  defp kind("Stop", _), do: "completed"
  defp kind("StopFailure", _), do: "failed"
  defp kind("SessionEnd", _), do: "session_ended"
  defp kind(_, _), do: "notification"

  defp severity(kind) when kind in ~w(needs_confirmation needs_input), do: "warning"
  defp severity("failed"), do: "error"
  defp severity("reminder"), do: "warning"
  defp severity(kind) when kind in ~w(completed task_completed), do: "success"
  defp severity(_), do: "info"

  defp title(provider, kind, payload) do
    name = if provider == "codex", do: "Codex", else: "Claude"

    suffix =
      case kind do
        "session_started" -> "está listo"
        "working" -> "está trabajando"
        "needs_confirmation" -> "necesita confirmación"
        "needs_input" -> "necesita una respuesta"
        "failed" -> "ha encontrado un error"
        "agent_started" -> "ha enviado un agente"
        "agent_finished" -> "ha recuperado un agente"
        "task_completed" -> "ha completado una subtarea"
        "completed" -> "ha terminado"
        "reminder" -> "sigue esperando tu atención"
        "session_ended" -> "ha cerrado la sesión"
        _ -> Redactor.text(payload["title"] || "tiene una actualización")
      end

    "#{name} #{suffix}"
  end

  defp detail("needs_confirmation", payload) do
    message =
      payload["message"] || payload["reason"] || get_in(payload, ["tool_input", "description"])

    tool = payload["tool_name"]
    command = get_in(payload, ["tool_input", "command"])

    [tool, Redactor.command(command), Redactor.text(message)]
    |> Enum.reject(&blank?/1)
    |> Enum.uniq()
    |> Enum.join(" · ")
    |> fallback("Acción bloqueada hasta que la confirmes")
  end

  defp detail("working", payload) do
    tool = payload["tool_name"]
    command = Redactor.command(get_in(payload, ["tool_input", "command"]))
    description = Redactor.text(get_in(payload, ["tool_input", "description"]))

    [tool, description || command]
    |> Enum.reject(&blank?/1)
    |> Enum.join(" · ")
    |> fallback("Procesando la tarea")
  end

  defp detail("failed", payload) do
    Redactor.text(payload["error"] || payload["message"] || "La operación no pudo completarse")
  end

  defp detail(kind, payload) when kind in ~w(agent_started agent_finished) do
    agent = payload["agent_type"] || payload["teammate_name"] || "subagente"
    task = payload["task_subject"] || payload["description"]
    [agent, Redactor.text(task)] |> Enum.reject(&blank?/1) |> Enum.join(" · ")
  end

  defp detail("task_completed", payload),
    do: Redactor.text(payload["task_subject"] || "Subtarea completada")

  defp detail("completed", payload),
    do: Redactor.text(payload["message"] || "La tarea principal ha terminado")

  defp detail("reminder", _payload),
    do: "Recordatorio: la tarea terminó y aún no has abierto la sesión"

  defp detail("session_started", payload), do: Redactor.text(payload["cwd"] || "Sesión conectada")

  defp detail(_, payload),
    do: Redactor.text(payload["message"] || payload["title"] || "Actualización recibida")

  defp compact_metadata(payload) do
    ~w(hook_event_name notification_type source model task_id task_subject stop_hook_active)
    |> Enum.reduce(%{}, fn key, acc ->
      case payload[key] do
        nil -> acc
        value when is_binary(value) -> Map.put(acc, key, Redactor.text(value))
        value when is_boolean(value) or is_number(value) -> Map.put(acc, key, value)
        _ -> acc
      end
    end)
  end

  defp fallback("", fallback), do: fallback
  defp fallback(value, _fallback), do: value
  defp blank?(value), do: value in [nil, ""]
  defp blank_to_nil(value) when value in [nil, ""], do: nil
  defp blank_to_nil(value), do: value
end
