defmodule Mix.Tasks.AgentAvatar.Install do
  use Mix.Task

  @shortdoc "Instala los hooks locales de Agent Avatar"

  @impl true
  def run(_) do
    {:ok, result} = AgentAvatar.Install.install()
    Mix.shell().info("Hook instalado en #{result.hook_path}")
    Mix.shell().info("Medidor de Claude instalado en #{result.statusline_path}")
    Mix.shell().info("Claude Code configurado en #{result.claude}")
    Mix.shell().info("Aplicación instalada en #{result.application}")
    Mix.shell().info("Avatar iniciado y registrado en #{result.launch_agent}")

    Mix.shell().info(
      "Codex configurado en #{result.codex}; revisa y confía los hooks una vez con /hooks."
    )
  end
end
