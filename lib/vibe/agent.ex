defmodule Vibe.Agent do
  @moduledoc """
  Convenience helpers for starting Vibe's Jido-backed coding agent.
  """

  alias Vibe.Agent.Options
  alias Vibe.Session.Store

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    with {:ok, opts} <- Options.resolve(opts),
         :ok <- Options.ensure_provider_credentials(opts) do
      with {:ok, pid} <-
             Jido.start_agent(Vibe.Agent.Jido, Vibe.Agent.Coding, id: Ecto.UUID.generate()),
           :ok <- Jido.AgentServer.await_ready(pid) do
        session_id = Keyword.get(opts, :session_id) || Vibe.Session.Store.new_id()
        Vibe.Session.Processes.register(pid, session_id, opts)
        {:ok, pid}
      end
    end
  end

  @spec ask(String.t(), keyword()) :: {:ok, term()} | {:error, term()}
  def ask(prompt, opts \\ []) when is_binary(prompt) do
    with {:ok, opts} <- Options.resolve(opts),
         {:ok, pid} <- start_link(opts) do
      try do
        ask_sync(pid, prompt, opts)
      after
        if Process.alive?(pid), do: Jido.stop_agent(Vibe.Agent.Jido, pid)
      end
    end
  end

  @spec ask_sync(pid() | atom(), String.t(), keyword()) :: {:ok, term()} | {:error, term()}
  def ask_sync(pid, prompt, opts \\ []) do
    session_id =
      Keyword.get(opts, :session_id) || Vibe.Session.Processes.session_id(pid) ||
        Vibe.Session.Store.new_id()

    Store.append_trajectory(:user_message, %{prompt: prompt}, session_id: session_id)

    result = Vibe.Agent.Coding.ask_sync(pid, prompt, opts)

    data =
      case result do
        {:ok, response} -> %{result: response}
        {:error, reason} -> %{error: inspect(reason)}
      end

    Store.append_trajectory(:assistant_message, data, session_id: session_id)

    if usage = Vibe.Model.Usage.from_response(result) do
      Store.append_trajectory(:llm_usage, usage, session_id: session_id)
    end

    result
  end
end
