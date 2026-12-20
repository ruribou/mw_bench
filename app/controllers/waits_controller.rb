class WaitsController < ApplicationController
  SECONDS = 0.1

  # 外部APIの応答待ちのように、CPUもDBも使わずに待つだけの処理。
  def show
    sleep SECONDS
    render json: { status: "ok" }
  end
end
