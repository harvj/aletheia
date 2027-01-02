class AuthSessionsController < ActionController::Base
  include AletheiaSessionAccess
  protect_from_forgery with: :exception
  before_action :private_response
  before_action :require_registration

  def login
    return head :no_content unless deliberate_navigation?
    return redirect_to "/" if resolve_session && @grant_active

    reset_session
    browser = SecureRandom.hex(32)
    expires = 5.minutes.from_now
    AletheiaOidcAttempt.where(host: request.host, expires_at: ...Time.current).delete_all
    attempt = AletheiaOidcAttempt.create!(host: request.host, client_id: auth_registration.id,
      browser_digest: Digest::SHA256.hexdigest(browser), state: SecureRandom.hex(32),
      nonce: SecureRandom.hex(32), verifier: SecureRandom.urlsafe_base64(64), started: true, expires_at: expires)
    write_opaque_cookie(ATTEMPT_COOKIE, browser, expires)
    prompt = "login" if cookies[REAUTHENTICATE_COOKIE]
    redirect_to auth_provider.authorization_url(attempt, prompt:), allow_other_host: true
  rescue AletheiaAuth::Unavailable
    attempt&.destroy!
    head :service_unavailable
  end

  def callback
    state, code, error = callback_parameters
    browser = cookies[ATTEMPT_COOKIE]
    raise AletheiaAuth::Invalid unless OPAQUE.match?(state) && browser && OPAQUE.match?(browser)

    attempt = AletheiaOidcAttempt.consume(state:, host: request.host, client_id: auth_registration.id,
      browser_digest: Digest::SHA256.hexdigest(browser))
    raise AletheiaAuth::Invalid unless attempt

    cookies.delete(ATTEMPT_COOKIE, secure: true, path: "/")
    raise AletheiaAuth::Invalid unless code.present? && error.nil?

    identity = auth_provider.exchange(code, attempt)
    raise AletheiaAuth::Invalid unless auth_provider.active?(identity.grant, subject: identity.subject)

    username = optional_username(identity)
    token = SecureRandom.hex(32)
    previous = stored_session
    AletheiaSession.transaction do
      AletheiaSession.where(expires_at: ...Time.current).delete_all
      AletheiaSession.create!(host: request.host, client_id: auth_registration.id,
        token_digest: Digest::SHA256.hexdigest(token), subject: identity.subject, username:,
        encrypted_grant: AletheiaSession.encrypt(identity.grant), expires_at: identity.expires_at)
    end
    retire_session(previous)
    reset_session
    write_opaque_cookie(SESSION_COOKIE, token, identity.expires_at)
    cookies.delete(REAUTHENTICATE_COOKIE, secure: true, path: "/")
    redirect_to "/"
  rescue AletheiaAuth::Invalid, ArgumentError
    head :bad_request
  rescue AletheiaAuth::Unavailable
    head :service_unavailable
  end

  def destinations
    record = resolve_session
    return head :unauthorized unless record && request.headers["X-Continuum-Shell"] == record.shell_context
    return head :no_content unless @grant_active

    evidence = session_provider(record).evidence(record.access_grant, subject: record.subject)
    return head :no_content unless evidence

    fresh = AletheiaSession.where(id: record.id).where("expires_at > ?", Time.current)
    return head :unauthorized unless fresh.update_all(username: evidence.username) == 1

    expires = [evidence.expires_at, record.expires_at].min
    return head :no_content unless expires.future?

    render json: { username: evidence.username, ttl_ms: ((expires - Time.current) * 1000).floor,
      destinations: shell_destinations(evidence.destinations) }
  rescue AletheiaAuth::Unavailable, AletheiaAuth::Invalid, ActiveSupport::MessageEncryptor::InvalidMessage
    head :no_content
  end

  def destroy
    confirmed = end_browser_sign_in(stored_session)
    cookies.delete(SESSION_COOKIE, secure: true, path: "/")
    cookies.delete(ATTEMPT_COOKIE, secure: true, path: "/")
    reset_session
    return redirect_to "/", status: :see_other if confirmed

    # Auth may still have a session here, so the next sign-in must ask for the password.
    write_opaque_cookie(REAUTHENTICATE_COOKIE, "1", 1.day.from_now)
    render :logout_unconfirmed
  end

  private

  def shell_destinations(ids)
    config = Rails.application.config.x
    snapshot = config.site_art.snapshot
    config.shell_registry.destinations(ids).map do |entry|
      icon = snapshot[ShellRegistry::ICONS[entry["id"]]]
      icon ? entry.merge("icon" => "/favicon/#{icon.digest}#{icon.extension}") : entry
    end
  end

  # Auth ends its session in this browser and every grant made from it, which signs out
  # the other Aletheia sites here at their next check. Other browsers stay signed in.
  def end_browser_sign_in(record)
    return false unless record && AletheiaSession.where(id: record.id).delete_all == 1

    provider = session_provider(record)
    return true if provider.end_auth_session(record.access_grant)

    provider.revoke(record.access_grant)
    false
  rescue AletheiaAuth::Unavailable, AletheiaAuth::Invalid, ActiveSupport::MessageEncryptor::InvalidMessage
    false
  end

  def retire_session(record)
    return unless record && AletheiaSession.where(id: record.id).delete_all == 1

    session_provider(record).revoke(record.access_grant)
  rescue AletheiaAuth::Unavailable, AletheiaAuth::Invalid, ActiveSupport::MessageEncryptor::InvalidMessage
    # All local handles are invalidated even during an Auth outage.
  end

  def optional_username(identity)
    auth_provider.evidence(identity.grant, subject: identity.subject)&.username
  rescue AletheiaAuth::Unavailable, AletheiaAuth::Invalid
    nil
  end

  def deliberate_navigation?
    request.headers["Sec-Fetch-Mode"].in?([nil, "navigate"]) &&
      request.headers["Sec-Fetch-Dest"].in?([nil, "document"]) &&
      [request.headers["Purpose"], request.headers["Sec-Purpose"]].none? { |value| value.to_s.include?("prefetch") }
  end

  def callback_parameters
    raise AletheiaAuth::Invalid if request.query_string.bytesize > 8192

    values = {}
    URI.decode_www_form(request.query_string).each do |key, value|
      raise AletheiaAuth::Invalid if values.key?(key) || key.match?(/\A(?:state|code|error)\[/)
      values[key] = value
    end
    values.values_at("state", "code", "error")
  end

  def require_registration
    head :not_found unless auth_registration
  end

  def private_response
    response.headers["Cache-Control"] = "no-store"
    response.headers["Referrer-Policy"] = "no-referrer"
  end
end
