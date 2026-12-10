class RankingsController < ApplicationController
  LIMIT = 100

  def show
    rows = Score.joins(:user).order(value: :desc, id: :asc).limit(LIMIT)
      .pluck("users.id", "users.name", :value, :recorded_at)

    render json: {
      ranking: rows.map.with_index(1) do |(user_id, name, value, recorded_at), rank|
        { rank: rank, user_id: user_id, name: name, value: value, recorded_at: recorded_at }
      end
    }
  end
end
