# frozen_string_literal: true

require "spec_helper"

describe "Decidim::Telegram::VERSION" do
  it "has a semantic version" do
    expect(Decidim::Telegram::VERSION).to match(/\A\d+\.\d+\.\d+/)
  end

  it "loads the public and admin engines" do
    expect(Decidim::Telegram::Engine).to be < Rails::Engine
    expect(Decidim::Telegram::AdminEngine).to be < Rails::Engine
  end
end
