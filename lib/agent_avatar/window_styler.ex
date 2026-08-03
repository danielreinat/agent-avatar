defmodule AgentAvatar.WindowStyler do
  @moduledoc false
  use GenServer
  require Logger

  alias AgentAvatar.AvatarGeometry
  alias AgentAvatar.MacTransparency

  @providers ~w(codex claude)
  @window_size {260, 270}

  def start_link(_opts),
    do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  def move_by(provider, dx, dy),
    do: GenServer.cast(__MODULE__, {:move_by, provider, dx, dy})

  def show, do: GenServer.cast(__MODULE__, {:show, nil})

  def set_bubble(provider, visible?) when is_boolean(visible?) do
    if Process.whereis(__MODULE__),
      do: GenServer.cast(__MODULE__, {:set_bubble, provider, visible?})
  end

  @impl true
  def init(_) do
    set_application_icon()
    GenServer.cast(Desktop.Env, {:register_window, self()})
    Enum.each(@providers, &Process.send_after(self(), {:open, &1}, 0))
    {:ok, %{windows: %{}, quitting?: false}}
  end

  @impl true
  def handle_info({:open, provider}, state) do
    try do
      :wx.set_env(Desktop.Env.wx_env())

      frame =
        :wxFrame.new(Desktop.Env.wx(), Desktop.Wx.wxID_ANY(), ~c"",
          size: @window_size,
          style: :agent_avatar_wx.avatar_style()
        )

      connect_close(frame)
      menu_bar = install_application_menu(frame)
      window_icon = set_window_icon(frame)
      :wxFrame.setSizer(frame, :wxBoxSizer.new(Desktop.Wx.wxHORIZONTAL()))
      :wxWindow.setBackgroundColour(frame, {0, 0, 0, 0})
      :wxWindow.setBackgroundStyle(frame, :agent_avatar_wx.transparent_background())

      webview = Desktop.Fallback.webview_new(frame)
      :wxWindow.setBackgroundColour(webview, {0, 0, 0, 0})
      :wxWebView.loadURL(webview, desktop_url(provider))

      position_window(frame, provider)
      :wxWindow.show(frame)
      :wxWindow.raise(frame)
      apply_shape(frame, provider, false)
      make_transparent(webview, provider, false)

      window = %{
        frame: frame,
        webview: webview,
        menu_bar: menu_bar,
        window_icon: window_icon,
        bubble_visible: false
      }

      Process.send_after(self(), {:make_transparent, provider}, 400)
      Process.send_after(self(), {:make_transparent, provider}, 1_500)

      {:noreply, put_in(state, [:windows, provider], window)}
    rescue
      error ->
        Logger.warning("No se pudo abrir el avatar #{provider}: #{Exception.message(error)}")
        Process.send_after(self(), {:open, provider}, 500)
        {:noreply, state}
    end
  end

  def handle_info({:make_transparent, provider}, state) do
    case get_in(state, [:windows, provider]) do
      %{webview: webview, bubble_visible: bubble_visible?} ->
        make_transparent(webview, provider, bubble_visible?)

      _ ->
        :ok
    end

    {:noreply, state}
  end

  def handle_info(_message, state), do: {:noreply, state}

  @impl true
  def handle_cast({:move_by, provider, dx, dy}, state)
      when provider in @providers and is_integer(dx) and is_integer(dy) do
    case get_in(state, [:windows, provider]) do
      %{frame: frame} ->
        try do
          :wx.set_env(Desktop.Env.wx_env())
          {x, y} = :wxWindow.getPosition(frame)
          :wxWindow.move(frame, {x + dx, y + dy})
        rescue
          _ -> :ok
        end

      _ ->
        :ok
    end

    {:noreply, state}
  end

  def handle_cast({:move_by, _, _, _}, state), do: {:noreply, state}

  def handle_cast({:show, _url}, state) do
    :wx.set_env(Desktop.Env.wx_env())

    Enum.each(state.windows, fn {_provider, %{frame: frame}} ->
      :wxWindow.show(frame)
      :wxWindow.raise(frame)
    end)

    MacTransparency.activate_application()
    {:noreply, state}
  end

  def handle_cast(:quit, %{quitting?: false} = state) do
    case MacTransparency.quit_application() do
      :unsupported -> Desktop.OS.shutdown()
      _ -> :ok
    end

    {:noreply, %{state | quitting?: true}}
  end

  def handle_cast(:quit, state), do: {:noreply, state}

  def handle_cast({:set_bubble, provider, visible?}, state)
      when provider in @providers and is_boolean(visible?) do
    case get_in(state, [:windows, provider]) do
      %{frame: frame, webview: webview, bubble_visible: current} when current != visible? ->
        :wx.set_env(Desktop.Env.wx_env())
        apply_shape(frame, provider, visible?)
        configure_hit_testing(webview, provider, visible?)
        {:noreply, put_in(state, [:windows, provider, :bubble_visible], visible?)}

      _ ->
        {:noreply, state}
    end
  end

  def handle_cast({:set_bubble, _, _}, state), do: {:noreply, state}

  defp make_transparent(webview, provider, bubble_visible?) do
    handle = :wxWindow.getHandle(webview)
    MacTransparency.make_transparent(handle)
    MacTransparency.configure_hit_testing(handle, provider, bubble_visible?)
  end

  defp configure_hit_testing(webview, provider, bubble_visible?) do
    webview
    |> :wxWindow.getHandle()
    |> MacTransparency.configure_hit_testing(provider, bubble_visible?)
  end

  defp desktop_url(provider),
    do: AgentAvatarWeb.Endpoint.desktop_url() <> "?provider=#{provider}"

  defp connect_close(frame) do
    :wxFrame.connect(frame, :close_window,
      callback: fn _event, close_event ->
        if :wxCloseEvent.canVeto(close_event), do: :wxCloseEvent.veto(close_event)
        GenServer.cast(__MODULE__, :quit)
      end
    )
  end

  defp install_application_menu(frame) do
    menu_bar = :wxMenuBar.new()
    :wxFrame.setMenuBar(frame, menu_bar)
    apple_menu = :wxMenuBar.oSXGetAppleMenu(menu_bar)
    :wxMenu.setTitle(apple_menu, ~c"Agent Avatar")

    Enum.each(:wxMenu.getMenuItems(apple_menu), fn item ->
      if :wxMenuItem.getId(item) == Desktop.Wx.wxID_EXIT() do
        :wxMenuItem.setText(item, ~c"Salir de Agent Avatar\tCtrl+Q")
      else
        :wxMenu.delete(apple_menu, item)
      end
    end)

    :wxFrame.connect(frame, :command_menu_selected,
      callback: fn _event, _object -> GenServer.cast(__MODULE__, :quit) end
    )

    menu_bar
  end

  defp set_application_icon do
    MacTransparency.set_application_icon(app_icon_path())
  end

  defp set_window_icon(frame) do
    case Desktop.Image.new_icon(:agent_avatar, "app_icon.png") do
      {:ok, icon} ->
        :wxTopLevelWindow.setIcon(frame, icon)
        icon

      _ ->
        nil
    end
  end

  defp app_icon_path,
    do: :agent_avatar |> :code.priv_dir() |> Path.join("app_icon.png")

  defp apply_shape(frame, provider, bubble_visible?) do
    bitmap = shape_bitmap(provider, bubble_visible?)
    region = :wxRegion.new()
    :wxRegion.union(region, bitmap, {255, 0, 255}, tolerance: 0)
    :wxTopLevelWindow.setShape(frame, region)
    :wxRegion.destroy(region)
    :wxBitmap.destroy(bitmap)
  end

  defp shape_bitmap(provider, bubble_visible?) do
    {width, height} = @window_size
    bitmap = :wxBitmap.new(width, height)
    dc = :wxMemoryDC.new(bitmap)
    transparent = :wxBrush.new({255, 0, 255})
    solid = :wxBrush.new({255, 255, 255})
    pen = :wxPen.new({255, 255, 255})

    :wxDC.setBackground(dc, transparent)
    :wxDC.clear(dc)
    :wxDC.setBrush(dc, solid)
    :wxDC.setPen(dc, pen)

    draw_robot_mask(dc)
    if bubble_visible?, do: draw_bubble_mask(dc, provider)

    :wxPen.destroy(pen)
    :wxBrush.destroy(solid)
    :wxBrush.destroy(transparent)
    :wxMemoryDC.destroy(dc)
    bitmap
  end

  # Every mask coordinate is expressed in the unscaled 260x270 design space and
  # runs through AvatarGeometry, so the silhouette shrinks exactly like the CSS.
  defp draw_robot_mask(dc) do
    # Silhouette matching the monitor-headed robot, including its pickaxe.
    draw_rounded_rectangle(dc, {122, 108, 16, 18}, 4)

    draw_polygon(dc, [
      {90, 127},
      {170, 127},
      {180, 137},
      {180, 184},
      {169, 195},
      {91, 195},
      {80, 184},
      {80, 137}
    ])

    draw_rectangle(dc, {73, 153, 16, 27})
    draw_rectangle(dc, {171, 153, 16, 27})
    draw_rounded_rectangle(dc, {118, 188, 24, 16}, 4)

    draw_polygon(dc, [
      {109, 195},
      {151, 195},
      {158, 202},
      {158, 227},
      {152, 234},
      {108, 234},
      {102, 227},
      {102, 202}
    ])

    draw_polygon(dc, [{88, 198}, {106, 198}, {106, 232}, {101, 237}, {84, 233}, {84, 202}])

    draw_polygon(dc, [{154, 198}, {172, 198}, {176, 202}, {176, 233}, {159, 237}, {154, 232}])

    draw_polygon(dc, [{105, 226}, {125, 226}, {129, 230}, {129, 244}, {101, 244}, {101, 230}])

    draw_polygon(dc, [{135, 226}, {155, 226}, {159, 230}, {159, 244}, {131, 244}, {131, 230}])

    draw_polygon(dc, [
      {65, 186},
      {87, 181},
      {100, 190},
      {91, 200},
      {88, 238},
      {78, 238},
      {78, 201},
      {63, 199}
    ])

    # The name plate and usage meter are visible parts of the companion too.
    draw_polygon(dc, [
      {94, 229},
      {166, 229},
      {171, 234},
      {171, 248},
      {166, 253},
      {94, 253},
      {89, 248},
      {89, 234}
    ])

    draw_rectangle(dc, {74, 263, 112, 5})
  end

  defp draw_bubble_mask(dc, provider) do
    bubble_x = if provider == "claude", do: 28, else: 8
    draw_rounded_rectangle(dc, {bubble_x, 5, 224, 118}, 18)
    draw_polygon(dc, [{115, 108}, {145, 108}, {130, 138}])
  end

  defp draw_rectangle(dc, rect),
    do: :wxDC.drawRectangle(dc, AvatarGeometry.rect(rect))

  defp draw_rounded_rectangle(dc, rect, radius),
    do: :wxDC.drawRoundedRectangle(dc, AvatarGeometry.rect(rect), AvatarGeometry.size(radius))

  defp draw_polygon(dc, points),
    do: :wxDC.drawPolygon(dc, AvatarGeometry.points(points))

  defp position_window(frame, provider) do
    display = :wxDisplay.new(0)
    {x, y, width, height} = :wxDisplay.getClientArea(display)
    {window_width, window_height} = @window_size
    slot = if provider == "claude", do: 0, else: 1
    right_margin = 24 + slot * (window_width + 12)

    :wxWindow.move(
      frame,
      {x + width - window_width - right_margin, y + height - window_height - 24}
    )

    :wxDisplay.destroy(display)
  end
end
