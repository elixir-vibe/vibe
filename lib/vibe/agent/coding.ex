defmodule Vibe.Agent.Coding do
  @moduledoc "Jido v3 ReAct coding agent with per-session model and stream configuration."
  use Jido.AI.Agent, name: "vibe_coding_agent"
  alias Jido.AgentServer

  ai do
    reasoning Jido.AI.Reasoning.ReAct do
      instructions("Assist with coding.")
    end

    tools do
      action(Vibe.Tool.Builtin.Read)
      action(Vibe.Tool.Builtin.Write)
      action(Vibe.Tool.Builtin.Edit)
      action(Vibe.Tool.Builtin.Eval)
      action(Vibe.Tool.Builtin.AST)
      action(Vibe.Tool.Builtin.LSP)
    end
  end

  def limits, do: %{model_calls: 64, tool_rounds: 32, tool_calls: 64, elapsed_ms: 3_600_000}

  def ask_sync(pid, prompt, opts) do
    opts = Keyword.merge(Vibe.Session.Processes.options(pid), opts)
    Vibe.Agent.Streaming.with_request(opts, fn id -> run_request(pid, prompt, opts, id) end)
  end

  defp run_request(pid, prompt, opts, id) do
    {:ok, bridge} = Vibe.Agent.Streaming.Plugin.start_link(id)

    try do
      tool_context = opts[:tool_context] || %{}

      input = %{
        input: model_input(prompt, tool_context),
        model: Vibe.Model.Selection.resolve(opts),
        stream: true,
        instructions: Vibe.Agent.Options.system_prompt(opts),
        limits: limits(),
        options:
          Map.new(
            Keyword.merge(
              Keyword.take(opts, [:provider_options, :temperature, :max_tokens]),
              opts[:llm_opts] || []
            )
          )
      }

      input =
        case opts[:allowed_tools] do
          nil -> input
          [] -> Map.put(input, :tool_policy, %{requirement: :disabled})
          names -> Map.put(input, :tool_policy, %{visible: Enum.map(names, &to_string/1)})
        end

      context =
        Map.merge(Map.delete(tool_context, :semantic_prompt_content), %{
          vibe_stream_id: id,
          jido_ai_dispatch: {:pid, target: bridge, delivery_mode: :sync}
        })

      context =
        if opts[:jido_ai_inference_client],
          do: Map.put(context, :jido_ai_inference_client, opts[:jido_ai_inference_client]),
          else: context

      case run_turn(pid, request_signal!(input), context, Keyword.get(opts, :timeout, 3_600_000)) do
        {:ok,
         %{status: :committed, reply: %{data: %{status: :completed, output: output} = reply}}} ->
          case reply[:usage] do
            usage when is_map(usage) and map_size(usage) > 0 ->
              {:ok, %{output: output, usage: usage}}

            _ ->
              {:ok, output}
          end

        {:ok, %{reply: %{data: data}}} ->
          {:error, data}

        {:ok, turn} ->
          {:error, turn.error || turn.status}

        error ->
          error
      end
    after
      GenServer.stop(bridge)
    end
  end

  defp model_input(prompt, context) do
    {:ok, %{messages: [%{content: content}]}} =
      Vibe.Agent.ImageRequestTransformer.transform_request(
        %{messages: [%{role: :user, content: prompt}]},
        nil,
        nil,
        context
      )

    case content do
      text when is_binary(text) ->
        text

      parts ->
        Enum.map(parts, fn
          %{type: :image, data: bytes, media_type: mime} ->
            %{type: :image_url, url: "data:#{mime};base64," <> Base.encode64(bytes)}

          part ->
            Map.from_struct(part)
        end)
    end
  end

  defp run_turn(pid, signal, context, timeout) do
    with %AgentServer.Pending{} = pending <-
           AgentServer.submit(pid, signal, context: context, admission_timeout: timeout) do
      case AgentServer.await(pending, timeout) do
        {:error, :timeout} ->
          AgentServer.abandon(pending)
          AgentServer.cancel_turn(pid, pending.turn_id)
          {:error, :timeout}

        result ->
          result
      end
    end
  end

  def cancel(pid, _) do
    case AgentServer.status(pid).active_turn_id do
      nil -> :ok
      id -> AgentServer.cancel_turn(pid, id)
    end
  catch
    :exit, _ -> {:error, :unavailable}
  end
end
