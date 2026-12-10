module Bench
  # 固定シードからテストデータを作る。何度実行しても同じ内容になる。
  module Dataset
    SEED = 20_260_101
    BASE_TIME = Time.utc(2026, 1, 1)
    PERIOD_SECONDS = 90 * 24 * 60 * 60

    USERS = 10_000
    STONES = 1_000_000_000
    CHARACTERS_BY_RARITY = { 5 => 5, 4 => 15, 3 => 30, 2 => 25, 1 => 25 }.freeze # 計100体
    # ユーザーごとの件数を揃え、どのユーザーに当たってもレスポンスサイズがほぼ同じになるようにする
    CHARACTERS_PER_USER = 20 # 計200,000件
    SCORES_PER_USER = 10     # 計100,000件
    MAX_SCORE = 1_000_000

    BATCH_SIZE = 5_000

    module_function

    def load!
      random = Random.new(SEED)

      ActiveRecord::Base.transaction do
        ActiveRecord::Base.connection.execute(
          "TRUNCATE users, characters, user_characters, scores RESTART IDENTITY"
        )
        insert(User, (1..USERS).lazy.map { |i| { name: format("user%05d", i), stones: STONES } })

        rarities = CHARACTERS_BY_RARITY.flat_map { |rarity, count| [ rarity ] * count }
        insert(Character, rarities.each_with_index.map { |rarity, i|
          { name: format("character%03d", i + 1), rarity: rarity }
        })
        ids_by_rarity = Character.order(:id).pluck(:rarity, :id).group_by(&:first).transform_values { |v| v.map(&:last) }

        insert(UserCharacter, each_user(CHARACTERS_PER_USER).map { |user_id|
          { user_id: user_id,
            character_id: ids_by_rarity.fetch(Gacha.pick_rarity(random)).sample(random: random),
            acquired_at: BASE_TIME + random.rand(PERIOD_SECONDS) }
        })
        insert(Score, each_user(SCORES_PER_USER).map { |user_id|
          { user_id: user_id, value: random.rand(MAX_SCORE), recorded_at: BASE_TIME + random.rand(PERIOD_SECONDS) }
        })
      end

      ActiveRecord::Base.connection.execute("VACUUM (FREEZE, ANALYZE)")
    end

    # 実際の運用と同じく、1ユーザーの行がテーブル全体に散らばる順で作る
    def each_user(times)
      (0...(USERS * times)).lazy.map { |i| i % USERS + 1 }
    end

    def insert(model, rows)
      rows.each_slice(BATCH_SIZE) { |batch| model.insert_all!(batch) }
    end
  end
end
