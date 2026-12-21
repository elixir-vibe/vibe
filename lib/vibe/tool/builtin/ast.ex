defmodule Vibe.Tool.Builtin.AST do
  @moduledoc "Model-facing AST search and replace tool."
  import JSONSpec

  @schema schema(
            %{
              required(:action) => :search | :search_many | :replace | :diff,
              optional(:path) => String.t(),
              optional(:pattern) => String.t(),
              optional(:patterns) => map(),
              optional(:replacement) => String.t(),
              optional(:old_file) => String.t(),
              optional(:new_file) => String.t(),
              optional(:old_source) => String.t(),
              optional(:new_source) => String.t(),
              optional(:inside) => String.t(),
              optional(:not_inside) => String.t(),
              optional(:dry_run) => boolean(),
              optional(:allow_broad) => boolean(),
              optional(:limit) => non_neg_integer()
            },
            doc: [
              action: "search, replace, or diff",
              path: "File or directory path(s) for search/replace",
              pattern: "ExAST pattern",
              patterns:
                "Map or keyword-style object of pattern names to ExAST patterns for search_many",
              replacement: "ExAST replacement template",
              dry_run: "Preview replacements without writing"
            ]
          )

  use Jido.Action,
    name: "ast",
    description:
      "Structural Elixir search/replace/diff via ExAST. Use search_many for multiple patterns over the same files.",
    schema: Jido.Joi.from!(Vibe.Tool.Builtin.JSONSpecAdapter, @schema)

  def json_schema, do: @schema

  @impl true
  def run(params, context) do
    params = JSONSpec.atomize(@schema, params)

    Vibe.Tool.PluginHooks.run(:ast, params, context, fn params ->
      case Vibe.Code.AST.run(params) do
        {:ok, result} -> {:ok, Vibe.Tool.Output.limit_value(result)}
        other -> other
      end
    end)
  end
end
