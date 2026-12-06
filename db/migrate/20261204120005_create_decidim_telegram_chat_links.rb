# frozen_string_literal: true

class CreateDecidimTelegramChatLinks < ActiveRecord::Migration[7.1]
  def change
    create_table :decidim_telegram_chat_links do |t|
      t.references :decidim_telegram_bot, null: false, foreign_key: true, index: true
      t.bigint :chat_id, null: false
      t.string :chat_title
      t.references :decidim_participatory_space, polymorphic: true, null: false, index: { name: "index_decidim_telegram_chat_links_on_space" }
      t.boolean :active, null: false, default: true
      t.boolean :notify_meetings, null: false, default: true
      t.boolean :notify_debates, null: false, default: true

      t.timestamps
    end

    add_index :decidim_telegram_chat_links, [:decidim_telegram_bot_id, :chat_id], unique: true, name: "index_decidim_telegram_chat_links_on_bot_and_chat"
  end
end
