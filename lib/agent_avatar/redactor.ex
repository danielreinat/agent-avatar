defmodule AgentAvatar.Redactor do
  @moduledoc false

  @secret_flags ~r/(--?(?:api[-_]?key|token|password|secret|authorization)(?:=|\s+))(?:"[^"]*"|'[^']*'|\S+)/i
  @env_assignment ~r/(?<![A-Za-z0-9_])([A-Z][A-Z0-9_]*(?:KEY|TOKEN|SECRET|PASSWORD|AUTH)[A-Z0-9_]*)=(?:"[^"]*"|'[^']*'|\S+)/

  def command(nil), do: nil

  def command(value) when is_binary(value) do
    value
    |> String.replace(@secret_flags, "\\1[redacted]")
    |> String.replace(@env_assignment, "\\1=[redacted]")
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
    |> truncate(180)
  end

  def text(nil), do: nil

  def text(value) when is_binary(value) do
    value
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
    |> truncate(240)
  end

  def text(value), do: value |> inspect(limit: 10, printable_limit: 180) |> truncate(240)

  defp truncate(value, limit) when byte_size(value) <= limit, do: value
  defp truncate(value, limit), do: binary_part(value, 0, limit) <> "…"
end
