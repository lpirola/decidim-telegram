# frozen_string_literal: true

$LOAD_PATH.push File.expand_path("lib", __dir__)

require "decidim/telegram/version"

Gem::Specification.new do |s|
  s.version = Decidim::Telegram::VERSION
  s.authors = ["Lappis-UnB"]
  s.email = [""]
  s.license = "AGPL-3.0-or-later"
  s.homepage = "https://github.com/lpirola/decidim-telegram"
  s.metadata = { "rubygems_mfa_required" => "true" }
  s.required_ruby_version = ">= 3.3"

  s.name = "decidim-telegram"
  s.summary = "Telegram channel for Decidim organizations"
  s.description = "Plugin Decidim que adiciona um canal Telegram no nível da organização: webhook seguro, " \
                  "vínculo de identidade, grupos por espaço participativo e avisos de reuniões e debates."

  s.files = Dir.chdir(__dir__) do
    `git ls-files -z`.split("\x0").select do |f|
      (File.expand_path(f) == __FILE__) ||
        f.start_with?(*%w(app/ config/ db/ lib/ LICENSE-AGPLv3.txt Rakefile README.md))
    end
  end

  s.add_dependency "decidim-core", "~> 0.32.1"
end
