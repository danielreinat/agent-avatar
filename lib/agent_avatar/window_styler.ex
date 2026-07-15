defmodule AgentAvatar.WindowStyler do
  @moduledoc false
  use GenServer

  def start_link(_opts), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  def move_by(dx, dy), do: GenServer.cast(__MODULE__, {:move_by, dx, dy})

  @impl true
  def init(state) do
    Process.send_after(self(), :style, 250)
    {:ok, state}
  end

  @impl true
  def handle_info(:style, state) do
    try do
      :wx.set_env(Desktop.Env.wx_env())
      frame = Desktop.Window.frame(AgentAvatar.Window)
      :wxFrame.setWindowStyleFlag(frame, :agent_avatar_wx.avatar_style())
      :wxTopLevelWindow.setTransparent(frame, 248)
      :wxWindow.raise(frame)
      {:noreply, Map.put(state, :styled, true)}
    rescue
      _ ->
        Process.send_after(self(), :style, 500)
        {:noreply, state}
    end
  end

  @impl true
  def handle_cast({:move_by, dx, dy}, state) when is_integer(dx) and is_integer(dy) do
    try do
      :wx.set_env(Desktop.Env.wx_env())
      frame = Desktop.Window.frame(AgentAvatar.Window)
      {x, y} = :wxWindow.getPosition(frame)
      :wxWindow.move(frame, {x + dx, y + dy})
    rescue
      _ -> :ok
    end

    {:noreply, state}
  end
end
