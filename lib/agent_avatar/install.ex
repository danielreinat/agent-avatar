defmodule AgentAvatar.Install do
  @moduledoc false

  @codex_events ~w(SessionStart UserPromptSubmit PermissionRequest PreToolUse PostToolUse SubagentStart SubagentStop Stop)
  @claude_events ~w(SessionStart UserPromptSubmit PermissionRequest Notification PreToolUse PostToolUse PostToolUseFailure SubagentStart SubagentStop TaskCreated TaskCompleted Stop StopFailure SessionEnd)
  @launch_label "com.danielreina.agent-avatar"

  def install(project_root \\ File.cwd!()) do
    home = System.user_home!()
    support_dir = Path.join(home, "Library/Application Support/AgentAvatar")
    install_dir = Path.join(support_dir, "bin")
    hook_path = Path.join(install_dir, "avatar-hook")
    statusline_path = Path.join(install_dir, "claude-statusline")
    File.mkdir_p!(install_dir)
    File.cp!(Path.join(project_root, "scripts/avatar-hook.sh"), hook_path)
    File.cp!(Path.join(project_root, "scripts/claude-statusline.sh"), statusline_path)
    File.chmod!(hook_path, 0o755)
    File.chmod!(statusline_path, 0o755)

    codex_path = Path.join(home, ".codex/hooks.json")
    claude_path = Path.join(home, ".claude/settings.json")

    update_hooks(codex_path, @codex_events, hook_path, "codex", false)
    update_hooks(claude_path, @claude_events, hook_path, "claude", true)
    install_claude_statusline(claude_path, statusline_path, support_dir)
    application = install_application(project_root)
    launch_agent = install_launch_agent(project_root)

    {:ok,
     %{
       hook_path: hook_path,
       statusline_path: statusline_path,
       codex: codex_path,
       claude: claude_path,
       application: application,
       launch_agent: launch_agent
     }}
  end

  def uninstall do
    home = System.user_home!()
    support_dir = Path.join(home, "Library/Application Support/AgentAvatar")
    hook_path = Path.join(support_dir, "bin/avatar-hook")
    statusline_path = Path.join(support_dir, "bin/claude-statusline")
    claude_path = Path.join(home, ".claude/settings.json")
    remove_hooks(Path.join(home, ".codex/hooks.json"), hook_path)
    remove_hooks(claude_path, hook_path)
    restore_claude_statusline(claude_path, statusline_path, support_dir)
    restore_claude_sounds(claude_path)
    File.rm(hook_path)
    File.rm(statusline_path)
    uninstall_launch_agent()
    File.rm_rf(application_path(home))
    :ok
  end

  defp install_claude_statusline(settings_path, statusline_path, support_dir) do
    config = read_json(settings_path)
    current = Map.get(config, "statusLine")
    command = quote_path(statusline_path)

    unless statusline_wrapper?(current, statusline_path) do
      original_json = Path.join(support_dir, "claude-statusline-original.json")
      original_command = Path.join(support_dir, "claude-statusline-original-command")
      File.write!(original_json, Jason.encode!(current))
      File.chmod!(original_json, 0o600)

      case current do
        %{"type" => "command", "command" => existing} when is_binary(existing) ->
          File.write!(original_command, existing)
          File.chmod!(original_command, 0o600)

        _ ->
          File.rm(original_command)
      end

      backup(settings_path)

      statusline =
        if(is_map(current), do: current, else: %{})
        |> Map.merge(%{"type" => "command", "command" => command})

      atomic_json(settings_path, Map.put(config, "statusLine", statusline))
    end
  end

  defp restore_claude_statusline(settings_path, statusline_path, support_dir) do
    config = read_json(settings_path)
    current = Map.get(config, "statusLine")
    original_json = Path.join(support_dir, "claude-statusline-original.json")
    original_command = Path.join(support_dir, "claude-statusline-original-command")

    if statusline_wrapper?(current, statusline_path) and File.regular?(original_json) do
      original = original_json |> File.read!() |> Jason.decode!()

      restored =
        if is_nil(original),
          do: Map.delete(config, "statusLine"),
          else: Map.put(config, "statusLine", original)

      backup(settings_path)
      atomic_json(settings_path, restored)
    end

    File.rm(original_json)
    File.rm(original_command)
  end

  defp statusline_wrapper?(%{"command" => command}, statusline_path)
       when is_binary(command),
       do: String.contains?(command, statusline_path)

  defp statusline_wrapper?(_, _), do: false

  defp install_launch_agent(project_root) do
    home = System.user_home!()
    release = Path.join(project_root, "_build/prod/rel/agent_avatar/bin/agent_avatar")

    unless File.regular?(release) do
      raise "No existe el release de producción en #{release}. Ejecuta MIX_ENV=prod mix release."
    end

    logs = Path.join(home, "Library/Logs/AgentAvatar")
    plist = Path.join(home, "Library/LaunchAgents/#{@launch_label}.plist")
    File.mkdir_p!(logs)
    File.mkdir_p!(Path.dirname(plist))

    body = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
      <key>Label</key>
      <string>#{@launch_label}</string>
      <key>ProgramArguments</key>
      <array>
        <string>#{xml_escape(release)}</string>
        <string>start</string>
      </array>
      <key>WorkingDirectory</key>
      <string>#{xml_escape(project_root)}</string>
      <key>RunAtLoad</key>
      <true/>
      <key>KeepAlive</key>
      <false/>
      <key>ProcessType</key>
      <string>Interactive</string>
      <key>StandardOutPath</key>
      <string>#{xml_escape(Path.join(logs, "stdout.log"))}</string>
      <key>StandardErrorPath</key>
      <string>#{xml_escape(Path.join(logs, "stderr.log"))}</string>
    </dict>
    </plist>
    """

    File.write!(plist, body)
    restart_launch_agent(plist)
    plist
  end

  defp install_application(project_root) do
    home = System.user_home!()
    release = Path.join(project_root, "_build/prod/rel/agent_avatar/bin/agent_avatar")
    application = application_path(home)
    contents = Path.join(application, "Contents")
    executable_dir = Path.join(contents, "MacOS")
    resources = Path.join(contents, "Resources")
    executable = Path.join(executable_dir, "Agent Avatar")

    File.mkdir_p!(executable_dir)
    File.mkdir_p!(resources)
    File.cp!(Path.join(project_root, "priv/app_icon.icns"), Path.join(resources, "AppIcon.icns"))

    File.write!(Path.join(contents, "Info.plist"), application_plist())
    File.write!(executable, application_launcher(release))
    File.chmod!(executable, 0o755)
    application
  end

  defp application_path(home), do: Path.join(home, "Applications/Agent Avatar.app")

  defp application_plist do
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
      <key>CFBundleDisplayName</key>
      <string>Agent Avatar</string>
      <key>CFBundleExecutable</key>
      <string>Agent Avatar</string>
      <key>CFBundleIconFile</key>
      <string>AppIcon</string>
      <key>CFBundleIdentifier</key>
      <string>#{@launch_label}</string>
      <key>CFBundleName</key>
      <string>Agent Avatar</string>
      <key>CFBundlePackageType</key>
      <string>APPL</string>
      <key>CFBundleShortVersionString</key>
      <string>0.1.0</string>
      <key>LSMinimumSystemVersion</key>
      <string>13.0</string>
      <key>NSHighResolutionCapable</key>
      <true/>
    </dict>
    </plist>
    """
  end

  defp application_launcher(release) do
    """
    #!/bin/sh
    LABEL=#{shell_quote(@launch_label)}
    DOMAIN="gui/$(/usr/bin/id -u)"
    RELEASE=#{shell_quote(release)}

    if /bin/launchctl print "$DOMAIN/$LABEL" 2>/dev/null | /usr/bin/grep -q "state = running"; then
      "$RELEASE" rpc 'AgentAvatar.WindowStyler.show()' >/dev/null 2>&1 || true
    else
      /bin/launchctl kickstart "$DOMAIN/$LABEL" >/dev/null 2>&1
    fi
    """
  end

  defp uninstall_launch_agent do
    plist = Path.join(System.user_home!(), "Library/LaunchAgents/#{@launch_label}.plist")

    if File.exists?(plist) do
      System.cmd("/bin/launchctl", ["bootout", launch_domain(), plist], stderr_to_stdout: true)
      File.rm(plist)
    end
  end

  defp restart_launch_agent(plist) do
    System.cmd("/bin/launchctl", ["bootout", launch_domain(), plist], stderr_to_stdout: true)

    case System.cmd("/bin/launchctl", ["bootstrap", launch_domain(), plist],
           stderr_to_stdout: true
         ) do
      {_, 0} -> :ok
      {output, status} -> raise "launchctl bootstrap falló (#{status}): #{String.trim(output)}"
    end
  end

  defp launch_domain do
    {uid, 0} = System.cmd("/usr/bin/id", ["-u"])
    "gui/#{String.trim(uid)}"
  end

  defp xml_escape(value) do
    value
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
    |> String.replace("'", "&apos;")
  end

  defp update_hooks(path, events, hook_path, provider, remove_sounds?) do
    config = read_json(path)
    backup(path)
    hooks = Map.get(config, "hooks", %{})
    hooks = if remove_sounds?, do: remove_sound_handlers(hooks), else: hooks
    command = quote_path(hook_path) <> " " <> provider

    hooks =
      Enum.reduce(events, hooks, fn event, acc ->
        groups = Map.get(acc, event, []) |> remove_command(command)
        group = %{"hooks" => [%{"type" => "command", "command" => command, "timeout" => 2}]}
        Map.put(acc, event, groups ++ [group])
      end)

    atomic_json(path, Map.put(config, "hooks", hooks))
  end

  defp remove_hooks(path, hook_path) do
    config = read_json(path)
    hooks = Map.get(config, "hooks", %{})

    hooks =
      Map.new(hooks, fn {event, groups} ->
        {event, Enum.reject(clean_groups(groups, hook_path), &(Map.get(&1, "hooks", []) == []))}
      end)

    backup(path)
    atomic_json(path, Map.put(config, "hooks", hooks))
  end

  defp restore_claude_sounds(path) do
    plugin = Path.join(System.user_home!(), ".claude/plugins/claude-sounds/hooks/play-sound.sh")

    if File.regular?(plugin) do
      config = read_json(path)
      hooks = Map.get(config, "hooks", %{})

      mappings = %{
        "SessionStart" => "session-start",
        "Stop" => "task-complete",
        "Notification" => "acknowledged"
      }

      hooks =
        Enum.reduce(mappings, hooks, fn {event, sound}, acc ->
          command = quote_path(plugin) <> " " <> sound
          groups = Map.get(acc, event, []) |> remove_command(command)

          Map.put(
            acc,
            event,
            groups ++ [%{"hooks" => [%{"type" => "command", "command" => command}]}]
          )
        end)

      atomic_json(path, Map.put(config, "hooks", hooks))
    end
  end

  defp remove_sound_handlers(hooks),
    do:
      Map.new(hooks, fn {event, groups} ->
        {event, clean_groups(groups, "claude-sounds/hooks/play-sound.sh")}
      end)

  defp clean_groups(groups, needle) do
    Enum.map(groups, fn group ->
      handlers =
        Enum.reject(
          Map.get(group, "hooks", []),
          &String.contains?(Map.get(&1, "command", ""), needle)
        )

      Map.put(group, "hooks", handlers)
    end)
    |> Enum.reject(&(Map.get(&1, "hooks", []) == []))
  end

  defp remove_command(groups, command), do: clean_groups(groups, command)

  defp read_json(path) do
    case File.read(path) do
      {:ok, content} -> Jason.decode!(content)
      {:error, :enoent} -> %{}
    end
  end

  defp backup(path) do
    if File.regular?(path) do
      stamp = Calendar.strftime(DateTime.utc_now(), "%Y%m%d%H%M%S%f")
      File.cp!(path, path <> ".agent-avatar.#{stamp}.bak")
    end
  end

  defp atomic_json(path, data) do
    File.mkdir_p!(Path.dirname(path))
    temp = path <> ".agent-avatar.tmp"
    File.write!(temp, Jason.encode_to_iodata!(data, pretty: true))
    File.rename!(temp, path)
  end

  defp quote_path(path), do: ~s("#{path}")

  defp shell_quote(value), do: "'" <> String.replace(value, "'", "'\"'\"'") <> "'"
end
