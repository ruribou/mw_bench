class GachaController < ApplicationController
  before_action :require_user_id

  def create
    drawn = Gacha.draw!(current_user_id)
    character = drawn.character

    render status: :created, json: {
      id: drawn.id,
      character: { id: character.id, name: character.name, rarity: character.rarity },
      stones: drawn.user.stones
    }
  rescue Gacha::InsufficientStones
    render json: { error: "insufficient_stones" }, status: :unprocessable_content
  end
end
