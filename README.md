# mw_bench

> アプリケーションサーバー（Puma / Pitchfork / Falcon）の比較もできます。[アプリケーションサーバーの切り替え](#アプリケーションサーバーの切り替え)を参照してください。

Rack ミドルウェアを 1 つ足すと、レイテンシはどれだけ変わるのか。それをローカルの負荷試験で比べるための Rails API アプリです。

題材はソーシャルゲーム風の API サーバー（ガチャ・所持キャラ・ランキング）です。環境変数 `MW` でミドルウェアだけを差し替え、それ以外の条件は固定します。

- [クイックスタート](#クイックスタート)
- [ミドルウェアの切り替え](#ミドルウェアの切り替え)
- [負荷試験](#負荷試験)
- [結果の見方](#結果の見方)
- [記録すべき測定条件](#記録すべき測定条件)
- [再現性のために固定していること](#再現性のために固定していること)
- [アプリの仕様](#アプリの仕様)
- [困ったとき](#困ったとき)

## クイックスタート

必要なもの:

| ツール | バージョン | 備考 |
|---|---|---|
| Ruby | 4.0.10 | `.ruby-version` で固定。YJIT を測るなら YJIT 付きでビルドしたもの |
| Docker | Compose v2 以降 | PostgreSQL 18.7 の起動に使う |
| [oha](https://github.com/hatoo/oha) | 1.16.0 で確認 | macOS なら `brew install oha` |

```sh
bundle install
docker compose up -d
bin/rails db:setup bench:seed
scripts/bench.sh
```

引数なしの `scripts/bench.sh` は、`MW=none` で `GET /health` を 30 秒 × 5 回測ります。所要時間は約 3 分です。

`RAILS_ENV` の既定値は `production` です（`config/boot.rb`）。`development` と `test` の環境はありません。

### コンテナで測る

Ruby と oha のバージョンをホストに依存させたくないときは、Puma と oha をコンテナの中で動かします。必要なのは Docker だけで、Ruby と oha のインストールは要りません。PostgreSQL は、これまでどおり `compose.yml` の `db` です。

```sh
scripts/in-container.sh bin/rails db:setup bench:seed
scripts/in-container.sh scripts/bench.sh -e ranking -m none -m passthrough
scripts/in-container.sh ruby scripts/summarize.rb
```

`scripts/in-container.sh` は、実行のたびにイメージを作り直してから（変更がなければキャッシュが効きます）、渡されたコマンドをコンテナの中で実行します。`bench.sh` の引数や環境変数は、ホストで実行するときと同じです。結果は `results/` に出ます。

固定されるのは、Ruby（`Dockerfile` の `FROM`）、gem、oha（バージョンと SHA-256）、OS です。**ハードウェアは固定されません。** コンテナが使える CPU とメモリは、Docker Desktop の割り当てで決まります。macOS では Linux の仮想マシンの上で動くので、ホストで直接動かした数値とは比べられません。

## ミドルウェアの切り替え

| `MW` | 追加されるもの | 設定 |
|---|---|---|
| `none`（未指定も同じ） | なし | Rails API モードの標準スタックのまま |
| `passthrough` | `Bench::Passthrough` | 何もせず次へ渡すだけの自作ミドルウェア |
| `passthrough10` | `Bench::Passthrough` × 10 | 同じものを 10 層重ねる |
| `deflater` | `Rack::Deflater` | 既定値 |
| `attack` | `Rack::Attack` | IP ごとに 60 秒 10 億回まで。カウンタはプロセス内メモリ |
| `cors` | `Rack::Cors` | 全オリジン・全パスを許可 |
| `timeout` | `Rack::Timeout` | 60 秒。リクエストごとの状態ログは無効 |

カンマ区切りで複数指定できます。追加位置は常にスタックの先頭で、書いた順に外側から並びます。

```console
$ MW=passthrough,deflater bin/rails middleware
use Bench::Passthrough
use Rack::Deflater
use Rack::Sendfile
use ActionDispatch::Static
...
```

gem は `MW` で選ばれたものだけを読み込みます。rack-attack と rack-timeout は、普通に `Gemfile` から読み込むと自分自身をスタックの別の位置に追加します。これを避けるため `require: false` にし、`config/initializers/bench_middleware.rb` で先頭にだけ挿しています。

### アプリケーションサーバーの切り替え

`scripts/bench.sh -s` で選びます。`-m` と同じく繰り返し指定でき、1巡ごとに全サーバーを順番に測ります。

| `-s` | 並行処理の方式 | 既定の構成 | DB 接続の合計 |
|---|---|---|--:|
| `puma`（既定） | プロセス + thread | 2 プロセス × 5 thread | 10 |
| `pitchfork` | プロセスだけ（1 プロセス 1 リクエスト） | 10 プロセス | 10 |
| `falcon` | プロセス + Fiber | 2 プロセス（Fiber の数に上限なし） | 10 |

```sh
scripts/in-container.sh scripts/bench.sh -s puma -s pitchfork -s falcon -e wait -c 100 -w 500 -d 10s
```

- `GET /wait` は 100 ミリ秒待って返すだけのエンドポイントです。外部 API の応答待ちのような処理を再現します。ウォームアップは `-w` で減らしてください。
- Unicorn 6.1.0 は、依存する kgio が Ruby 4.0 で SEGV するため使えません。代わりに派生の Pitchfork を使います。
- Pitchfork は keep-alive に対応していないので、リクエストごとに接続を張り直します。条件を揃えるには `--no-keepalive` を付けます。
- `metrics.memory_mb` に、サーバーの全プロセスのメモリ使用量（PSS の合計）を記録します。Linux だけで動きます。

### YJIT

`RUBY_YJIT_ENABLE=1` で有効、`0` で無効です。Rails は production で YJIT を自動的に有効にするため、`config.yjit = false` でそれを止め、この環境変数だけで決まるようにしています。

`scripts/bench.sh` の既定は有効（`1`）です。`puma` を直接起動したときは、指定しなければ無効です。

## 負荷試験

### 使い方

```sh
# none と各ミドルウェアを比べる
scripts/bench.sh -e ranking -m none -m passthrough -m attack -m timeout

# Deflater を比べる（--gzip が必要）
scripts/bench.sh -e ranking --gzip -m none -m deflater

# CORS を比べる（Origin ヘッダが必要）
scripts/bench.sh -e ranking -H "Origin: http://example.com" -m none -m cors

# YJIT なし、worker 1・thread 3 で測る
RUBY_YJIT_ENABLE=0 WEB_CONCURRENCY=1 RAILS_MAX_THREADS=3 scripts/bench.sh -m none -m passthrough
```

| オプション | 意味 | 既定値 |
|---|---|---|
| `-m`, `--mw` | ミドルウェア構成。繰り返し指定できる | `none` |
| `-e`, `--endpoint` | `health` / `ranking` / `characters` / `gacha` / `scores` | `health` |
| `-c`, `--concurrency` | 同時接続数 | `10` |
| `-d`, `--duration` | 1 試行の測定時間 | `30s` |
| `-r`, `--repeat` | 各構成の試行回数 | `5` |
| `-w`, `--warmup` | ウォームアップのリクエスト数 | `10000` |
| `--gzip` | `Accept-Encoding: gzip` を付ける | 付けない |
| `-H`, `--header` | リクエストヘッダを追加する。繰り返し指定できる | なし |

| 環境変数 | 意味 | 既定値 |
|---|---|---|
| `WEB_CONCURRENCY` | Puma の worker 数 | `2` |
| `RAILS_MAX_THREADS` | worker あたりの thread 数（DB 接続プールも同じ数） | `5` |
| `RUBY_YJIT_ENABLE` | YJIT の有無 | `1` |
| `PORT` | Puma のポート | `3000` |
| `DB_PORT` | PostgreSQL のホスト側ポート。`docker compose` にも同じ値を渡す | `5433` |
| `OHA_THREADS` | oha の OS スレッド数 | `2` |

### 比べるときの注意

- **比べたい構成は、1 回の実行に `-m` を並べて測る。** `none → A → B → none → A → B …` の順に 1 巡ずつ測るので、発熱や裏で動く処理の影響が特定の構成に偏りにくくなります。
- **`deflater` には `--gzip` を付ける。** 付けないと圧縮が行われず、素通しのコストしか測れません。oha は既定で `Accept-Encoding` を送りますが、このスクリプトでは止めています。
- **`cors` には `Origin` ヘッダを付ける。** 付けないと CORS の判定が行われません。
- **基準の `none` も、同じオプションで測る。**

### 1 試行の流れ

エンドポイントや構成によらず、毎回同じ手順を踏みます。

1. DB をシード直後の状態に戻す（`bin/rails bench:reset`）
2. Puma を新しく起動し、全 worker の起動を待つ
3. ウォームアップとして、本番と同じ内容のリクエストを決まった件数だけ送る
4. 測定する
5. Puma を止め、結果を JSON に保存する

ウォームアップを時間ではなく件数で区切るのは、POST 系でも測定開始時の DB の行数を全条件で揃えるためです。

DB は、シード直後に作ったテンプレート DB（`mw_bench_template`）を複製して戻します。`DELETE` や `UPDATE` で戻す方法と違い、シーケンスや不要行も含めて毎回同じ状態になります。

### ユーザー ID の分散

特定のユーザーに負荷が集中すると、`POST /gacha` では同じ行のロック待ちを測ることになります。そこで、全 10,000 ユーザーの URL を 1 行ずつ並べたリストを作り、oha の `--urls-from-file` に渡しています。oha はリクエストごとにこの中から 1 つをランダムに選びます。

URL リストを選んだ理由:

- **oha はリクエストごとにヘッダの値を変えられない。** `-H "X-User-Id: 1"` では全リクエストが同じユーザーになります。
- **`--rand-regex-url` では ID の範囲を正確に指定しにくい。** 存在しないユーザーへのリクエストや、桁数による偏りが混ざります。
- **oha を複数起動してヘッダを変える方法では、全体のパーセンタイルを正しく合成できない。**

このため `POST /gacha` と `POST /scores` は、`X-User-Id` ヘッダがないときに限り、クエリの `?user_id=` も受け付けます。負荷試験ではこちらを使います。

選ばれる順番は毎回変わります（oha に乱数シードの指定がないため）。ユーザーごとのデータ件数を揃えてあるので、順番が違っても負荷の内容はほぼ同じです。

## 結果の見方

1 試行ごとに `results/trials/<実行ID>_<endpoint>_<MW>_c<同時接続数>_t<試行番号>.json` ができます。`results/` の中身は Git の管理対象外です。

| キー | 内容 |
|---|---|
| `metrics` | RPS、p50 / p95 / p99（ミリ秒）、リクエスト数、1 件あたりのバイト数、失敗件数 |
| `condition` | `scripts/bench.sh` に渡した測定条件 |
| `server` | 起動したサーバー自身が書き出した構成。実際のミドルウェアスタックと YJIT の状態を含む |
| `machine` | CPU、メモリ、OS、oha のバージョン、Git のリビジョン |
| `valid` | 2xx 以外の応答や通信エラーが 1 件でもあれば `false`。集計から除外される |
| `oha` | oha の出力そのまま |

`scripts/bench.sh` は最後に、その回の中央値を表示します。過去の分も含めた全試行の集計は次のコマンドです。結果は `results/summary.json` にも保存されます。

```sh
ruby scripts/summarize.rb
```

集計では、`MW` 以外の条件（測定条件・サーバー構成・マシン・Git のリビジョン）がすべて同じ試行だけをまとめます。`none` との差も、その中でだけ計算します。

### 読み取るときの注意

- **`none` との差が「p50の範囲」より小さければ、差があるとは言えません。** `passthrough` のような軽いミドルウェアの差は、試行ごとのばらつきに埋もれることがあります。`-r` と `-d` を増やしてください。
- **既定の設定は、サーバーが飽和した状態の測定です。** 10 接続が応答を受け取るとすぐ次を送るため、レイテンシには Ruby の GVL や CPU の待ち時間が含まれます。処理そのもののコストを見るなら `-c 1` も測ってください。
- **まず `health` を見る。** DB に触れないので、ミドルウェアの差が最も見えやすくなります。`ranking` などは、実際の処理時間に対する割合を見るために使います。
- **負荷をかける oha、Puma、PostgreSQL は同じマシンで動きます。** 数値は構成どうしの比較に使い、本番の性能の見積もりには使わないでください。

## 記録すべき測定条件

結果を公開したり、別の日の結果と比べたりするときは、次の条件を添えてください。「自動」の項目は各試行の JSON に入ります。

| 条件 | 記録 | JSON のキー |
|---|---|---|
| CPU、論理コア数、メモリ | 自動 | `machine.cpu` / `logical_cores` / `memory_gb` |
| OS とカーネル | 自動 | `machine.os` / `kernel` |
| コンテナで測ったか、ホストの OS、コンテナの CPU・メモリの上限 | 自動 | `machine.container` / `host_os` / `container_limits` |
| Ruby のバージョンと YJIT の有無 | 自動 | `server.ruby` / `yjit` |
| Rails、サーバー、PostgreSQL のバージョン | 自動 | `server.rails` / `app_server` / `app_server_version` / `postgres` |
| サーバーの worker 数と thread 数 | 自動 | `server.workers` / `threads` |
| ミドルウェアスタック | 自動 | `server.middleware` |
| 同時接続数、測定時間、ウォームアップ、ヘッダ | 自動 | `condition` |
| oha のバージョンと Git のリビジョン | 自動 | `machine.oha` / `git` |
| Docker に割り当てた CPU とメモリ | **手動** | `docker info --format '{{.NCPU}} CPU / {{.MemTotal}} bytes'` で確認 |
| 電源（AC かバッテリーか）、省電力モード | **手動** | |
| 同時に動かしていたアプリ | **手動** | |

測定前の準備:

- 変更をコミットしておく。未コミットの変更があると `machine.git` に `-dirty` が付き、どのコードで測ったのか後から分からなくなります。
- ノート PC は電源につなぎ、省電力モードを切る。
- ブラウザなど、CPU を使うアプリを閉じる。

## 再現性のために固定していること

| 対象 | 内容 |
|---|---|
| バージョン | Ruby は `.ruby-version`、gem は `Gemfile.lock`、PostgreSQL は `compose.yml` で固定 |
| データ | 乱数シードも日時も固定。`bench:seed` は何度実行しても同じ内容になる |
| Puma | thread 数の最小と最大を揃え、測定中に増減させない |
| ログ | `warn` 以上だけを出力。`RAILS_LOG_LEVEL` で変更できる |
| PostgreSQL | 測定中に autovacuum と定期チェックポイントが走らないようにし、`synchronous_commit` と JIT も無効化（`compose.yml`） |
| oha | OS スレッド数を 2 に固定し、Puma と CPU を奪い合いにくくする |

`synchronous_commit=off` により、POST 系のレイテンシにはディスクへの同期待ちが含まれません。本番の DB より速く出ます。

## アプリの仕様

### エンドポイント

| メソッドとパス | 内容 | 成功 | 主なエラー |
|---|---|---|---|
| `GET /health` | DB に触れず固定の JSON を返す | 200 | |
| `GET /ranking` | スコア上位 100 件（ユーザー名込み）。同じユーザーが複数回入ることがある | 200 | |
| `GET /users/:id/characters` | 所持キャラ一覧（キャラ名とレアリティ込み）。新しい順 | 200 | 404 |
| `POST /gacha` | 石を 5 個使って 1 回引く | 201 | 401 / 404 / 422（石不足） |
| `POST /scores` | スコアを登録する。本文は `{"value": 12345}` | 201 | 401 / 404 / 422（不正な値） |

認証はなく、POST 系は `X-User-Id` ヘッダでユーザーを識別します（なければ 401）。

```sh
RUBY_YJIT_ENABLE=1 MW=none bundle exec puma -C config/puma.rb

curl -X POST localhost:3000/gacha -H "X-User-Id: 1"
curl -X POST localhost:3000/scores -H "X-User-Id: 1" -H "Content-Type: application/json" -d '{"value": 12345}'
curl localhost:3000/users/1/characters
curl localhost:3000/ranking
```

ガチャの排出確率は ★5 = 3%、★4 = 12%、★3 = 35%、★2 = 30%、★1 = 20% です。石の消費とキャラの付与は 1 つのトランザクションで行い、ユーザーの行をロックします。

### データ

| テーブル | 件数 | 主な列 | インデックス（主キー以外） |
|---|--:|---|---|
| `users` | 10,000 | `name`, `stones`（各 10 億個） | |
| `characters` | 100 | `name`, `rarity` | |
| `user_characters` | 200,000（1 人 20 件） | `user_id`, `character_id`, `acquired_at` | `(user_id, acquired_at, id)` |
| `scores` | 100,000（1 人 10 件） | `user_id`, `value`, `recorded_at` | `(value DESC, id)` |

| コマンド | 内容 |
|---|---|
| `bin/rails bench:seed` | 全データを作り直し、初期状態として保存する |
| `bin/rails bench:reset` | 保存した初期状態に戻す |

どちらも、サーバーを止めてから実行してください。

### ファイル構成

```
compose.yml                              PostgreSQL
config/puma.rb                           worker 数と thread 数
config/initializers/bench_middleware.rb  MW に応じてスタックの先頭に挿す
lib/bench/middleware_selector.rb         MW の値と各ミドルウェアの設定
lib/bench/dataset.rb                     シードデータの生成
lib/bench/snapshot.rb                    初期状態の保存と復元
scripts/bench.sh                         負荷試験の実行
scripts/record_trial.rb                  1 試行分の JSON を作る（bench.sh が呼ぶ）
scripts/summarize.rb                     中央値の集計
```

ミドルウェアを追加するときは、`lib/bench/middleware_selector.rb` の `BUILDERS` に 1 項目足します。

## 困ったとき

| 症状 | 対処 |
|---|---|
| `ポート 3000 は使用中です` | 動いているサーバーを止めるか、`PORT=3001 scripts/bench.sh` のように変える |
| `database "mw_bench" is being accessed by other users` | DB に接続中の Puma や `psql` を終了する |
| `データベース mw_bench_template がありません` | `bin/rails db:setup bench:seed` を実行する |
| サーバーが起動しない | `tmp/bench/server.log` を見る |
| DB を最初から作り直したい | `docker compose down -v` でデータごと消し、クイックスタートの手順をやり直す |
