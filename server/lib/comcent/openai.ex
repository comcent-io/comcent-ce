defmodule Comcent.OpenAI do
  require Logger
  alias Comcent.Models
  alias HTTPoison

  @doc """
  Whether an OpenAI API key is set. It is optional (OPENAI_API_KEY): without
  it, promises, labels, daily summaries and search indexing are skipped.
  """
  def configured? do
    (Application.get_env(:comcent, :openai) || [])[:api_key] not in [nil, ""]
  end

  def embed_text(text) do
    config = Application.get_env(:comcent, :openai)
    openai_api_key = config[:api_key]
    url = "#{config[:base_url] || "https://api.openai.com"}/v1/embeddings"

    headers = [
      {"Content-Type", "application/json"},
      {"Authorization", "Bearer #{openai_api_key}"}
    ]

    body =
      Jason.encode!(%{
        "input" => text,
        "model" => Models.name(:embedding)
      })

    case HTTPoison.post(url, body, headers) do
      {:ok, %HTTPoison.Response{status_code: 200, body: resp_body}} ->
        case Jason.decode(resp_body) do
          {:ok, %{"data" => [%{"embedding" => embedding} | _]}} ->
            {:ok, embedding}

          {:ok, %{"error" => error}} ->
            {:error, error}

          error ->
            {:error, error}
        end

      {:ok, %HTTPoison.Response{status_code: code, body: resp_body}} ->
        {:error, %{status: code, body: resp_body}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Sends a chat completion request to OpenAI API
  """
  def chat_completion(messages, temperature \\ 0, model \\ Models.name(:chat_default)) do
    config = Application.get_env(:comcent, :openai)
    openai_api_key = config[:api_key]
    url = "#{config[:base_url] || "https://api.openai.com"}/v1/chat/completions"

    headers = [
      {"Content-Type", "application/json"},
      {"Authorization", "Bearer #{openai_api_key}"}
    ]

    body = chat_body(model, messages, temperature)

    case HTTPoison.post(url, body, headers, timeout: 30_000, recv_timeout: 30_000) do
      {:ok, %HTTPoison.Response{status_code: 200, body: resp_body}} ->
        case Jason.decode(resp_body) do
          {:ok, %{"choices" => [%{"message" => %{"content" => content}} | _]}} ->
            {:ok, content}

          {:ok, %{"error" => error}} ->
            Logger.error("OpenAI API error: #{inspect(error)}")
            {:error, error}

          error ->
            Logger.error("Failed to decode OpenAI response: #{inspect(error)}")
            {:error, error}
        end

      {:ok, %HTTPoison.Response{status_code: code, body: resp_body}} ->
        Logger.error("OpenAI API error: Status #{code}, Body: #{inspect(resp_body)}")
        {:error, %{status: code, body: resp_body}}

      {:error, reason} ->
        Logger.error("HTTP request to OpenAI failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  # Every chat call here is an extraction or summary over a transcript, where a
  # reasoning model's hidden "thinking" adds nothing but latency and output
  # tokens (billed as output). On a promise-extraction prompt with a ~950-token
  # transcript, gpt-6-luna at its default (medium) effort took 10.5 s, spent
  # 643 reasoning tokens and invented a fourth promise; with effort "none" it
  # took 1.7 s and found the right three.
  #
  # With reasoning on, luna models reject any temperature but the default (1)
  # with a 400, so temperature is only sent when reasoning is off. Models that
  # do not reason ignore reasoning_effort.
  defp chat_body(model, messages, temperature) do
    effort = (Application.get_env(:comcent, :openai) || [])[:reasoning_effort] || "none"

    %{"model" => model, "messages" => messages, "reasoning_effort" => effort}
    |> then(fn body ->
      if effort == "none", do: Map.put(body, "temperature", temperature), else: body
    end)
    |> Jason.encode!()
  end
end
