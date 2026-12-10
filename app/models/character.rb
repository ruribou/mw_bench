class Character < ApplicationRecord
  has_many :user_characters

  # マスタは起動中に変わらないので、プロセス内に保持する
  def self.by_rarity
    @by_rarity ||= order(:id).to_a.group_by(&:rarity).freeze
  end
end
