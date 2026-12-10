# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_10_000000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "characters", force: :cascade do |t|
    t.string "name", null: false
    t.integer "rarity", limit: 2, null: false
    t.check_constraint "rarity >= 1 AND rarity <= 5", name: "characters_rarity_range"
  end

  create_table "scores", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.integer "value", null: false
    t.datetime "recorded_at", null: false
    t.index ["value", "id"], name: "index_scores_on_value_and_id", order: { value: :desc }
  end

  create_table "user_characters", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "character_id", null: false
    t.datetime "acquired_at", null: false
    t.index ["user_id", "acquired_at", "id"], name: "index_user_characters_on_user_id_and_acquired_at_and_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "name", null: false
    t.integer "stones", default: 0, null: false
    t.check_constraint "stones >= 0", name: "users_stones_non_negative"
  end

  add_foreign_key "scores", "users"
  add_foreign_key "user_characters", "characters"
  add_foreign_key "user_characters", "users"
end
