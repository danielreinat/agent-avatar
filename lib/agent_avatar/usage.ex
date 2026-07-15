defmodule AgentAvatar.Usage do
  @moduledoc false

  def normalize("claude", payload) when is_map(payload) do
    window(get_in(payload, ["rate_limits", "five_hour"]), "5 h") ||
      context_usage(payload)
  end

  def normalize("codex", payload) when is_map(payload) do
    primary = get_in(payload, ["rate_limits", "primary"])
    minutes = primary && primary["window_minutes"]
    label = if minutes == 10_080, do: "7 d", else: format_minutes(minutes)

    window(primary, label) || codex_context_usage(payload)
  end

  def normalize(_, _), do: nil

  defp window(%{"used_percentage" => percent} = data, label),
    do: usage(percent, label, data["resets_at"])

  defp window(%{"used_percent" => percent} = data, label),
    do: usage(percent, label, data["resets_at"])

  defp window(_, _), do: nil

  defp context_usage(payload) do
    case get_in(payload, ["context_window", "used_percentage"]) do
      nil -> nil
      percent -> usage(percent, "contexto", nil)
    end
  end

  defp codex_context_usage(payload) do
    input = get_in(payload, ["info", "last_token_usage", "input_tokens"])
    maximum = get_in(payload, ["info", "model_context_window"])

    if is_number(input) and is_number(maximum) and maximum > 0,
      do: usage(input / maximum * 100, "contexto", nil)
  end

  defp usage(percent, label, resets_at) when is_number(percent) do
    used = percent |> max(0) |> min(100)

    %{
      used_percent: used,
      remaining_percent: 100 - used,
      window: label,
      resets_at: resets_at,
      updated_at: DateTime.utc_now()
    }
  end

  defp usage(_, _, _), do: nil

  defp format_minutes(minutes) when is_number(minutes) and minutes >= 60,
    do: "#{round(minutes / 60)} h"

  defp format_minutes(_), do: "límite"
end
