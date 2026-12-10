# ohaの出力に測定条件と環境情報を添えて、1試行分のJSONを書き出す（scripts/bench.shから呼ばれる）。
# 失敗したリクエストがあれば valid: false として保存し、終了コード1を返す。
require "etc"
require "json"
require "optparse"
require "time"

options = { header: [] }
OptionParser.new do |parser|
  %w[output oha warmup-oha server run-id mw endpoint duration].each { |name| parser.on("--#{name} VALUE") }
  %w[trial concurrency warmup oha-threads].each { |name| parser.on("--#{name} N", Integer) }
  parser.on("--gzip BOOL") { |value| options[:gzip] = value == "true" }
  parser.on("--header HEADER") { |value| options[:header] << value }
end.parse!(into: (parsed = {}))
options = parsed.merge(options)

def capture(*command)
  IO.popen(command, err: File::NULL, &:read).strip
rescue Errno::ENOENT
  ""
end

def cpu_model
  return capture("sysctl", "-n", "machdep.cpu.brand_string") if RUBY_PLATFORM.include?("darwin")

  File.read("/proc/cpuinfo")[/^model name\s*:\s*(.+)$/, 1] || capture("uname", "-m")
end

def os_name
  return "macOS #{capture("sw_vers", "-productVersion")}" if RUBY_PLATFORM.include?("darwin")

  File.read("/etc/os-release")[/^PRETTY_NAME="?([^"\n]+)/, 1]
end

def memory_gb
  bytes = if RUBY_PLATFORM.include?("darwin")
    capture("sysctl", "-n", "hw.memsize").to_i
  else
    File.read("/proc/meminfo")[/^MemTotal:\s+(\d+)/, 1].to_i * 1024
  end
  (bytes / 1024.0**3).round(1)
end

def git_revision
  revision = capture("git", "rev-parse", "--short", "HEAD")
  capture("git", "status", "--porcelain").empty? ? revision : "#{revision}-dirty"
end

def failures(oha)
  bad_statuses = oha["statusCodeDistribution"].reject { |status, _| status.start_with?("2") }
  bad_statuses.merge(oha["errorDistribution"])
end

oha = JSON.parse(File.read(options[:oha]))
warmup_oha = JSON.parse(File.read(options[:"warmup-oha"]))
to_ms = ->(seconds) { seconds && (seconds * 1000).round(4) }

failed_requests = failures(oha)
failed_warmup = failures(warmup_oha)
requests = oha["statusCodeDistribution"].values.sum
valid = requests.positive? && failed_requests.empty? && failed_warmup.empty?

result = {
  run_id: options[:"run-id"],
  trial: options[:trial],
  recorded_at: Time.now.iso8601,
  valid: valid,
  condition: {
    mw: options[:mw],
    endpoint: options[:endpoint],
    concurrency: options[:concurrency],
    duration: options[:duration],
    warmup_requests: options[:warmup],
    gzip: options[:gzip],
    headers: options[:header],
    oha_threads: options[:"oha-threads"]
  },
  metrics: {
    rps: oha["summary"]["requestsPerSec"].round(2),
    p50_ms: to_ms.(oha["latencyPercentiles"]["p50"]),
    p95_ms: to_ms.(oha["latencyPercentiles"]["p95"]),
    p99_ms: to_ms.(oha["latencyPercentiles"]["p99"]),
    requests: requests,
    bytes_per_request: oha["summary"]["sizePerRequest"],
    failed_requests: failed_requests,
    failed_warmup_requests: failed_warmup
  },
  server: JSON.parse(File.read(options[:server])),
  machine: {
    cpu: cpu_model,
    logical_cores: Etc.nprocessors,
    memory_gb: memory_gb,
    os: os_name,
    kernel: "#{Etc.uname[:sysname]} #{Etc.uname[:release]}",
    oha: capture("oha", "--version"),
    git: git_revision
  },
  oha: oha
}

File.write(options[:output], JSON.pretty_generate(result) + "\n")

metrics = result[:metrics]
puts format("%-24s #%d  %9.1f rps  p50 %.3fms  p95 %.3fms  p99 %.3fms  -> %s",
  options[:mw], options[:trial], *metrics.values_at(:rps, :p50_ms, :p95_ms, :p99_ms), options[:output])

unless valid
  warn "警告: 失敗したリクエストがあるため集計から除外します: 測定=#{failed_requests} ウォームアップ=#{failed_warmup}"
  exit 1
end
