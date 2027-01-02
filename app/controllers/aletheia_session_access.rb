module AletheiaSessionAccess
  SESSION_COOKIE = "__Host-continuum-session".freeze
  ATTEMPT_COOKIE = "__Host-continuum-oidc".freeze
  RECEIVER_COOKIE = "__Host-continuum-receiver".freeze
  # The only cookie other harvj.com apps can see or set. It names the site that signed in and
  # grants nothing: the named site still has to prove that it holds the session.
  HINT_COOKIE = "aletheia_signed_in_at".freeze
  # Also visible to them. It only makes the next sign-in on any Aletheia site ask for the password.
  REAUTHENTICATE_COOKIE = "aletheia_reauthenticate".freeze
  # Auth's longest browser session. Cookies and expired records are kept this long so that a
  # person can be signed in again through Auth, and log out, after the session itself expires.
  REMEMBER = 7.days
  OPAQUE = /\A[0-9a-f]{64}\z/

  private

  def auth_registration
    Rails.application.config.x.auth_registrations[request.host]
  end

  def auth_provider
    @auth_provider ||= Rails.application.config.x.auth_provider.call(auth_registration)
  end

  def stored_session(expired: false)
    token = cookies[SESSION_COOKIE]
    return unless auth_registration && token.is_a?(String) && OPAQUE.match?(token)

    record = AletheiaSession.for_cookie(request.host, Digest::SHA256.hexdigest(token), expired:)
    record if record && session_registration(record)
  end

  def session_registration(record)
    registration = Rails.application.config.x.auth_registrations[record.host]
    registration if registration&.id == record.client_id
  end

  def session_provider(record)
    Rails.application.config.x.auth_provider.call(session_registration(record))
  end

  def resolve_session
    record = stored_session
    return unless record

    begin
      unless session_provider(record).active?(record.access_grant, subject: record.subject)
        record.destroy!
        cookies.delete(SESSION_COOKIE, secure: true, path: "/")
        clear_shared_cookie(HINT_COOKIE)
        return
      end
      @grant_active = true
    rescue AletheiaAuth::Unavailable, AletheiaAuth::Invalid
      # Keep the previously verified identity through an outage until its local
      # deadline. Release no authorization evidence from this request.
    rescue ActiveSupport::MessageEncryptor::InvalidMessage
      record.destroy!
      cookies.delete(SESSION_COOKIE, secure: true, path: "/")
      return
    end
    record if record.expires_at.future? && AletheiaSession.exists?(record.id)
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionTimeoutError
    nil
  end

  def deliberate_navigation?
    request.get? && request.headers["Sec-Fetch-Mode"].in?([nil, "navigate"]) &&
      request.headers["Sec-Fetch-Dest"].in?([nil, "document"]) &&
      [request.headers["Purpose"], request.headers["Sec-Purpose"]].none? { |value| value.to_s.include?("prefetch") }
  end

  # The Aletheia site that last signed this browser in, when this site has no live session.
  def session_holder
    holder = AletheiaAuth::HOSTS.find { |host| host == cookies[HINT_COOKIE] }
    holder if holder && auth_registration && !stored_session
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionTimeoutError
    nil
  end

  # Ask the holder for a ticket that only this browser can redeem here.
  def request_shared_session(holder)
    # Two tabs opened together share one receiver cookie.
    browser = cookies[RECEIVER_COOKIE]
    browser = SecureRandom.hex(32) unless browser && OPAQUE.match?(browser)
    write_opaque_cookie(RECEIVER_COOKIE, browser, 1.minute.from_now)
    query = { to: request.host, challenge: Digest::SHA256.hexdigest(browser) }
    redirect_to "https://#{holder}/auth/share?#{query.to_query}", allow_other_host: true
  end

  def write_shared_cookie(name, value, expiry)
    cookies[name] = { value:, domain: "harvj.com", expires: expiry, secure: true, httponly: true, same_site: :lax,
      path: "/" }
  end

  def clear_shared_cookie(name)
    cookies.delete(name, domain: "harvj.com", secure: true, path: "/")
  end

  def write_opaque_cookie(name, value, expiry)
    cookies[name] = { value:, expires: expiry, secure: true, httponly: true, same_site: :lax, path: "/" }
  end
end
