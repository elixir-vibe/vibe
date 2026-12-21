defmodule Vibe.Tool.Builtin.Write do
  @moduledoc "Model-facing file write tool."
  import JSONSpec

  @schema schema(
            %{
              required(:path) => String.t(),
              required(:content) => String.t()
            },
            doc: [path: "Path to write", content: "Full file content"]
          )

  use Jido.Action,
    name: "write",
    description: "Create or overwrite a text file. Returns a line-numbered diff of the write.",
    schema: Jido.Joi.from!(Vibe.Tool.Builtin.JSONSpecAdapter, @schema)

  def json_schema, do: @schema

  @impl true
  def run(params, context) do
    params = JSONSpec.atomize(@schema, params)

    Vibe.Tool.PluginHooks.run(:write, params, context, fn params ->
      params.path
      |> Vibe.Files.write_file(params.content)
      |> transport_result()
    end)
  end

  defp transport_result({:ok, result}), do: {:ok, Vibe.Tool.Transport.Result.from_result(result)}
  defp transport_result(other), do: other
end
