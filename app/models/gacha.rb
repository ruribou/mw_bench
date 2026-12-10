class Gacha
  COST = 5

  # レアリティごとの排出確率（%）。合計100。同じレアリティの中では等確率。
  RATES = { 5 => 3, 4 => 12, 3 => 35, 2 => 30, 1 => 20 }.freeze

  class InsufficientStones < StandardError; end

  def self.pick_rarity(random = Random)
    point = random.rand(100)
    RATES.each do |rarity, rate|
      return rarity if point < rate
      point -= rate
    end
  end

  # 石の消費とキャラの付与を1トランザクションで行う。
  # 行ロックにより、同じユーザーの同時リクエストでも石は負にならない。
  def self.draw!(user_id)
    character = Character.by_rarity.fetch(pick_rarity).sample

    User.transaction do
      user = User.lock.find(user_id)
      raise InsufficientStones if user.stones < COST

      user.update!(stones: user.stones - COST)
      user.user_characters.create!(character: character, acquired_at: Time.current)
    end
  end
end
