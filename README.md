# Agent Avatar

Un compañero flotante para iTerm2 que convierte la actividad de **Codex** y
**Claude Code** en avatares expresivos, mensajes legibles, sonidos y accesos
directos a la sesión correcta de terminal.

## Qué hace

- Muestra un avatar independiente para Codex y otro para Claude Code.
- Distingue entre trabajando, esperando confirmación, agente enviado, tarea
  terminada y error.
- Enseña qué herramienta o comando necesita atención sin guardar prompts ni
  resultados completos.
- Al hacer clic en un avatar o evento abre exactamente el pane de iTerm2 que
  originó la notificación.
- Reutiliza los sonidos instalados de `claude-sounds` y evita reproducirlos dos
  veces.
- Arranca al iniciar sesión en macOS y mantiene un historial local de 100
  eventos.

## Arquitectura

```text
Codex hooks ─┐
             ├─ avatar-hook ─ Unix socket 0600 ─ OTP Tracker ─ LiveView/wx
Claude hooks ┘                                      ├─ SQLite local
                                                   ├─ afplay + claude-sounds
                                                   └─ iterm2:///reveal
```

El bridge del hook termina rápido y falla de forma abierta: si el avatar no
está arrancado nunca bloquea Codex ni Claude Code. El endpoint Phoenix escucha
únicamente en `127.0.0.1` y usa un puerto dinámico.

## Instalación

Requisitos: macOS, iTerm2, Elixir 1.19/OTP 27 y `ncat` (paquete `nmap` de
Homebrew). Desde el directorio del proyecto:

```sh
mix deps.get
MIX_ENV=prod mix compile
MIX_ENV=prod mix assets.deploy
MIX_ENV=prod mix release --overwrite
mix agent_avatar.install
```

La instalación crea:

- `~/Library/Application Support/AgentAvatar/` para socket, base de datos,
  secreto y bridge.
- `~/Library/LaunchAgents/com.danielreina.agent-avatar.plist` para el arranque
  automático.
- Entradas de hooks en `~/.codex/hooks.json` y `~/.claude/settings.json`.
- Backups fechados de ambos JSON antes de modificarlos.

Codex puede pedir una única vez que se confíen los hooks nuevos; se revisan con
`/hooks`. Claude Code los carga al iniciar la siguiente sesión.

## Sonidos

No se copian ni redistribuyen audios. Se leen directamente desde
`~/.claude/plugins/claude-sounds/sounds`:

| Evento | Archivo |
|---|---|
| Sesión iniciada | `session-start.mp3` |
| Confirmación o respuesta necesaria | `alarm.mp3` |
| Agente enviado | `acknowledged.mp3` |
| Tarea terminada | `task-complete.mp3` |
| Error | `error.mp3` |

El botón `♪` permite silenciarlos sin desactivar el avatar.

## Desarrollo y verificación

```sh
mix phx.server
mix test
mix precommit
scripts/demo-events.sh
```

`scripts/demo-events.sh` simula una sesión, trabajo, un subagente y una petición
de confirmación. Los logs del servicio instalado están en
`~/Library/Logs/AgentAvatar/`.

## Desinstalación

```sh
mix agent_avatar.uninstall
```

Esto detiene el LaunchAgent, retira solamente los hooks de Agent Avatar y
restaura los handlers de sonido originales de `claude-sounds`. No elimina el
historial SQLite ni los backups.
