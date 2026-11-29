defmodule LinkedinAdMetrics do
  @moduledoc """
  Ad performance metrics from a CSV with the columns `campaign,impressions,clicks,spend,leads`.

  `impressions`, `clicks` and `leads` are non-negative whole numbers; `spend` is a non-negative
  number with an optional decimal part (no currency symbol, no thousands separator). Clicks may
  not exceed impressions.

  Per campaign and in total:

    * CTR % = clicks / impressions * 100
    * CPC = spend / clicks
    * CPM = spend / impressions * 1000
    * CPL = spend / leads
    * click-to-lead % = leads / clicks * 100

  Any ratio with a zero denominator prints `n/a`. Money and percentages are shown to 2 decimals,
  rounded half up. The arithmetic is exact (integers and exact decimal spend), so there is no
  floating point drift.
  """

  @type spend :: {non_neg_integer(), pos_integer()}
  @type row :: %{
          campaign: String.t(),
          impressions: non_neg_integer(),
          clicks: non_neg_integer(),
          spend: spend,
          leads: non_neg_integer()
        }

  @columns ~w(campaign impressions clicks spend leads)

  @doc "Parse the CSV text into campaign rows (file order)."
  @spec parse(String.t()) :: {:ok, [row]} | {:error, String.t()}
  def parse(text) do
    lines =
      text
      |> String.replace_prefix("﻿", "")
      |> String.split(~r/\r?\n/)
      |> Enum.with_index(1)
      |> Enum.reject(fn {l, _} -> String.trim(l) == "" end)

    case lines do
      [] ->
        {:error, "empty input"}

      [{header, _} | rows] ->
        cols = header |> split_row() |> Enum.map(&String.downcase/1)
        missing = Enum.reject(@columns, &(&1 in cols))

        cond do
          missing != [] -> {:error, "missing columns: #{Enum.join(missing, ", ")} (columns needed: #{Enum.join(@columns, ", ")})"}
          rows == [] -> {:error, "no campaign rows"}
          true -> build(rows, cols)
        end
    end
  end

  defp build(rows, cols) do
    rows
    |> Enum.reduce_while({:ok, []}, fn {row, line}, {:ok, acc} ->
      case build_row(cols, split_row(row), line) do
        {:ok, r} -> {:cont, {:ok, [r | acc]}}
        err -> {:halt, err}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      err -> err
    end
  end

  defp build_row(cols, fields, line) do
    if length(fields) != length(cols) do
      {:error, "line #{line}: expected #{length(cols)} fields, found #{length(fields)}"}
    else
      m = Map.new(Enum.zip(cols, fields))

      with :ok <- name(m["campaign"], line),
           {:ok, imp} <- whole(m["impressions"], "impressions", line),
           {:ok, clk} <- whole(m["clicks"], "clicks", line),
           {:ok, spend} <- money(m["spend"], line),
           {:ok, leads} <- whole(m["leads"], "leads", line),
           :ok <- clicks_within(clk, imp, m["campaign"], line) do
        {:ok, %{campaign: m["campaign"], impressions: imp, clicks: clk, spend: spend, leads: leads}}
      end
    end
  end

  defp name("", line), do: {:error, "line #{line}: campaign name is empty"}
  defp name(_, _), do: :ok

  defp whole(value, column, line) do
    if value =~ ~r/^\d+$/,
      do: {:ok, String.to_integer(value)},
      else: {:error, "line #{line}: #{column} must be a non-negative whole number, got #{inspect(value)}"}
  end

  defp money(value, line) do
    case Regex.run(~r/^(\d+)(?:\.(\d+))?$/, value) do
      [_, int] -> {:ok, {String.to_integer(int), 1}}
      [_, int, frac] -> {:ok, {String.to_integer(int <> frac), Integer.pow(10, String.length(frac))}}
      _ -> {:error, "line #{line}: spend must be a non-negative number like 480 or 480.50, got #{inspect(value)}"}
    end
  end

  defp clicks_within(clicks, impressions, campaign, line) do
    if clicks > impressions,
      do: {:error, "line #{line}: campaign #{inspect(campaign)} has more clicks (#{clicks}) than impressions (#{impressions})"},
      else: :ok
  end

  @doc "Sum of all rows as a total row named `Total`."
  @spec total([row]) :: row
  def total(rows) do
    %{
      campaign: "Total",
      impressions: rows |> Enum.map(& &1.impressions) |> Enum.sum(),
      clicks: rows |> Enum.map(& &1.clicks) |> Enum.sum(),
      spend: Enum.reduce(rows, {0, 1}, fn %{spend: s}, acc -> add(acc, s) end),
      leads: rows |> Enum.map(& &1.leads) |> Enum.sum()
    }
  end

  defp add({n1, d1}, {n2, d2}), do: {n1 * d2 + n2 * d1, d1 * d2}

  @doc "The five metrics of one row as display strings."
  @spec metrics(row) :: %{ctr: String.t(), cpc: String.t(), cpm: String.t(), cpl: String.t(), click_to_lead: String.t()}
  def metrics(%{impressions: imp, clicks: clk, spend: {sn, sd}, leads: leads}) do
    %{
      ctr: ratio(clk, 1, imp, 100, 2),
      cpc: ratio(sn, sd, clk, 1, 2),
      cpm: ratio(sn, sd, imp, 1000, 2),
      cpl: ratio(sn, sd, leads, 1, 2),
      click_to_lead: ratio(leads, 1, clk, 100, 2)
    }
  end

  @doc """
  `(num_n / num_d) / den * mult` computed exactly with integers, rounded half up to `decimals`
  places. Returns `"n/a"` when `den` is zero.
  """
  @spec ratio(integer(), pos_integer(), integer(), integer(), non_neg_integer()) :: String.t()
  def ratio(_num_n, _num_d, 0, _mult, _decimals), do: "n/a"

  def ratio(num_n, num_d, den, mult, decimals) do
    scale = Integer.pow(10, decimals)
    n = num_n * mult * scale
    d = num_d * den
    rounded = div(n * 2 + d, 2 * d)
    digits = rounded |> Integer.to_string() |> String.pad_leading(decimals + 1, "0")
    {int, frac} = String.split_at(digits, -decimals)
    int <> "." <> frac
  end

  @doc "Money to 2 decimals, rounded half up."
  @spec money_string(spend) :: String.t()
  def money_string({n, d}), do: ratio(n, d, 1, 1, 2)

  @doc "Printable table: one line per campaign plus a total line."
  @spec render([row]) :: String.t()
  def render(rows) do
    header = ["campaign", "impressions", "clicks", "spend", "leads", "CTR %", "CPC", "CPM", "CPL", "click-to-lead %"]

    body =
      Enum.map(rows ++ [total(rows)], fn r ->
        m = metrics(r)

        [
          r.campaign,
          Integer.to_string(r.impressions),
          Integer.to_string(r.clicks),
          money_string(r.spend),
          Integer.to_string(r.leads),
          m.ctr,
          m.cpc,
          m.cpm,
          m.cpl,
          m.click_to_lead
        ]
      end)

    table([header | body]) |> Enum.join("\n") |> Kernel.<>("\n")
  end

  defp table(rows) do
    widths =
      rows
      |> Enum.zip_with(& &1)
      |> Enum.map(fn col -> col |> Enum.map(&String.length/1) |> Enum.max() end)

    last = length(rows)

    rows
    |> Enum.with_index(1)
    |> Enum.flat_map(fn {row, i} ->
      line =
        row
        |> Enum.zip(widths)
        |> Enum.with_index()
        |> Enum.map(fn {{cell, w}, idx} -> if idx == 0, do: String.pad_trailing(cell, w), else: String.pad_leading(cell, w) end)
        |> Enum.join("  ")

      cond do
        i == 1 -> [line]
        i == last -> [String.duplicate("-", String.length(line)), line]
        true -> [line]
      end
    end)
  end

  # Comma split that honours double-quoted fields.
  defp split_row(row) do
    row
    |> String.graphemes()
    |> Enum.reduce({[""], false}, fn
      "\"", {[cur | rest], q} -> {[cur | rest], not q}
      ",", {[cur | rest], false} -> {["", cur | rest], false}
      ch, {[cur | rest], q} -> {[cur <> ch | rest], q}
    end)
    |> elem(0)
    |> Enum.reverse()
    |> Enum.map(&String.trim/1)
  end
end
