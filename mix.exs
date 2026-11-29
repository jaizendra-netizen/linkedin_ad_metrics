defmodule LinkedinAdMetrics.MixProject do
  use Mix.Project

  def project do
    [
      app: :linkedin_ad_metrics,
      version: "1.0.0",
      elixir: "~> 1.14",
      start_permanent: false,
      deps: [{:ex_doc, "~> 0.34", only: :dev, runtime: false}],
      docs: [main: "readme", extras: ["README.md"], source_url: "https://github.com/jaizendra-netizen/linkedin_ad_metrics", homepage_url: "https://www.onegtmlab.dev/glossary/linkedin-ads"],
      description: "Elixir library and Mix task that turns a CSV of ad campaign totals (impressions, clicks, spend, leads) into CTR, CPC, CPM, CPL and click-to-lead rate per campaign and in total.",
      package: [
        licenses: ["MIT"],
        files: ~w(lib test mix.exs README.md LICENSE),
        links: %{
          "GitHub" => "https://github.com/jaizendra-netizen/linkedin_ad_metrics",
          "Website" => "https://www.onegtmlab.dev/glossary/linkedin-ads"
        }
      ]
    ]
  end

  def application, do: [extra_applications: [:logger]]
end
