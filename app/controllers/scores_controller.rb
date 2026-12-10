class ScoresController < ApplicationController
  before_action :require_user_id

  def create
    score = User.find(current_user_id).scores.new(value: params[:value], recorded_at: Time.current)

    if score.save
      render json: { id: score.id, value: score.value, recorded_at: score.recorded_at }, status: :created
    else
      render json: { error: "invalid_score", details: score.errors.full_messages }, status: :unprocessable_content
    end
  end
end
