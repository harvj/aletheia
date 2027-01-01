class AletheiaOidcAttempt < ActiveRecord::Base
  # v0.3.2 must be able to resume on this schema. See docs/ALETHEIA_IDENTITY_MIGRATION.md.
  self.table_name = "continuum_oidc_attempts"

  def self.consume(state:, host:, client_id:, browser_digest:)
    transaction do
      attempt = lock.find_by(state:, host:, client_id:, browser_digest:)
      if attempt
        attempt.destroy!
        attempt if attempt.started? && attempt.expires_at.future?
      end
    end
  end
end
