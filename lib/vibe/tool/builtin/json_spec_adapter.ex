defmodule Vibe.Tool.Builtin.JSONSpecAdapter do
  @moduledoc """
  Import the static JSONSpec declarations of Vibe tools into Jido.
  Only application declarations can supply field names. The resulting Joi
  schema also projects required keys, bounds and descriptions for the model.
  """

  @behaviour Jido.Joi.Adapter
  alias Jido.Joi

  @impl true
  def schema(spec, []), do: {:ok, convert(spec, [])}

  defp convert(%{"properties" => fields, "required" => required}, opts) do
    properties =
      Map.new(fields, fn {name, spec} ->
        options = if doc = spec["description"], do: [description: doc], else: []
        field = convert(spec, options)

        {String.to_existing_atom(name),
         if(name in required, do: field, else: Joi.optional(field))}
      end)

    Joi.object(properties, [coerce: true, unrecognized_keys: :error] ++ opts)
  end

  defp convert(%{"type" => "array", "items" => items}, opts),
    do: Joi.list(convert(items, []), opts)

  defp convert(%{"type" => "object"}, opts), do: Joi.map(opts)
  defp convert(%{"enum" => values}, opts), do: Joi.enum(values, opts)
  defp convert(%{"type" => "string"}, opts), do: Joi.string(opts)
  defp convert(%{"type" => "boolean"}, opts), do: Joi.boolean(opts)

  defp convert(%{"type" => "integer", "minimum" => min}, opts),
    do: Joi.min(Joi.integer(opts), min)
end
