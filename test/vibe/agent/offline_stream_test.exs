defmodule Vibe.OfflineStreamTest.Client do
  @behaviour Jido.AI.InferenceClient
  @impl true
  def stream_text(model, context, _) do
    {message, finish} =
      if Enum.any?(ReqLLM.Context.to_list(context), &(&1.role == :tool)) do
        [tool] = Enum.filter(ReqLLM.Context.to_list(context), &(&1.role == :tool))

        %{"content" => "defmodule Vibe.MixProject do"} =
          ReqLLM.ToolResult.output_from_message(tool)

        {ReqLLM.Context.assistant("done"), :stop}
      else
        call = ReqLLM.ToolCall.new("t1", "read", JSON.encode!(%{path: "mix.exs", limit_lines: 1}))
        {ReqLLM.Context.assistant("", tool_calls: [call]), :tool_calls}
      end

    response = %ReqLLM.Response{
      id: "local",
      model: model,
      context: context,
      message: message,
      finish_reason: finish,
      usage: %{input_tokens: 4, output_tokens: 3}
    }

    {:ok, ReqLLM.Cache.stream_response(response, ReqLLM.model!(model), context)}
  end

  for {name, arity} <- Jido.AI.InferenceClient.behaviour_info(:callbacks), name != :stream_text do
    @impl true
    def unquote(name)(unquote_splicing(Macro.generate_arguments(arity, __MODULE__))),
      do: raise("unexpected call")
  end
end

defmodule Vibe.OfflineStreamTest do
  use ExUnit.Case, async: false

  test "public ask streams a real file read through the registered callbacks" do
    {:ok, agent} = Vibe.start_link(model: "openai:gpt-4o-mini", session_id: Ecto.UUID.generate())
    on_exit(fn -> if Process.alive?(agent), do: Jido.stop_agent(Vibe.Agent.Jido, agent) end)
    owner = self()

    result =
      Vibe.ask(agent, "Read the first line",
        jido_ai_inference_client: __MODULE__.Client,
        on_result: &send(owner, {:content, &1}),
        on_tool_preparing: &send(owner, {:preparing, &1}),
        on_tool_started: &send(owner, {:started, &1}),
        on_tool_finished: &send(owner, {:finished, &1})
      )

    assert {:ok, answer} = result
    assert answer == "done" or match?(%{output: "done"}, answer)
    assert_received {:preparing, %{id: "t1", name: "read"}}
    assert_received {:started, %{id: "t1", status: :running}}
    assert_received {:finished, %{id: "t1", status: :ok}}
    assert_received {:content, "done"}
    refute_received {:started, _}
    refute_received {:content, _}
  end
end

# Hold an accepted call open until a second call times out on the same Agent.
defmodule Vibe.OfflineStreamTest.BarrierClient do
  @behaviour Jido.AI.InferenceClient
  @impl true
  def stream_text(model, context, _) do
    send(:vibe_barrier_owner, {:model_started, self()})

    receive do
      :release -> :ok
    after
      12_000 -> raise "barrier timeout"
    end

    response = %ReqLLM.Response{
      id: "barrier",
      model: model,
      context: context,
      finish_reason: :stop,
      message: ReqLLM.Context.assistant("First reply"),
      usage: %{input_tokens: 2, output_tokens: 2}
    }

    {:ok, ReqLLM.Cache.stream_response(response, ReqLLM.model!(model), context)}
  end

  for {name, arity} <- Jido.AI.InferenceClient.behaviour_info(:callbacks),
      {name, arity} != {:stream_text, 3} do
    @impl true
    def unquote(name)(unquote_splicing(Macro.generate_arguments(arity, __MODULE__))),
      do: raise("unexpected inference call")
  end
end

defmodule Vibe.OverlappingRequestsTest do
  use ExUnit.Case, async: false
  alias Vibe.OfflineStreamTest.BarrierClient

  test "a second request cannot clear the active stream callbacks" do
    Process.register(self(), :vibe_barrier_owner)

    {:ok, server} = Vibe.start_link(model: "openai:gpt-4o-mini")

    try do
      first =
        Task.async(fn ->
          Vibe.ask(server, "First",
            timeout: 15_000,
            jido_ai_inference_client: BarrierClient,
            on_result: &send(:vibe_barrier_owner, {:first, &1})
          )
        end)

      assert_receive {:model_started, task}, 5000

      second =
        Vibe.ask(server, "Second",
          timeout: 250,
          jido_ai_inference_client: BarrierClient,
          on_result: &send(:vibe_barrier_owner, {:second, &1})
        )

      assert {:error, _} = second
      send(task, :release)
      assert {:ok, _} = Task.await(first, 5000)
      assert_receive {:first, "First reply"}, 1000
      refute_received {:second, _}
      refute_received {:model_started, _}
    after
      Jido.stop_agent(Vibe.Agent.Jido, server)
    end
  end
end
