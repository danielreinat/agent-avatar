defmodule AgentAvatar.UsageCache do
  @moduledoc false

  def load do
    with path when is_binary(path) <- cache_path(),
         {:ok, contents} <- File.read(path),
         {:ok, values} when is_map(values) <- Jason.decode(contents) do
      values
      |> Map.new(fn {provider, usage} -> {provider, atomize_usage(usage)} end)
      |> Map.reject(fn
        {"claude", %{window: "7 d"}} -> true
        _ -> false
      end)
    else
      _ -> %{}
    end
  end

  def put(provider, usage) do
    case cache_path() do
      path when is_binary(path) ->
        values = load() |> Map.put(provider, usage)
        File.mkdir_p!(Path.dirname(path))
        temporary = path <> ".tmp"
        File.write!(temporary, Jason.encode_to_iodata!(values, pretty: true))
        File.chmod!(temporary, 0o600)
        File.rename!(temporary, path)

      _ ->
        :ok
    end
  rescue
    _ -> :ok
  end

  defp atomize_usage(usage) do
    %{
      used_percent: usage["used_percent"],
      remaining_percent: usage["remaining_percent"],
      window: usage["window"],
      resets_at: usage["resets_at"],
      updated_at: parse_datetime(usage["updated_at"])
    }
  end

  defp parse_datetime(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> datetime
      _ -> nil
    end
  end

  defp parse_datetime(_), do: nil

  defp cache_path, do: Application.get_env(:agent_avatar, :usage_cache_path)
end
