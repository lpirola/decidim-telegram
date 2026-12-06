# frozen_string_literal: true

class CreateDecidimTelegramInboundUpdates < ActiveRecord::Migration[7.1]
  def change
    create_table :decidim_telegram_inbound_updates do |t|
      t.references :decidim_telegram_bot, null: false, foreign_key: true, index: false
      t.bigint :update_id, null: false
      t.jsonb :payload, null: false, default: {}
      t.datetime :processed_at

      t.timestamps
    end

    # Telegram redelivers an update when our 200 is slow: one row per
    # (bot, update_id) makes the webhook idempotent.
    add_index :decidim_telegram_inbound_updates,
              [:decidim_telegram_bot_id, :update_id],
              unique: true,
              name: "index_decidim_telegram_inbound_updates_on_bot_and_update"
    add_index :decidim_telegram_inbound_updates, :created_at
  end
end
