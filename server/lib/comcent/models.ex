defmodule Comcent.Models do
  @moduledoc """
  The AI model each feature talks to, in one place.

  Vendors retire models on their own schedule - OpenAI deprecated gpt-4.1 and
  gpt-4o-mini on 14 October 2026 and shuts them down on 14 January 2027 - and
  every such date used to mean editing string literals scattered across the
  call sites. The names live in `config :comcent, :models` instead, so a
  retirement is an environment variable (see config/runtime.exs) and a
  deployment can pin a different model without a build.
  """

  @doc """
  Returns the configured model name for a feature.

  Raises when the key is unknown, since a typo would otherwise reach the vendor
  as a nil model and fail as an opaque API error.

  ## Examples

      iex> Comcent.Models.name(:embedding)
      "text-embedding-3-small"
  """
  def name(key) when is_atom(key) do
    models = Application.get_env(:comcent, :models, %{})

    case Map.fetch(models, key) do
      {:ok, model} ->
        model

      :error ->
        raise ArgumentError,
              "unknown model key #{inspect(key)}. Known keys: #{inspect(Map.keys(models))}"
    end
  end
end
