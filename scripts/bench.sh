#!/usr/bin/env bash
# MWごとにサーバーを起動し直して負荷をかけ、1試行につき1つのJSONをresults/trials/に保存する。
set -euo pipefail
cd "$(dirname "$0")/.."

usage() {
  cat <<'USAGE'
使い方: scripts/bench.sh [オプション]

  -m, --mw MW            測定するミドルウェア構成（既定: none）
                         繰り返し指定すると、1巡ごとに全構成を順番に測る
                         例: -m none -m deflater -m passthrough,deflater
  -s, --server NAME      puma | pitchfork | falcon（既定: puma）。繰り返し指定できる
  -e, --endpoint NAME    health | ranking | characters | gacha | scores | wait（既定: health）
  -c, --concurrency N    同時接続数（既定: 10）
  -d, --duration TIME    1試行の測定時間。ohaの書式（既定: 30s）
  -r, --repeat N         各構成の試行回数（既定: 5）
  -w, --warmup N         測定前のウォームアップのリクエスト数（既定: 10000）
      --gzip             Accept-Encoding: gzip を付ける（既定では Accept-Encoding を送らない）
      --no-keepalive     リクエストごとに接続を張り直す（Pitchforkは常にこの動作になる）
  -H, --header HEADER    リクエストヘッダを追加する（繰り返し指定可）
  -h, --help             このヘルプを表示する

環境変数:
  WEB_CONCURRENCY    Puma・Falconのworker数（既定: 2）
  PITCHFORK_WORKERS  Pitchforkのworker数（既定: WEB_CONCURRENCY × RAILS_MAX_THREADS）
  RAILS_MAX_THREADS  Pumaのworkerあたりのthread数（既定: 5）
  RUBY_YJIT_ENABLE   1でYJIT有効、0で無効（既定: 1）
  PORT               サーバーのポート（既定: 3000）
  OHA_THREADS        ohaのOSスレッド数（既定: 2）
USAGE
}

die() { echo "エラー: $*" >&2; exit 1; }

mws=()
servers=()
keepalive=true
endpoint=health
concurrency=10
duration=30s
repeat=5
warmup=10000
gzip=false
headers=()

while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help) usage; exit 0 ;;
    --gzip) gzip=true; shift; continue ;;
    --no-keepalive) keepalive=false; shift; continue ;;
    -*) [ $# -ge 2 ] || die "$1 には値が必要です" ;;
  esac
  case "$1" in
    -m | --mw) mws+=("$2") ;;
    -s | --server) servers+=("$2") ;;
    -e | --endpoint) endpoint=$2 ;;
    -c | --concurrency) concurrency=$2 ;;
    -d | --duration) duration=$2 ;;
    -r | --repeat) repeat=$2 ;;
    -w | --warmup) warmup=$2 ;;
    -H | --header) headers+=("$2") ;;
    *) usage >&2; die "不明な引数です: $1" ;;
  esac
  shift 2
done
[ ${#mws[@]} -gt 0 ] || mws=(none)
[ ${#servers[@]} -gt 0 ] || servers=(puma)
for server in "${servers[@]}"; do
  case "$server" in puma | pitchfork | falcon) ;; *) die "不明なサーバーです: $server" ;; esac
done

for value in "$concurrency" "$repeat" "$warmup"; do
  [[ $value =~ ^[1-9][0-9]*$ ]] || die "同時接続数・試行回数・ウォームアップには1以上の整数を指定してください: $value"
done
for command in oha curl ruby; do
  command -v "$command" >/dev/null || die "$command が見つかりません"
done

# 途中の構成で止まらないよう、MWの誤りは測定を始める前に見つける
for mw in "${mws[@]}"; do
  [[ $mw =~ ^[a-z0-9,]+$ ]] || die "MWの書式が不正です: '$mw'"
  ruby -r./lib/bench/middleware_selector -e '
    begin
      Bench::MiddlewareSelector.names(ARGV.first)
    rescue ArgumentError => e
      abort "エラー: #{e.message}"
    end' "$mw"
done

export RAILS_ENV=production
export WEB_CONCURRENCY="${WEB_CONCURRENCY:-2}"
export RAILS_MAX_THREADS="${RAILS_MAX_THREADS:-5}"
export RUBY_YJIT_ENABLE="${RUBY_YJIT_ENABLE:-1}"
export PORT="${PORT:-3000}"
# 同時に処理できる数をPumaと揃える。1プロセス1リクエストなので、その数だけプロセスを立てる
pitchfork_workers="${PITCHFORK_WORKERS:-$((WEB_CONCURRENCY * RAILS_MAX_THREADS))}"
oha_threads="${OHA_THREADS:-2}"

base_url="http://127.0.0.1:$PORT"
work_dir=tmp/bench
mkdir -p "$work_dir" results/trials
server_log="$work_dir/server.log"
server_info="$work_dir/server_info.json"
urls="$work_dir/urls.txt"

# --- 負荷の内容 -------------------------------------------------------------

# 全ユーザー（1〜10000）を1回ずつ並べたURLリスト。ohaはこの中から毎回ランダムに1つ選ぶ。
url_per_user() { seq 1 10000 | sed "s|.*|$base_url$1|"; }

request_args=()
case "$endpoint" in
  health | ranking | wait) echo "$base_url/$endpoint" >"$urls" ;;
  characters) url_per_user '/users/&/characters' >"$urls" ;;
  gacha)
    url_per_user '/gacha?user_id=&' >"$urls"
    request_args+=(-m POST)
    ;;
  scores)
    url_per_user '/scores?user_id=&' >"$urls"
    request_args+=(-m POST -T application/json -d '{"value":500000}')
    ;;
  *) die "不明なエンドポイントです: $endpoint" ;;
