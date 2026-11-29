defmodule Comcent.ModelsTest do
  use ExUnit.Case, async: true

  alias Comcent.Models

  describe "name/1" do
    test "every feature that talks to a vendor resolves to a model" do
      for key <- [:daily_summary, :chat_default, :embedding, :transcription] do
        name = Models.name(key)

        assert is_binary(name), "#{key} resolved to #{inspect(name)}"
        refute name == "", "#{key} resolved to an empty model name"
      end
    end

    test "transcription defaults to Deepgram's current model, not the legacy alias" do
      # "general" is a legacy alias, dearer and less accurate than Nova-3.
      # Only meaningful without an override exported into the test shell.
      if System.get_env("MODEL_TRANSCRIPTION") in [nil, ""] do
        assert Models.name(:transcription) == "nova-3"
      end
    end

    test "an unknown key raises rather than sending a nil model to the vendor" do
      assert_raise ArgumentError, ~r/unknown model key :sumary/, fn ->
        Models.name(:sumary)
      end
    end
  end
end
