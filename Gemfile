# frozen_string_literal: true

source "https://rubygems.org"

ruby RUBY_VERSION

gemspec

# The full `decidim` meta-gem is needed by the generated test app
# (spec/decidim_dummy_app), which loads every core module.
gem "decidim", "~> 0.32.1"

gem "bootsnap", "~> 1.23"
gem "puma", ">= 6.3.1"

group :development, :test do
  gem "byebug", "~> 13.0", platform: :mri
  gem "decidim-dev", "~> 0.32.1"
  gem "rspec-rails"
  gem "webmock"
end

# Required by the generated test app in the development environment
# (e.g. its routes mount LetterOpenerWeb), as in Decidim's module template.
group :development do
  gem "faker", "~> 3.2"
  gem "letter_opener_web", "~> 3.0"
  gem "listen", "~> 3.10"
  gem "web-console", "~> 4.3"
end
