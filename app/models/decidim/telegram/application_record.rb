# frozen_string_literal: true

module Decidim
  module Telegram
    # Abstract base class for the models of this engine.
    class ApplicationRecord < ActiveRecord::Base
      self.abstract_class = true
    end
  end
end
