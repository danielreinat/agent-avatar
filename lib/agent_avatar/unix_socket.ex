defmodule AgentAvatar.UnixSocket do
  @moduledoc false
  use GenServer
  require Logger

  @max_payload 262_144

  def start_link(_opts), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  def ingest_wire(data) when is_binary(data) and byte_size(data) <= @max_payload do
    case parse_event(data) do
      {:ok, provider, _iterm_session_id, payload}
      when provider in ["codex_usage", "claude_usage"] ->
        provider = String.replace_suffix(provider, "_usage", "")
        AgentAvatar.Tracker.ingest_usage(provider, payload)

      {:ok, provider, iterm_session_id, payload} ->
        AgentAvatar.Tracker.ingest(provider, iterm_session_id, payload)

      error ->
        error
    end
  end

  def ingest_wire(_data), do: {:error, :payload_too_large}

  @impl true
  def init(_) do
    path = Application.fetch_env!(:agent_avatar, :socket_path)
    Process.send_after(self(), :listen, 0)
    {:ok, %{path: path, listener: nil}}
  end

  @impl true
  def handle_info(:listen, state) do
    parent = self()

    {:ok, pid} =
      Task.Supervisor.start_child(AgentAvatar.TaskSupervisor, fn ->
        listen(state.path, parent)
      end)

    {:noreply, %{state | listener: pid}}
  end

  def handle_info({:socket_failed, reason}, state) do
    Logger.warning("Agent Avatar socket stopped: #{inspect(reason)}")
    Process.send_after(self(), :listen, 1_000)
    {:noreply, %{state | listener: nil}}
  end

  def handle_info(_, state), do: {:noreply, state}

  defp listen(path, parent) do
    File.mkdir_p!(Path.dirname(path))
    File.rm(path)

    with {:ok, listener} <- :socket.open(:local, :stream, :default),
         :ok <- :socket.bind(listener, %{family: :local, path: path}),
         :ok <- :socket.listen(listener, 32) do
      File.chmod(path, 0o600)
      accept_loop(listener)
    else
      error -> send(parent, {:socket_failed, error})
    end
  after
    File.rm(path)
  end

  defp accept_loop(listener) do
    case :socket.accept(listener) do
      {:ok, client} ->
        Task.Supervisor.start_child(AgentAvatar.TaskSupervisor, fn -> handle_client(client) end)
        accept_loop(listener)

      {:error, reason} ->
        Logger.warning("Agent Avatar accept failed: #{inspect(reason)}")
    end
  end

  defp handle_client(client) do
    event = recv_event(client, <<>>)
    :socket.close(client)

    case event do
      {:ok, data} ->
        ingest_wire(data)

      _ ->
        :ignored
    end
  end

  defp recv_event(_client, data) when byte_size(data) >= @max_payload,
    do: {:error, :payload_too_large}

  defp recv_event(client, data) do
    case :socket.recv(client, 0, 1_000) do
      {:ok, <<>>} ->
        {:ok, data}

      {:ok, chunk} ->
        data = data <> chunk

        recv_event(client, data)

      {:error, :closed} ->
        {:ok, data}

      {:error, :timeout} ->
        {:ok, data}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp parse_event(data) do
    case String.split(data, "\n", parts: 3) do
      [provider, iterm_session_id, json] ->
        case Jason.decode(json) do
          {:ok, payload} ->
            {:ok, String.trim(provider), String.trim(iterm_session_id), payload}

          _ ->
            {:error, :incomplete}
        end

      _ ->
        {:error, :incomplete}
    end
  end
end
