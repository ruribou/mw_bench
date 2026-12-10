class Score < ApplicationRecord
  belongs_to :user

  validates :value, numericality: { only_integer: true, in: 0..2_147_483_647 }
end
