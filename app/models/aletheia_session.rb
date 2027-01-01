class AletheiaSession < ActiveRecord::Base
  # v0.3.2 must be able to resume on this schema. See docs/ALETHEIA_IDENTITY_MIGRATION.md.
  self.table_name = "continuum_sessions"

  has_many :aletheia_session_handles, foreign_key: :continuum_session_id, inverse_of: :aletheia_session

  def self.for_cookie(host, digest)
    active = where(active: true).where("expires_at > ?", Time.current)
    active.find_by(host:, token_digest: digest) ||
      active.joins(:aletheia_session_handles).find_by(aletheia_session_handles: { host:, token_digest: digest })
  end

  def self.encrypt(grant)
    encryptor.encrypt_and_sign(grant, purpose: "auth-access-token")
  end

  def access_grant
    self.class.encryptor.decrypt_and_verify(encrypted_grant, purpose: "auth-access-token")
  end

  def shell_context
    Digest::SHA256.hexdigest("continuum-shell:#{token_digest}")
  end

  def self.encryptor
    cipher = "aes-256-gcm"
    key = Rails.application.key_generator.generate_key("continuum auth grants",
      ActiveSupport::MessageEncryptor.key_len(cipher))
    ActiveSupport::MessageEncryptor.new(key, cipher:)
  end
end
