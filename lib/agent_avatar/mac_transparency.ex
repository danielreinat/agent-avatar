defmodule AgentAvatar.MacTransparency do
  @moduledoc false
  @on_load :load_nif

  def load_nif do
    path = :agent_avatar |> :code.priv_dir() |> Path.join("native/avatar_transparency")

    case :erlang.load_nif(String.to_charlist(path), 0) do
      :ok -> :ok
      {:error, _reason} -> :ok
    end
  end

  def make_transparent(_native_handle), do: :unsupported
  def configure_hit_testing(_native_handle, _provider, _bubble_visible), do: :unsupported
  def set_application_icon(_path), do: :unsupported
  def activate_application, do: :unsupported
  def quit_application, do: :unsupported
  def activate_iterm, do: :unsupported
  def loaded?, do: false
end
