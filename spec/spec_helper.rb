# frozen_string_literal: true

require "decidim/dev"

ENV["ENGINE_ROOT"] = File.dirname(__dir__)

Decidim::Dev.dummy_app_path = File.expand_path(File.join("spec", "decidim_dummy_app"))

require "decidim/dev/test/base_spec_helper"

# No real network calls (e.g. to api.telegram.org) in specs: every request to
# the Bot API must be stubbed with WebMock. Localhost stays allowed for
# Capybara/Selenium.
require "webmock/rspec"
WebMock.disable_net_connect!(allow_localhost: true)

require "decidim/telegram/test/factories"
require "decidim/meetings/test/factories"
require "decidim/debates/test/factories"

RSpec.configure do |config|
  # Handlers registered by a spec must not leak into the next one.
  config.around do |example|
    handlers = Decidim::Telegram::UpdateRouter.handlers.dup
    example.run
    Decidim::Telegram::UpdateRouter.handlers.replace(handlers)
  end
end
