defmodule AgentAvatar.UsageCountdown do
  @moduledoc false

  def short(resets_at, now \\ DateTime.utc_now()) do
    with {:ok, reset_unix} <- to_unix(resets_at),
         now_unix when is_integer(now_unix) <- DateTime.to_unix(now) do
      format(reset_unix - now_unix)
    else
      _ -> nil
    end
  end

  defp format(seconds) when seconds <= 0, do: "reiniciando"
  defp format(seconds) when seconds < 60, do: "<1 min"

  defp format(seconds) when seconds < 86_400 do
    hours = div(seconds, 3_600)
    minutes = div(rem(seconds, 3_600), 60)

    case {hours, minutes} do
      {0, minutes} -> "#{minutes} min"
      {hours, 0} -> "#{hours} h"
      {hours, minutes} -> "#{hours} h #{minutes} min"
    end
  end

  defp format(seconds) do
    days = div(seconds, 86_400)
    hours = div(rem(seconds, 86_400), 3_600)

    if hours == 0, do: "#{days} d", else: "#{days} d #{hours} h"
  end

  defp to_unix(value) when is_integer(value), do: {:ok, value}
  defp to_unix(value) when is_float(value), do: {:ok, trunc(value)}

  defp to_unix(value) when is_binary(value) do
    case Integer.parse(value) do
      {unix, ""} ->
        {:ok, unix}

      _ ->
        case DateTime.from_iso8601(value) do
          {:ok, datetime, _offset} -> {:ok, DateTime.to_unix(datetime)}
          _ -> :error
        end
    end
  end

  defp to_unix(_), do: :error
end
