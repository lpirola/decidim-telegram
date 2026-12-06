# frozen_string_literal: true

class CreateDecidimTelegramGroupLinkTokens < ActiveRecord::Migration[7.1]
  def change
    create_table :decidim_telegram_group_link_tokens do |t|
      t.references :decidim_telegram_bot, null: false, foreign_key: true, index: true
      t.references :decidim_participatory_space, polymorphic: true, null: false, index: { name: "index_decidim_telegram_group_link_tokens_on_space" }
      # Admin that generated the link.
      t.references :decidim_user, null: false, foreign_key: { to_table: :decidim_users }, index: true
      # SHA256 of the random token; the token itself is never stored.
      t.string :token_digest, null: false
      t.datetime :expires_at, null: false
      t.datetime :consumed_at

      t.timestamps
    end

    add_index :decidim_telegram_group_link_tokens, :token_digest, unique: true
  end
end
