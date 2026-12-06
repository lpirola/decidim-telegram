# frozen_string_literal: true

namespace :decidim_telegram do
  desc "Deletes stored Telegram updates older than DAYS days (default: Decidim::Telegram.inbound_updates_retention_days)"
  task :purge_inbound_updates, [:days] => :environment do |_task, args|
    days = args[:days].presence || ENV["DAYS"].presence || Decidim::Telegram.inbound_updates_retention_days
    deleted = Decidim::Telegram::PurgeInboundUpdatesJob.perform_now(days)
    puts "Deleted #{deleted} Telegram inbound updates older than #{days} days"
  end
end
