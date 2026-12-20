# results/trials/ の全試行を条件ごとにまとめ、中央値を表示して results/summary.json に保存する。
#   ruby scripts/summarize.rb                    全試行を集計
#   ruby scripts/summarize.rb --run-id RUN_ID    1回のbench.sh実行分だけを表示（summary.jsonは更新しない）
require "json"
require "optparse"

METRICS = %w[rps p50_ms p95_ms p99_ms].freeze
RESULTS_DIR = File.expand_path("../results", __dir__)

run_id = nil
OptionParser.new { |parser| parser.on("--run-id ID") { |value| run_id = value } }.parse!

def median(values)
  sorted = values.sort
  middle = sorted.size / 2
  sorted.size.odd? ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2.0
end

# MW以外の条件。ここが1つでも違う試行は混ぜないし、noneとの比較もしない。
def environment_of(trial)
  trial["condition"].except("mw")
    .merge(trial["server"].except("middleware"))
    .merge(trial["machine"])
end

trials = Dir[File.join(RESULTS_DIR, "trials", "*.json")].sort.map { |path| JSON.parse(File.read(path)) }
trials.select! { |trial| trial["run_id"] == run_id } if run_id
invalid, trials = trials.partition { |trial| !trial["valid"] }
warn "失敗したリクエストを含む #{invalid.size} 試行を除外しました" if invalid.any?
abort "集計できる試行がありません" if trials.empty?

summary = trials.group_by { |trial| environment_of(trial) }.map do |environment, group|
  rows = group.group_by { |trial| trial["condition"]["mw"] }.map do |mw, same_mw|
    stats = METRICS.to_h do |metric|
      values = same_mw.map { |trial| trial["metrics"][metric] }
      [ metric, { "median" => median(values).round(4), "min" => values.min, "max" => values.max } ]
    end
    { "mw" => mw, "trials" => same_mw.size, **stats }
  end

  if (baseline = rows.find { |row| row["mw"] == "none" })
    rows.each do |row|
      row["diff_from_none"] = METRICS.to_h { |metric| [ metric, (row[metric]["median"] - baseline[metric]["median"]).round(4) ] }
    end
  end
  { "environment" => environment, "results" => rows.sort_by { |row| [ row["mw"] == "none" ? 0 : 1, row["mw"] ] } }
end

summary.each do |group|
  env = group["environment"]
  puts "## #{env["endpoint"]}  c=#{env["concurrency"]} #{env["duration"]} gzip=#{env["gzip"]} " \
    "headers=#{env["headers"]} yjit=#{env["yjit"]} #{env["app_server"]}=#{env["workers"]}x#{env["threads"]} keepalive=#{env["keepalive"]} git=#{env["git"]}"
  puts
  puts "| MW | 試行 | RPS | p50 (ms) | p95 (ms) | p99 (ms) | p50の範囲 (ms) | p50のnoneとの差 (ms) |"
  puts "|---|--:|--:|--:|--:|--:|--:|--:|"
  group["results"].each do |row|
    diff = row["diff_from_none"] ? format("%+.3f", row["diff_from_none"]["p50_ms"]) : "-"
    puts format("| %s | %d | %.1f | %.3f | %.3f | %.3f | %.3f〜%.3f | %s |", row["mw"], row["trials"],
      *METRICS.map { |metric| row[metric]["median"] }, row["p50_ms"]["min"], row["p50_ms"]["max"], diff)
  end
  puts
end

unless run_id
  path = File.join(RESULTS_DIR, "summary.json")
  File.write(path, JSON.pretty_generate(summary) + "\n")
  puts "保存しました: #{path}"
end
