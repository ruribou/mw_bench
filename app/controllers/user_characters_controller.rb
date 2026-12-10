class UserCharactersController < ApplicationController
  def index
    user = User.find(params[:user_id])
    rows = user.user_characters.joins(:character).order(acquired_at: :desc, id: :desc)
      .pluck(:id, "characters.id", "characters.name", "characters.rarity", :acquired_at)

    render json: {
      user_id: user.id,
      characters: rows.map do |id, character_id, name, rarity, acquired_at|
        { id: id, character_id: character_id, name: name, rarity: rarity, acquired_at: acquired_at }
      end
    }
  end
end