esac

# ohaは既定で Accept-Encoding を送るので、止めたうえで必要なときだけ付ける
request_args+=(--disable-compression)
if [ "$gzip" = true ]; then request_args+=(-H "Accept-Encoding: gzip"); fi
if [ "$keepalive" = false ]; then request_args+=(--disable-keepalive); fi
for header in ${headers[@]+"${headers[@]}"}; do request_args+=(-H "$header"); done

run_oha() {
  oha --no-tui --output-format json --worker-threads "$oha_threads" -c "$concurrency" \
    "${request_args[@]}" "$@" --urls-from-file "$urls"
}

# --- サーバー ---------------------------------------------------------------

server_pid=""

stop_server() {
  [ -n "$server_pid" ] || return 0
  kill "$server_pid" 2>/dev/null || true
  wait "$server_pid" 2>/dev/null || true
  server_pid=""
}
trap stop_server EXIT
trap 'exit 130' INT TERM

server_ready() {
  # どのサーバーでも、全workerの起動を待ってから負荷をかける
  [ "$(grep -cE "$ready_pattern" "$server_log")" -ge "$workers" ] &&
    curl -m 2 -fsS -o /dev/null "$base_url/health" 2>/dev/null
}

start_server() {
  rm -f "$server_info"
  local command db_pool
  workers=$WEB_CONCURRENCY
  case "$1" in
    puma)
      command=(puma -C config/puma.rb)
      ready_pattern='Worker .* booted'
      db_pool=$RAILS_MAX_THREADS
      ;;
    pitchfork)
      # -E none: 開発用のRack::Lintを入れない
      command=(pitchfork -E none -c config/pitchfork.rb)
      ready_pattern='worker=[0-9]+ .*ready'
      workers=$pitchfork_workers
      db_pool=1
      ;;
    falcon)
      command=(falcon host config/falcon.rb)
      ready_pattern='falcon worker ready'
      # fiberの数に上限はないが、DB接続の合計はほかのサーバーと揃える
      db_pool=$RAILS_MAX_THREADS
      ;;
  esac
  SERVER=$1 MW=$2 WEB_CONCURRENCY=$workers DB_POOL=$db_pool BENCH_SERVER_INFO=$server_info \
    bundle exec "${command[@]}" >"$server_log" 2>&1 &
  server_pid=$!

  for _ in $(seq 1 150); do
    if server_ready; then return 0; fi
    kill -0 "$server_pid" 2>/dev/null || break
    sleep 0.2
  done
  tail -n 20 "$server_log" >&2
  die "サーバーが起動しませんでした（SERVER=$1 MW=$2）"
}

# --- 測定 -------------------------------------------------------------------

if curl -m 2 -s -o /dev/null "$base_url"; then
  die "ポート $PORT は使用中です。別のサーバーを測定しないよう中止しました"
fi

run_id=$(date +%Y%m%dT%H%M%S)
failed=0

for trial in $(seq 1 "$repeat"); do
  for server in "${servers[@]}"; do for mw in "${mws[@]}"; do
    # どの試行も「DBを初期化 → 新しいプロセスを起動 → ウォームアップ → 測定」の同じ手順を踏む
    bin/rails bench:reset
    start_server "$server" "$mw"

    # 時間ではなく件数で区切り、POST系でも測定開始時のDBの行数を全条件で揃える
    run_oha -n "$warmup" >"$work_dir/warmup.json"
    sleep 1

    # -w: 終了時に処理中だったリクエストを打ち切らず、エラーとして数えない
    run_oha -z "$duration" -w >"$work_dir/oha.json"
    memory_mb=$(ruby scripts/server_memory.rb "$server_pid")
    stop_server

    output="results/trials/${run_id}_${server}_${endpoint}_${mw//,/+}_c${concurrency}_t${trial}.json"
    ruby scripts/record_trial.rb \
      --output "$output" --oha "$work_dir/oha.json" --warmup-oha "$work_dir/warmup.json" --server "$server_info" --app-server "$server" \
      --run-id "$run_id" --trial "$trial" --mw "$mw" --endpoint "$endpoint" \
      --concurrency "$concurrency" --duration "$duration" --warmup "$warmup" \
      --gzip "$gzip" --keepalive "$keepalive" --memory-mb "$memory_mb" --oha-threads "$oha_threads" \
      ${headers[@]+"${headers[@]/#/--header=}"} || failed=$((failed + 1))
  done; done
done

echo
ruby scripts/summarize.rb --run-id "$run_id"
[ "$failed" -eq 0 ] || die "$failed 件の試行に失敗したリクエストがあります（上の警告を参照）"
