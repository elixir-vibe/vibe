defmodule Vibe.Agent.Jido do
  @moduledoc "Jido agent server lifecycle bridge."
  use Jido, otp_app: :vibe, namespace: "vibe/coding"
end
