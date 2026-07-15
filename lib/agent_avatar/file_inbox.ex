defmodule AgentAvatar.FileInbox do
  @moduledoc false
  use GenServer
  require Logger

  @poll_interval 100
  @max_files_per_poll 100

  def start_link(_opts), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  @impl true
  def init(_) do
    path = Application.fetch_env!(:agent_avatar, :inbox_path)
    File.mkdir_p!(path)
    File.chmod(path, 0o700)
    Process.send_after(self(), :poll, 0)
    {:ok, %{path: path}}
  end

  @impl true
  def handle_info(:poll, state) do
    state.path
    |> Path.join(".*.ready")
    |> Path.wildcard(match_dot: true)
    |> Enum.take(@max_files_per_poll)
    |> Enum.each(&consume/1)

    Process.send_after(self(), :poll, @poll_interval)
    {:noreply, state}
  end

  def handle_info(_, state), do: {:noreply, state}

  defp consume(path) do
    with {:ok, data} <- File.read(path) do
      AgentAvatar.UnixSocket.ingest_wire(data)
    else
      {:error, reason} -> Logger.debug("Could not read hook inbox event: #{inspect(reason)}")
    end
  after
    File.rm(path)
  end
end
