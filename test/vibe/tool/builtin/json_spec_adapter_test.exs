defmodule Vibe.Tool.Builtin.JSONSpecAdapterTest do
  use ExUnit.Case, async: true
  alias Vibe.Tool.Builtin

  test "the exported tool properties match the original JSONSpec declarations" do
    for action <- [
          Builtin.Read,
          Builtin.Edit,
          Builtin.Write,
          Builtin.Eval,
          Builtin.AST,
          Builtin.LSP,
          Vibe.Plugins.Question.Action
        ] do
      spec = action.schema() |> Jido.Joi.to_json_schema() |> Jason.encode!() |> Jason.decode!()
      assert canonical(spec) == canonical(action.json_schema())
    end
  end

  test "validate nested provider input, bounds, enums and unknown keys" do
    assert {:ok, %{edits: [%{oldText: "a", newText: "b"}]}} =
             Jido.Joi.parse(Builtin.Edit.schema(), %{
               "path" => "demo",
               "edits" => [%{"oldText" => "a", "newText" => "b"}]
             })

    assert {:error, _} = Jido.Joi.parse(Builtin.Read.schema(), %{path: "x", limit_bytes: 0})
    assert {:error, _} = Jido.Joi.parse(Builtin.AST.schema(), %{action: "unknown"})
    assert {:error, _} = Jido.Joi.parse(Builtin.Eval.schema(), %{code: "1", extra: true})
  end

  defp canonical(map) when is_map(map) do
    map
    |> Map.delete("$schema")
    |> Map.new(fn
      {"required", keys} -> {"required", Enum.sort(keys)}
      {key, value} -> {key, canonical(value)}
    end)
  end

  defp canonical(value), do: value
end
