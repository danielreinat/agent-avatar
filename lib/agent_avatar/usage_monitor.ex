defmodule AgentAvatar.UsageMonitor do
  @moduledoc false
  use GenServer

  @poll_interval 15_000
  @tail_bytes 524_288

  def start_link(_opts), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  @impl true
  def init(_) do
    Process.send_after(self(), :poll, 1_000)
    {:ok, %{last_payload: nil}}
  end

  @impl true
  def handle_info(:poll, state) do
    payload = latest_codex_usage()

    if payload && payload != state.last_payload,
      do: AgentAvatar.Tracker.ingest_usage("codex", payload)

    Process.send_after(self(), :poll, @poll_interval)
    {:noreply, %{state | last_payload: payload || state.last_payload}}
  end

  defp latest_codex_usage do
    codex_home = System.get_env("CODEX_HOME") || Path.join(System.user_home!(), ".codex")

    Path.join([codex_home, "sessions", "**", "*.jsonl"])
    |> Path.wildcard()
    |> Enum.map(&with_mtime/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.sort_by(fn {_path, mtime} -> mtime end, :desc)
    |> Enum.take(8)
    |> Enum.find_value(fn {path, _mtime} -> usage_from_tail(path) end)
  end

  defp with_mtime(path) do
    case File.stat(path) do
      {:ok, stat} -> {path, stat.mtime}
      _ -> nil
    end
  end

  defp usage_from_tail(path) do
    with {:ok, stat} <- File.stat(path),
         {:ok, file} <- :file.open(String.to_charlist(path), [:read, :binary]) do
      offset = max(stat.size - @tail_bytes, 0)
      result = :file.pread(file, offset, stat.size - offset)
      :file.close(file)

      case result do
        {:ok, content} -> find_usage(content)
        _ -> nil
      end
    else
      _ -> nil
    end
  end

  defp find_usage(content) do
    content
    |> String.split("\n", trim: true)
    |> Enum.reverse()
    |> Enum.find_value(fn line ->
      with {:ok, %{"payload" => %{"type" => "token_count"} = payload}} <- Jason.decode(line),
           %{} <- get_in(payload, ["rate_limits", "primary"]) do
        payload
      else
        _ -> nil
      end
    end)
  end
end
