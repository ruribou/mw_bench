class User < ApplicationRecord
  has_many :user_characters
  has_many :scores
end
