class CreateGameTables < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :name, null: false
      t.integer :stones, null: false, default: 0
      t.check_constraint "stones >= 0", name: "users_stones_non_negative"
    end

    create_table :characters do |t|
      t.string :name, null: false
      t.integer :rarity, null: false, limit: 2
      t.check_constraint "rarity BETWEEN 1 AND 5", name: "characters_rarity_range"
    end

    # usersとcharactersは削除も主キー更新もしないので、外部キー列だけのインデックスは張らない。
    # 使われないインデックスはPOST系の書き込みを重くするだけになる。
    create_table :user_characters do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.references :character, null: false, foreign_key: true, index: false
      t.datetime :acquired_at, null: false
      # GET /users/:id/characters: ユーザーで絞り、取得日時の新しい順に読む
      t.index %i[user_id acquired_at id]
    end

    create_table :scores do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.integer :value, null: false
      t.datetime :recorded_at, null: false
      # GET /ranking: ORDER BY value DESC, id ASC LIMIT 100
      t.index %i[value id], order: { value: :desc }
    end
  end
end
