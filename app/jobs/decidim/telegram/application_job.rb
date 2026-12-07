# frozen_string_literal: true

module Decidim
  module Telegram
    # Base class of the jobs of this gem.
    #
    # Jobs are enqueued only after the surrounding transaction commits. Core
    # commands publish their events (new meeting, new debate...) inside their
    # transaction; with an in-process adapter (Async) a job enqueued there can
    # run before the commit, find no record and do nothing. Decidim sets this
    # on `Decidim::ApplicationJob` from 0.32.2 on; 0.32.1 does not, so the gem
    # sets it itself.
    class ApplicationJob < Decidim::ApplicationJob
      self.enqueue_after_transaction_commit = true
    end
  end
end
