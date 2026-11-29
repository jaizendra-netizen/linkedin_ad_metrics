defmodule LinkedinAdMetricsTest do
  use ExUnit.Case

  import ExUnit.CaptureIO

  @head "campaign,impressions,clicks,spend,leads\n"

  defp metrics_of(line) do
    {:ok, [r]} = LinkedinAdMetrics.parse(@head <> line <> "\n")
    LinkedinAdMetrics.metrics(r)
  end

  test "ratio is exact, rounds half up and gives n/a for a zero denominator" do
    assert LinkedinAdMetrics.ratio(96, 1, 12000, 100, 2) == "0.80"
    assert LinkedinAdMetrics.ratio(26050, 100, 40, 1, 2) == "6.51"
    assert LinkedinAdMetrics.ratio(1, 1, 8, 100, 2) == "12.50"
    assert LinkedinAdMetrics.ratio(1, 1, 8, 1, 2) == "0.13"
    assert LinkedinAdMetrics.ratio(0, 1, 5, 100, 2) == "0.00"
    assert LinkedinAdMetrics.ratio(5, 1, 0, 100, 2) == "n/a"
  end

  test "hand-checked metrics for one campaign" do
    # 12000 impressions, 96 clicks, spend 480.00, 6 leads
    m = metrics_of("Campaign A,12000,96,480.00,6")
    assert m.ctr == "0.80"
    assert m.cpc == "5.00"
    assert m.cpm == "40.00"
    assert m.cpl == "80.00"
    assert m.click_to_lead == "6.25"
  end

  test "decimal spend and a zero-lead campaign" do
    # 260.50 / 40 = 6.5125, 260.50 / 8000 * 1000 = 32.5625
    m = metrics_of("Campaign B,8000,40,260.50,0")
    assert m.ctr == "0.50"
    assert m.cpc == "6.51"
    assert m.cpm == "32.56"
    assert m.cpl == "n/a"
    assert m.click_to_lead == "0.00"
  end

  test "zero clicks and zero impressions print n/a" do
    m = metrics_of("Campaign D,3000,0,45.00,0")
    assert m.ctr == "0.00" and m.cpc == "n/a" and m.cpm == "15.00" and m.cpl == "n/a" and m.click_to_lead == "n/a"
    z = metrics_of("Zero,0,0,0,0")
    assert z == %{ctr: "n/a", cpc: "n/a", cpm: "n/a", cpl: "n/a", click_to_lead: "n/a"}
  end

  test "sample.csv numbers shown in the README (hand-checked)" do
    {:ok, rows} = LinkedinAdMetrics.parse(File.read!("sample.csv"))
    assert length(rows) == 4
    [a, b, c, _d] = Enum.map(rows, &LinkedinAdMetrics.metrics/1)
    assert {a.ctr, a.cpc, a.cpm, a.cpl, a.click_to_lead} == {"0.80", "5.00", "40.00", "80.00", "6.25"}
    # 1350.75 / 300 = 4.5025 ; 1350.75 / 25 = 54.03 ; 1350.75 / 15 = 90.05
    assert {c.ctr, c.cpc, c.cpm, c.cpl, c.click_to_lead} == {"1.20", "4.50", "54.03", "90.05", "5.00"}
    assert b.cpc == "6.51"
    # totals: 48000 impressions, 436 clicks, 480 + 260.50 + 1350.75 + 45 = 2136.25 spend, 21 leads
    t = LinkedinAdMetrics.total(rows)
    assert {t.impressions, t.clicks, t.leads} == {48000, 436, 21}
    assert LinkedinAdMetrics.money_string(t.spend) == "2136.25"
    m = LinkedinAdMetrics.metrics(t)
    # 436/48000 = 0.9083 ; 2136.25/436 = 4.8996 ; 2136.25/48 = 44.5052 ; 2136.25/21 = 101.7262 ; 21/436 = 4.8165
    assert {m.ctr, m.cpc, m.cpm, m.cpl, m.click_to_lead} == {"0.91", "4.90", "44.51", "101.73", "4.82"}
    out = LinkedinAdMetrics.render(rows)
    assert out =~ ~r/Total\s+48000\s+436\s+2136\.25\s+21\s+0\.91\s+4\.90\s+44\.51\s+101\.73\s+4\.82/
  end

  test "clicks above impressions is an error naming the campaign" do
    assert {:error, msg} = LinkedinAdMetrics.parse(@head <> "Campaign X,10,11,5,0\n")
    assert msg =~ "Campaign X" and msg =~ "line 2" and msg =~ "more clicks"
  end

  test "bad numbers are errors naming the line and column" do
    for {row, col} <- [
          {"A,1k,1,1,1", "impressions"},
          {"A,10,-1,1,1", "clicks"},
          {"A,10,1,$5,1", "spend"},
          {"A,10,1,1.5.0,1", "spend"},
          {"A,10,1,1,", "leads"},
          {"A,10,1,1,2.5", "leads"}
        ] do
      assert {:error, msg} = LinkedinAdMetrics.parse(@head <> row <> "\n")
      assert msg =~ "line 2" and msg =~ col, "#{row}: #{msg}"
    end
  end

  test "missing columns, empty input, no rows, wrong field count, empty name" do
    assert {:error, "missing columns: leads" <> _} = LinkedinAdMetrics.parse("campaign,impressions,clicks,spend\nA,1,1,1\n")
    assert {:error, "empty input"} = LinkedinAdMetrics.parse("")
    assert {:error, "no campaign rows"} = LinkedinAdMetrics.parse(@head)
    assert {:error, "line 2: expected 5 fields" <> _} = LinkedinAdMetrics.parse(@head <> "A,1,1\n")
    assert {:error, "line 2: campaign name is empty"} = LinkedinAdMetrics.parse(@head <> ",1,1,1,1\n")
  end

  test "column order and header case do not matter" do
    {:ok, [r]} = LinkedinAdMetrics.parse("Leads,SPEND,Clicks,Impressions,Campaign\n2,10,5,100,\"X, Y\"\n")
    assert r.campaign == "X, Y" and r.leads == 2 and r.clicks == 5 and r.impressions == 100
    assert LinkedinAdMetrics.metrics(r).cpl == "5.00"
  end

  test "mix task prints the table" do
    out = capture_io(fn -> Mix.Tasks.LinkedinAdMetrics.run(["sample.csv"]) end)
    assert out =~ "Campaign C"
    assert out =~ "Total"
  end

  test "mix task errors on a missing file, bad data and wrong usage" do
    assert_raise Mix.Error, ~r/cannot read nope.csv/, fn -> Mix.Tasks.LinkedinAdMetrics.run(["nope.csv"]) end
    path = Path.join(System.tmp_dir!(), "linkedin_ad_metrics_bad_#{System.unique_integer([:positive])}.csv")
    File.write!(path, @head <> "A,10,11,5,0\n")
    on_exit(fn -> File.rm(path) end)
    assert_raise Mix.Error, ~r/more clicks/, fn -> Mix.Tasks.LinkedinAdMetrics.run([path]) end
    assert_raise Mix.Error, ~r/usage/, fn -> Mix.Tasks.LinkedinAdMetrics.run([]) end
  end
end
