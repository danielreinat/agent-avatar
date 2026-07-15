defmodule Mix.Tasks.AgentAvatar.Uninstall do
  use Mix.Task

  @shortdoc "Retira los hooks de Agent Avatar y restaura claude-sounds"

  @impl true
  def run(_) do
    :ok = AgentAvatar.Install.uninstall()
    Mix.shell().info("Agent Avatar retirado; claude-sounds ha sido restaurado.")
  end
end
