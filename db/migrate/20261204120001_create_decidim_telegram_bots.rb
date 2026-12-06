# frozen_string_literal: true

class CreateDecidimTelegramBots < ActiveRecord::Migration[7.1]
  def change
    create_table :decidim_telegram_bots do |t|
      t.references :decidim_organization, null: false, foreign_key: true, index: { unique: true }
      t.string :username, null: false
      # Encrypted with Decidim::AttributeEncryptor (Decidim::RecordEncryptor).
      t.text :token
      t.text :webhook_secret
      t.string :status, null: false, default: "draft"
      t.datetime :webhook_registered_at

      t.timestamps
    end
  end
end
