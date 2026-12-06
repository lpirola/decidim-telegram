# frozen_string_literal: true

class CreateDecidimTelegramOutboundMessages < ActiveRecord::Migration[7.1]
  def change
    create_table :decidim_telegram_outbound_messages do |t|
      t.references :decidim_telegram_bot, null: false, foreign_key: true, index: false
      # The group the message was sent to. Kept (nullified) when the group
      # link is removed, so the map still resolves replies.
      t.references :decidim_telegram_chat_link, null: true, foreign_key: { on_delete: :nullify }, index: false
      t.bigint :chat_id, null: false
      # Filled with the id returned by `sendMessage`. A row without it is the
      # claim of a send in progress (one send per group and resource).
      t.bigint :message_id
      t.string :resource_gid, null: false

      t.timestamps
    end

    add_index :decidim_telegram_outbound_messages,
              [:decidim_telegram_chat_link_id, :resource_gid],
              unique: true,
              name: "index_decidim_telegram_outbound_messages_on_link_and_resource"
    add_index :decidim_telegram_outbound_messages,
              [:decidim_telegram_bot_id, :chat_id, :message_id],
              unique: true,
              name: "index_decidim_telegram_outbound_messages_on_bot_chat_message"
  end
end
