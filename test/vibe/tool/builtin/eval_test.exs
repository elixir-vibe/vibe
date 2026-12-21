defmodule Vibe.Tool.Builtin.EvalTest do
  use ExUnit.Case, async: false

  test "default timeout leaves long command timeouts to Cmd.run" do
    assert Vibe.Tool.Builtin.Eval.default_timeout_ms() == 86_400_000
  end

  test "JSONSpec and Joi accept the same input keys" do
    for input <- [%{"code" => "1 + 1"}, %{code: "1 + 1"}] do
      assert %{code: "1 + 1"} = JSONSpec.atomize(Vibe.Tool.Builtin.Eval.json_schema(), input)
      assert {:ok, %{code: "1 + 1"}} = Jido.Joi.parse(Vibe.Tool.Builtin.Eval.schema(), input)
    end
  end

  test "uses session id from tool context for stateful eval" do
    session_id = "action-eval-#{System.unique_integer([:positive])}"
    File.rm(Vibe.Session.Store.path(session_id))
    on_exit(fn -> File.rm(Vibe.Session.Store.path(session_id)) end)

    assert {:ok, %{output: "query"}} =
             Vibe.Tool.Builtin.Eval.run(%{"code" => ~s(query = "query")}, %{
               session_id: session_id
             })

    assert {:ok, %{output: "query docs"}} =
             Vibe.Tool.Builtin.Eval.run(%{"code" => ~s(query <> " docs")}, %{
               session_id: session_id
             })
  end

  test "falls back to one-off eval when tool context has no session id" do
    assert {:ok, %{output: "2"}} = Vibe.Tool.Builtin.Eval.run(%{"code" => "1 + 1"}, %{})
  end

  test "evaluation failures are serializable tool results, not action crashes" do
    session_id = "action-eval-error-#{System.unique_integer([:positive])}"
    File.rm(Vibe.Session.Store.path(session_id))
    on_exit(fn -> File.rm(Vibe.Session.Store.path(session_id)) end)

    assert {:ok, %{error: error}} =
             Vibe.Tool.Builtin.Eval.run(%{"code" => ~s(raise "intentional")}, %{
               session_id: session_id
             })

    assert error =~ "intentional"
    assert Jason.encode!(%{ok: true, result: %{error: error}})
  end
end
