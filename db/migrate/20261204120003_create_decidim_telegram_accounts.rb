# frozen_string_literal: true

class CreateDecidimTelegramAccounts < ActiveRecord::Migration[7.1]
  def change
    create_table :decidim_telegram_accounts do |t|
      t.references :decidim_telegram_bot, null: false, foreign_key: true, index: false
      t.references :decidim_user, null: false, foreign_key: { to_table: :decidim_users }, index: true
      t.bigint :telegram_user_id, null: false
      # Optional Telegram @username (LGPD: only shown to the owner, never on
      # the public profile).
      t.string :username

      t.timestamps
    end

    add_index :decidim_telegram_accounts,
              [:decidim_telegram_bot_id, :telegram_user_id],
              unique: true,
              name: "index_decidim_telegram_accounts_on_bot_and_telegram_user"
    add_index :decidim_telegram_accounts,
              [:decidim_telegram_bot_id, :decidim_user_id],
              unique: true,
              name: "index_decidim_telegram_accounts_on_bot_and_user"
  end
end
