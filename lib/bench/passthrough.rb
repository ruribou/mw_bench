module Bench
  # 何もせず次へ渡すだけのミドルウェア。「1層増えること」自体のコストを測る。
  class Passthrough
    def initialize(app)
      @app = app
    end

    def call(env)
      @app.call(env)
    end
  end
end
