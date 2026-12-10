#!/usr/bin/env bash
# 測定用コンテナの中でコマンドを実行する。実行のたびにイメージを作り直し（変更がなければキャッシュが効く）、
# コンテナからは見えないホスト側の情報（Git のリビジョン、CPU、OS）を渡す。
#   scripts/in-container.sh bin/rails db:setup bench:seed
#   scripts/in-container.sh scripts/bench.sh -e ranking -m none -m passthrough
#   scripts/in-container.sh ruby scripts/summarize.rb
set -euo pipefail
cd "$(dirname "$0")/.."

[ $# -gt 0 ] || { sed -n '2,6p' "$0" >&2; exit 1; }

revision=$(git rev-parse --short HEAD)
# 未コミットの変更があると、どのコードで測ったのか後から分からなくなる
[ -z "$(git status --porcelain)" ] || revision="$revision-dirty"
export BENCH_GIT_REVISION=$revision

if [ "$(uname)" = Darwin ]; then
  BENCH_HOST_CPU=$(sysctl -n machdep.cpu.brand_string)
  BENCH_HOST_OS="macOS $(sw_vers -productVersion)"
  export BENCH_HOST_CPU BENCH_HOST_OS
fi

mkdir -p results
docker compose build bench
exec docker compose run --rm bench "$@"
