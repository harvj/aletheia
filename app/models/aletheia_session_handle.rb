class AletheiaSessionHandle < ActiveRecord::Base
  # v0.3.2 must be able to resume on this schema. See docs/ALETHEIA_IDENTITY_MIGRATION.md.
  self.table_name = "continuum_session_handles"

  belongs_to :aletheia_session, foreign_key: :continuum_session_id, inverse_of: :aletheia_session_handles
end
