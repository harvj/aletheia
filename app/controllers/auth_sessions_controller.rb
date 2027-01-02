class AuthSessionsController < ActionController::Base
  include AletheiaSessionAccess
  protect_from_forgery with: :exception
  before_action :private_response
  before_action :require_registration

  def login
    return head :no_content unless deliberate_navigation?
    return redirect_to "/" if resolve_session && @grant_active

    return request_shared_session unless sign_in_host?

    start_sign_in
  rescue AletheiaAuth::Unavailable
    params[:resume] ? redirect_to("/") : head(:service_unavailable)
  end

  # Runs on the sign-in host for another Aletheia site, signing in through Auth first if needed.
  # The challenge ties the ticket to the browser that holds the matching receiver cookie.
  def share
    return head :no_content unless deliberate_navigation?

    target = (AletheiaAuth::HOSTS - [request.host]).find { |host| host == params[:to] }
    return head :bad_request unless target && params[:challenge].is_a?(String) && OPAQUE.match?(params[:challenge])

    record = stored_session
    record ? send_ticket(record, target, params[:challenge]) : start_sign_in(to: target, challenge: params[:challenge])
  rescue AletheiaAuth::Unavailable, ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionTimeoutError
    redirect_to "https://#{target}/auth/join", allow_other_host: true
  end

  def join
    return head :no_content unless deliberate_navigation?

    record, token = redeem_ticket(params[:ticket], cookies[RECEIVER_COOKIE])
    if record
      reset_session
      cookies.delete(RECEIVER_COOKIE, secure: true, path: "/")
      write_opaque_cookie(SESSION_COOKIE, token, REMEMBER.from_now)
      redirect_to "/"
    else
      # Without the hint, the public page is shown instead of trying again. Another tab may
      # have signed this site in already.
      clear_shared_cookie(HINT_COOKIE) unless stored_session
      redirect_to "/"
    end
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
    previous = stored_session(expired: true)
    record = AletheiaSession.transaction do
      AletheiaSession.where(expires_at: ...REMEMBER.ago).delete_all
      AletheiaSession.create!(host: request.host, client_id: auth_registration.id,
        token_digest: Digest::SHA256.hexdigest(token), subject: identity.subject, username:,
        encrypted_grant: AletheiaSession.encrypt(identity.grant), expires_at: identity.expires_at)
    end
    retire_session(previous)
    reset_session
    write_opaque_cookie(SESSION_COOKIE, token, REMEMBER.from_now)
    write_shared_cookie(HINT_COOKIE, "1", REMEMBER.from_now)
    clear_shared_cookie(REAUTHENTICATE_COOKIE)
    target, challenge = attempt.receiver_bindings.values_at("to", "challenge")
    target ? send_ticket(record, target, challenge) : redirect_to("/")
  rescue AletheiaAuth::Invalid, ArgumentError
    head :bad_request
  rescue AletheiaAuth::Unavailable
    head :service_unavailable
  end

  def destinations
    # An expired page stays as it is until the person navigates. Reloading it here would keep
    # an unattended Auth session in use.
    return head :no_content if expired_context?

    record = resolve_session
    return head :unauthorized unless record && request.headers["X-Continuum-Shell"] == record.shell_context
    return head :no_content unless @grant_active

    evidence = auth_provider.evidence(record.access_grant, subject: record.subject)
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
    confirmed = end_browser_sign_in(stored_session(expired: true))
    clear_shared_cookie(HINT_COOKIE)
    cookies.delete(SESSION_COOKIE, secure: true, path: "/")
    cookies.delete(ATTEMPT_COOKIE, secure: true, path: "/")
    reset_session
    return redirect_to "/", status: :see_other if confirmed

    # Auth may still have a session here, so the next sign-in must ask for the password.
    write_shared_cookie(REAUTHENTICATE_COOKIE, "1", 1.day.from_now)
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

  def expired_context?
    record = stored_session(expired: true)
    record && !record.expires_at.future? && request.headers["X-Continuum-Shell"] == record.shell_context
  end

  # Deleting the record signs out all three sites here, whatever Auth answers. Auth then ends
  # its own session in this browser. Other browsers stay signed in.
  def end_browser_sign_in(record)
    return false unless record && AletheiaSession.where(id: record.id).delete_all == 1

    provider = auth_provider
    return true if provider.end_auth_session(record.access_grant)

    provider.revoke(record.access_grant)
    false
  rescue AletheiaAuth::Unavailable, AletheiaAuth::Invalid, ActiveSupport::MessageEncryptor::InvalidMessage
    false
  end

  def start_sign_in(receiver = {})
    # Without the hint, a person who stops at Auth's login page can still open the public page.
    clear_shared_cookie(HINT_COOKIE)
    reset_session
    browser = SecureRandom.hex(32)
    expires = 5.minutes.from_now
    AletheiaOidcAttempt.where(host: request.host, expires_at: ...Time.current).delete_all
    attempt = AletheiaOidcAttempt.create!(host: request.host, client_id: auth_registration.id,
      browser_digest: Digest::SHA256.hexdigest(browser), state: SecureRandom.hex(32), nonce: SecureRandom.hex(32),
      verifier: SecureRandom.urlsafe_base64(64), started: true, receiver_bindings: receiver, expires_at: expires)
    write_opaque_cookie(ATTEMPT_COOKIE, browser, expires)
    prompt = "login" if cookies[REAUTHENTICATE_COOKIE]
    redirect_to auth_provider.authorization_url(attempt, prompt:), allow_other_host: true
  rescue AletheiaAuth::Unavailable
    attempt&.destroy!
    raise
  end

  # The ticket works once, for 30 seconds, on the target site.
  def send_ticket(record, target, challenge)
    ticket = SecureRandom.hex(32)
    record.aletheia_session_handles.find_or_initialize_by(host: target).update!(browser_digest: challenge,
      ticket_digest: Digest::SHA256.hexdigest(ticket), ticket_expires_at: [30.seconds.from_now, record.expires_at].min)
    redirect_to "https://#{target}/auth/join?#{{ ticket: }.to_query}", allow_other_host: true
  end

  def redeem_ticket(ticket, browser)
    return unless [ticket, browser].all? { |value| value.is_a?(String) && OPAQUE.match?(value) }

    handle = AletheiaSessionHandle.find_by(host: request.host, ticket_digest: Digest::SHA256.hexdigest(ticket))
    return unless handle

    token = SecureRandom.hex(32)
    handle.with_lock do
      record = handle.aletheia_session
      if handle.ticket_digest == Digest::SHA256.hexdigest(ticket) && handle.ticket_expires_at&.future? &&
          ActiveSupport::SecurityUtils.secure_compare(handle.browser_digest, Digest::SHA256.hexdigest(browser)) &&
          record.active? && record.expires_at.future?
        handle.update!(ticket_digest: nil, ticket_expires_at: nil, token_digest: Digest::SHA256.hexdigest(token))
        [record, token]
      end
    end
  rescue ActiveRecord::RecordNotFound, ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionTimeoutError
    nil
  end

  def retire_session(record)
    return unless record && AletheiaSession.where(id: record.id).delete_all == 1
    return unless record.expires_at.future?

    auth_provider.revoke(record.access_grant)
  rescue AletheiaAuth::Unavailable, AletheiaAuth::Invalid, ActiveSupport::MessageEncryptor::InvalidMessage
    # All local handles are invalidated even during an Auth outage.
  end

  def optional_username(identity)
    auth_provider.evidence(identity.grant, subject: identity.subject)&.username
  rescue AletheiaAuth::Unavailable, AletheiaAuth::Invalid
    nil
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
