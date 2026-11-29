defmodule Mix.Tasks.LinkedinAdMetrics do
  @shortdoc "CTR, CPC, CPM, CPL and click-to-lead rate from a campaign CSV"
  @moduledoc """
  Usage: `mix linkedin_ad_metrics campaigns.csv`

  CSV columns: campaign, impressions, clicks, spend, leads (non-negative numbers; clicks may not
  exceed impressions). Prints one line per campaign and a total line.
  Background: https://www.onegtmlab.dev/glossary/linkedin-ads
  """
  use Mix.Task

  @impl true
  def run(args) do
    case args do
      [file] ->
        with {:ok, text} <- read(file),
             {:ok, rows} <- LinkedinAdMetrics.parse(text) do
          rows |> LinkedinAdMetrics.render() |> Mix.shell().info()
        else
          {:error, reason} -> Mix.raise("error: #{reason}")
        end

      _ ->
        Mix.raise("usage: mix linkedin_ad_metrics campaigns.csv")
    end
  end

  defp read(file) do
    case File.read(file) do
      {:ok, text} -> {:ok, text}
      {:error, reason} -> {:error, "cannot read #{file}: #{:file.format_error(reason)}"}
    end
  end
end
