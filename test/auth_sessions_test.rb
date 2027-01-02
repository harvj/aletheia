ENV["RAILS_ENV"] = "test"
require_relative "../config/environment"
require "rails/test_help"
require "tmpdir"

if ENV["ALETHEIA_TEST_POSTGRES"] == "1"
  class AuthSessionsTest < ActionDispatch::IntegrationTest
    self.use_transactional_tests = false

    class Provider
      attr_accessor :active, :calls, :username, :eligible, :outage, :evidence_outage, :logout_allowed
      attr_reader :registration, :revoked, :ended, :prompt

      def initialize(registration)
        @registration = registration
        @active = true
        @logout_allowed = true
        @username = "jim"
        @eligible = %w[continuum-engine continuum muzeum]
        @calls = 0
      end

      def authorization_url(attempt, prompt: nil)
        @prompt = prompt
        "#{AletheiaAuth::ISSUER}/authorize?#{URI.encode_www_form(state: attempt.state, redirect_uri: @registration.callback)}"
      end

      def exchange(code, _attempt)
        raise AletheiaAuth::Invalid unless code == "verified-test-code"

        @calls += 1
        AletheiaAuth::Identity.new("subject", "grant", 5.minutes.from_now)
      end

      def active?(grant, subject:)
        raise AletheiaAuth::Unavailable if outage

        active && grant == "grant" && subject == "subject"
      end

      def evidence(_grant, subject:)
        raise AletheiaAuth::Unavailable if evidence_outage

        AletheiaAuth::Evidence.new(username, eligible, 45.seconds.from_now) if subject == "subject"
      end

      def end_auth_session(grant)
        return false if outage || !logout_allowed

        @ended = grant
        true
      end

      def revoke(grant)
        raise AletheiaAuth::Unavailable if outage

        @revoked = grant
      end
    end

    setup do
      @config = Rails.application.config.x
      @previous = [@config.auth_registration, @config.auth_provider, @config.shell_registry]
      @old_csrf = AuthSessionsController.allow_forgery_protection
      AuthSessionsController.allow_forgery_protection = true
      @config.auth_registration = AletheiaAuth::Registration.new("library.harvj.com", "aletheia", "test-only", nil)
      @provider = Provider.new(@config.auth_registration)
      @config.auth_provider = ->(registration) { registration == @provider.registration ? @provider : raise(KeyError) }
      @root = Pathname(Dir.mktmpdir)
      @config.shell_registry = ShellRegistry.new(@root.join("registry.json").to_s)
      https!
      host! "library.harvj.com"
      AletheiaSession.delete_all
      AletheiaOidcAttempt.delete_all
    end

    teardown do
      @config.auth_registration, @config.auth_provider, @config.shell_registry = @previous
      AuthSessionsController.allow_forgery_protection = @old_csrf
      FileUtils.remove_entry(@root)
    end

    test "all public hosts remain anonymous until deliberate unified sign-in" do
      AletheiaAuth::HOSTS.each do |host|
        reset!
        https!
        host! host
        get "/"
        assert_response :ok
        assert_select "nav a", count: 2
        assert_select "nav .primary-nav-links > span[aria-current=page]", count: 1
        assert_select "header a[href='/login'], header [aria-label=Home], header details", count: 0
        get "/login", headers: { "Sec-Purpose" => "prefetch" }
        assert_response :no_content
        open_directly("/login")
        get "/"
        assert_select ".shell-session-name", text: "jim"
        assert_select ".shell-session-panel a[href='https://auth.harvj.com/account?client_id=aletheia']", text: "User Profile"
        assert_select ".shell-session-panel a .shell-user-icon[aria-hidden=true]"
        assert_select ".shell-applications[hidden] li", count: 0
        assert_includes response.headers["Cache-Control"], "no-store"
      end
    end

    test "callbacks reject duplicate fields, unsolicited requests, cross-host use and replay" do
      get "/auth/callback", params: { code: "verified-test-code" }
      assert_response :bad_request
      state = begin_login
      get "/auth/callback?state=#{state}&state=#{state}&code=verified-test-code"
      assert_response :bad_request

      host! "network.harvj.com"
      callback(state)
      assert_response :not_found
      host! "library.harvj.com"
      callback(state)
      assert_redirected_to "/"
      callback(state)
      assert_response :bad_request
      assert_equal 1, @provider.calls
    end

    test "expired attempts and matched denials are terminal" do
      state = begin_login
      AletheiaOidcAttempt.update_all(expires_at: 1.second.ago)
      callback(state)
      assert_response :bad_request
      assert_empty AletheiaOidcAttempt.all

      state = begin_login
      get "/auth/callback", params: { state:, error: "access_denied" }
      assert_response :bad_request
      callback(state)
      assert_response :bad_request
      assert_empty AletheiaSession.all
    end

    test "grant failures hide links while identity remains until genuine invalidation" do
      write_registry(1, %w[muzeum continuum-engine continuum])
      sign_in
      context = AletheiaSession.sole.shell_context
      destinations(context)
      assert_equal %w[muzeum continuum-engine], response.parsed_body.fetch("destinations").pluck("id")
      assert_not_includes AletheiaSession.sole.encrypted_grant, "grant"

      provider = @provider
      provider.eligible = %w[continuum-engine]
      write_registry(2, %w[continuum-engine continuum])
      destinations(context)
      assert_equal %w[continuum-engine], response.parsed_body.fetch("destinations").pluck("id")

      @root.join("registry.json").write("{broken")
      destinations(context)
      assert_equal %w[continuum-engine], response.parsed_body.fetch("destinations").pluck("id")
      write_registry(1, %w[muzeum continuum-engine continuum])
      provider.eligible = %w[muzeum continuum-engine]
      destinations(context)
      assert_equal %w[continuum-engine], response.parsed_body.fetch("destinations").pluck("id")

      provider.evidence_outage = true
      destinations(context)
      assert_response :no_content
      provider.outage = true
      get "/"
      assert_select ".shell-session-name", text: "jim"
      destinations(context)
      assert_response :no_content

      provider.outage = provider.evidence_outage = false
      provider.active = false
      destinations(context)
      assert_response :unauthorized
      assert_empty AletheiaSession.all
      get "/"
      assert_select ".shell-session", count: 0
    end

    test "selected v4 uses only the pinned snapshot and maps verified canonical entries to OIDC" do
      manifest = "a" * 64
      @config.shell_registry = ShellRegistry.new(@root.join("registry.json").to_s, v4_manifest: manifest)
      sign_in
      context = AletheiaSession.sole.shell_context
      write_registry(1, %w[muzeum continuum-engine continuum], version: "4.0.0", manifest: "b" * 64)
      destinations(context)
      assert_equal [], response.parsed_body.fetch("destinations")

      write_registry(2, %w[muzeum continuum-engine continuum], version: "4.0.0", manifest:)
      destinations(context)
      rows = response.parsed_body.fetch("destinations")
      assert_equal %w[muzeum continuum-engine], rows.pluck("id")
      assert_equal "https://muzeum.fm/login", rows.first.fetch("entry_url")
      assert_equal "https://funding.harvj.com/", rows.last.fetch("canonical_url")
      assert_equal "https://funding.harvj.com/login", rows.last.fetch("entry_url")

      write_registry(3, %w[muzeum continuum], version: "4.1.0", manifest:)
      destinations(context)
      assert_equal %w[muzeum], response.parsed_body.fetch("destinations").pluck("id")
    end

    test "Auth is listed last for its administrators and live icons come from the verified snapshot" do
      write_registry(1, %w[muzeum continuum-engine continuum])
      sign_in
      icon = SiteArt::Asset.new("c" * 64, ".svg", "image/svg+xml", "<svg/>", nil, nil)
      art = Struct.new(:snapshot).new({ "auth.favicon" => icon })
      previous, @config.site_art = @config.site_art, art
      @provider.eligible = %w[auth muzeum]
      destinations(AletheiaSession.sole.shell_context)
      rows = response.parsed_body.fetch("destinations")
      assert_equal %w[muzeum auth], rows.pluck("id")
      refute rows.first.key?("icon")
      assert_equal ["https://auth.harvj.com/", "/favicon/#{"c" * 64}.svg"], rows.last.values_at("canonical_url", "icon")

      get rows.last.fetch("icon")
      assert_response :ok
      assert_equal ["image/svg+xml", "<svg/>"], [response.media_type, response.body]
      assert_includes response.headers["Content-Security-Policy"], "sandbox"
    ensure
      @config.site_art = previous if previous
    end

    test "session expiry, replacement context and CSRF-protected local logout" do
      sign_in
      old_context = AletheiaSession.sole.shell_context
      post "/logout"
      assert_response :unprocessable_content
      assert AletheiaSession.exists?

      AletheiaSession.update_all(expires_at: 1.second.ago)
      destinations(old_context)
      assert_response :no_content
      sign_in
      destinations(old_context)
      assert_response :unauthorized

      get "/"
      token = css_select("form[action='/logout'] input[name='authenticity_token']").sole["value"]
      @provider.outage = true
      post "/logout", params: { authenticity_token: token }, headers: { "Origin" => "https://library.harvj.com" }
      assert_response :ok
      assert_empty AletheiaSession.all
      get "/"
      assert_select ".shell-session", count: 0
    end

    test "opening a site uses only plain redirects, and reopening it while signed in uses one" do
      paths = []
      get "/login"
      paths << response.status
      get "/auth/callback", params: { code: "verified-test-code", state: authorization_state }
      paths << response.status
      assert_redirected_to "/"
      follow_redirect!
      assert_response :ok
      assert_equal [302, 302], paths
      assert_select ".shell-session-name", text: "jim"

      get "/login"
      assert_redirected_to "/"
      assert_equal 1, @provider.calls
      assert_empty AletheiaOidcAttempt.all
    end

    test "an Auth outage at sign-in leaves no usable attempt" do
      provider = @provider
      provider.define_singleton_method(:authorization_url) { |_attempt, **| raise AletheiaAuth::Unavailable }
      get "/login"
      assert_response :service_unavailable
      assert_empty AletheiaOidcAttempt.all
    end

    test "a callback is accepted only in the browser that started it" do
      state = begin_login
      other = open_session
      other.https!
      other.host! "library.harvj.com"
      other.get "/auth/callback", params: { code: "verified-test-code", state: }
      assert_equal 400, other.response.status
      callback(state)
      assert_redirected_to "/"
    end

    test "one sign-in counts on every site, including direct visits, and one logout ends it" do
      sign_in
      record = AletheiaSession.sole
      %w[network.harvj.com intelligence.harvj.com].each do |host|
        host! host
        assert_equal 3, open_directly("/")
        assert_select ".shell-session-name", text: "jim"
        cookies_written = @cookies_written.join("\n")
        refute_match(/__Host-[^\n]*domain=/i, cookies_written)
        get "/"
        assert_response :ok
      end
      assert_equal 1, @provider.calls
      assert_equal [record], AletheiaSession.all.to_a
      assert_equal 3, [record.token_digest, *AletheiaSessionHandle.pluck(:token_digest)].uniq.size
      assert_empty AletheiaSessionHandle.where.not(ticket_digest: nil)
      elsewhere = AletheiaSession.create!(host: "library.harvj.com", client_id: "aletheia",
        token_digest: "f" * 64, subject: "subject", encrypted_grant: AletheiaSession.encrypt("grant"),
        expires_at: 5.minutes.from_now)

      get "/"
      token = css_select("form[action='/logout'] input[name='authenticity_token']").sole["value"]
      post "/logout", params: { authenticity_token: token }, headers: { "Origin" => "https://auth.harvj.com" }
      assert_response :unprocessable_content
      post "/logout", params: { authenticity_token: token }, headers: { "Origin" => "https://#{request.host}" }
      assert_response :see_other
      assert_equal "grant", @provider.ended
      assert_equal [elsewhere], AletheiaSession.all.to_a
      AletheiaAuth::HOSTS.each do |host|
        host! host
        get "/"
        assert_response :ok
        assert_select ".shell-session", count: 0
      end
    end

    test "without Auth's approval, logout still ends every site and the next sign-in asks for the password" do
      @provider.logout_allowed = false
      sign_in
      host! "network.harvj.com"
      open_directly("/")
      get "/"
      token = css_select("form[action='/logout'] input[name='authenticity_token']").sole["value"]
      post "/logout", params: { authenticity_token: token }, headers: { "Origin" => "https://network.harvj.com" }
      assert_response :ok
      assert_select "a[href='https://auth.harvj.com/logout']"
      assert_empty AletheiaSession.all
      assert_equal "grant", @provider.revoked
      AletheiaAuth::HOSTS.each do |host|
        host! host
        get "/"
        assert_select ".shell-session", count: 0
      end

      host! "intelligence.harvj.com"
      assert_equal 4, open_directly("/login")
      assert_equal "login", @provider.prompt
      AletheiaSession.delete_all
      open_directly("/login")
      assert_nil @provider.prompt
    end

    test "login on another site joins the session, or continues to Auth when it has ended" do
      sign_in
      host! "network.harvj.com"
      assert_equal 3, open_directly("/login")
      assert_select ".shell-session-name", text: "jim"
      assert_equal 1, AletheiaSession.count

      AletheiaSession.update_all(expires_at: 1.second.ago)
      host! "intelligence.harvj.com"
      get "/login"
      visit_redirect
      assert response.location.start_with?("#{AletheiaAuth::ISSUER}/authorize?")

      # A person who stops at Auth's login page can still open the public page.
      get "/"
      assert_response :ok
      assert_select ".shell-session", count: 0
    end

    test "an expired session is renewed through Auth on the next visit to any site" do
      sign_in
      host! "network.harvj.com"
      open_directly("/")
      AletheiaSession.update_all(expires_at: 1.second.ago)
      assert_equal 4, open_directly("/")
      assert_equal "network.harvj.com", request.host
      assert_select ".shell-session-name", text: "jim"
      assert_equal ["library.harvj.com"], AletheiaSession.pluck(:host)

      host! "library.harvj.com"
      get "/"
      assert_response :ok
      assert_select ".shell-session-name", text: "jim"
      AletheiaSession.update_all(expires_at: 1.second.ago)
      assert_equal 3, open_directly("/") # A browser also follows Auth's own redirect.
      assert_select ".shell-session-name", text: "jim"
      assert_equal 1, AletheiaSession.count
      assert_nil @provider.revoked
    end

    test "sign-in from another site returns to that site through the only registered callback" do
      host! "intelligence.harvj.com"
      get "/login"
      assert_match(%r{\Ahttps://library\.harvj\.com/auth/share\?}, response.location)
      visit_redirect
      travel 4.minutes # The person types a password and a code at Auth.
      assert_includes response.location, "redirect_uri=#{CGI.escape("https://library.harvj.com/auth/callback")}"
      visit_redirect
      assert_match(%r{\Ahttps://intelligence\.harvj\.com/auth/join\?ticket=[0-9a-f]{64}\z}, response.location)
      2.times { visit_redirect }
      assert_response :ok
      assert_equal "intelligence.harvj.com", request.host
      assert_select ".shell-session-name", text: "jim"
      assert_equal 1, AletheiaSession.count

      %w[/auth/callback /auth/share].each do |path|
        get path
        assert_response :not_found
      end
      host! "library.harvj.com"
      get "/auth/join"
      assert_response :not_found
    end

    test "an Auth outage during sign-in from another site falls back to its public page" do
      @provider.define_singleton_method(:authorization_url) { |_attempt, **| raise AletheiaAuth::Unavailable }
      host! "network.harvj.com"
      assert_equal 3, open_directly("/login")
      assert_equal "network.harvj.com", request.host
      assert_select ".shell-session", count: 0
      assert_empty AletheiaOidcAttempt.all
    end

    test "an ended grant shows the public page and stops automatic sign-in" do
      sign_in
      @provider.active = false
      2.times do
        get "/"
        assert_response :ok
        assert_select ".shell-session", count: 0
      end
      host! "network.harvj.com"
      get "/"
      assert_response :ok
    end

    test "logout after expiry still ends the Auth session" do
      sign_in
      get "/"
      token = css_select("form[action='/logout'] input[name='authenticity_token']").sole["value"]
      AletheiaSession.update_all(expires_at: 1.hour.ago)
      post "/logout", params: { authenticity_token: token }, headers: { "Origin" => "https://library.harvj.com" }
      assert_redirected_to "/"
      assert_equal "grant", @provider.ended
      get "/"
      assert_response :ok
    end

    test "an Auth outage during renewal falls back to the public page" do
      sign_in
      AletheiaSession.update_all(expires_at: 1.second.ago)
      provider = @provider
      provider.define_singleton_method(:authorization_url) { |_attempt, **| raise AletheiaAuth::Unavailable }
      assert_equal 2, open_directly("/")
      assert_select ".shell-session", count: 0
    end

    test "records are kept for logout only as long as an Auth session can last" do
      sign_in
      AletheiaSession.update_all(expires_at: 8.days.ago)
      old = AletheiaSession.sole.id
      sign_in
      refute AletheiaSession.exists?(old)
    end

    test "a site with a leftover cookie picks up the next sign-in" do
      sign_in
      host! "network.harvj.com"
      open_directly("/")
      AletheiaSession.delete_all
      host! "library.harvj.com"
      sign_in
      host! "network.harvj.com"
      assert_equal 3, open_directly("/")
      assert_select ".shell-session-name", text: "jim"
    end

    test "a stale or forged hint leads to Auth at most once" do
      sign_in
      AletheiaSession.delete_all
      host! "network.harvj.com"
      get "/"
      visit_redirect
      assert response.location.start_with?("#{AletheiaAuth::ISSUER}/authorize?")
      get "/"
      assert_response :ok
      assert_select ".shell-session", count: 0

      get "/", headers: { "Cookie" => "aletheia_signed_in=1", "Sec-Purpose" => "prefetch" }
      assert_response :ok
    end

    test "a shared session ticket works once, in time, on its own site and in its own browser" do
      sign_in
      expired = URI(request_ticket("intelligence.harvj.com")).request_uri
      AletheiaSessionHandle.update_all(ticket_expires_at: 1.second.ago)
      location = request_ticket("network.harvj.com")
      assert_match(/\Ahttps:\/\/network\.harvj\.com\/auth\/join\?ticket=[0-9a-f]{64}\z/, location)
      path = URI(location).request_uri

      thief = open_session
      thief.https!
      thief.host! "network.harvj.com"
      thief.get path, headers: { "Cookie" => "__Host-continuum-receiver=#{"a" * 64}" }
      assert_nil thief.cookies["__Host-continuum-session"].presence
      host! "intelligence.harvj.com"
      get path
      get expired
      assert_empty AletheiaSessionHandle.where.not(token_digest: nil)

      host! "network.harvj.com"
      get path
      assert_redirected_to "/"
      digest = AletheiaSessionHandle.find_by!(host: "network.harvj.com").token_digest
      assert digest
      get path
      assert_equal [digest], AletheiaSessionHandle.where.not(token_digest: nil).pluck(:token_digest)

      host! "library.harvj.com"
      { to: "evil.example", challenge: "a" * 64 }.then { |query| get "/auth/share", params: query }
      assert_response :bad_request
      get "/auth/share", params: { to: "network.harvj.com", challenge: "short" }
      assert_response :bad_request
    end

    private

    # Integration cookies ignore ports but honor hosts and domains, as a browser does.
    def visit_redirect
      target = URI(response.location)
      if target.host == "auth.harvj.com" # A person with an Auth session goes straight back.
        query = URI.decode_www_form(target.query).to_h
        target = URI("#{query.fetch("redirect_uri")}?#{URI.encode_www_form(code: "verified-test-code", state: query.fetch("state"))}")
      end
      host! target.host
      get target.request_uri
      (@cookies_written ||= []).concat(Array(response.headers["Set-Cookie"]))
    end

    def open_directly(path)
      @cookies_written = []
      get path
      hops = 0
      while response.redirect?
        assert_operator hops += 1, :<, 8
        visit_redirect
      end
      assert_response :ok
      hops
    end

    def request_ticket(host)
      host! host
      get "/"
      visit_redirect
      response.location
    end

    def begin_login
      get "/login"
      assert_response :redirect
      cookies_written = Array(response.headers["Set-Cookie"]).join("\n")
      assert_includes cookies_written, "__Host-continuum-oidc="
      assert_includes cookies_written, "secure"
      refute_match(/__Host-[^\n]*domain=/i, cookies_written)
      assert_includes response.location, "redirect_uri=#{CGI.escape("https://#{request.host}/auth/callback")}"
      authorization_state
    end

    def authorization_state
      URI.decode_www_form(URI(response.location).query).to_h.fetch("state")
    end

    def callback(state)
      get "/auth/callback", params: { code: "verified-test-code", state: }
    end

    def sign_in
      callback(begin_login)
      assert_redirected_to "/"
      cookies_written = Array(response.headers["Set-Cookie"]).join("\n")
      assert_includes cookies_written, "__Host-continuum-session="
      assert_includes cookies_written, "secure"
      refute_match(/__Host-[^\n]*domain=/i, cookies_written)
      assert_match(/^aletheia_signed_in=1; domain=harvj\.com;/, cookies_written)
    end

    def destinations(context)
      get "/shell/destinations", headers: { "X-Continuum-Shell" => context }
    end

    def write_registry(sequence, ids, version: "1.3.0", manifest: nil)
      hosts = { "continuum" => "library.harvj.com", "muzeum" => "muzeum.fm", "continuum-engine" => "funding.harvj.com" }
      entries = ids.map do |id|
        { id:, name: id, canonical_url: "https://#{hosts.fetch(id)}/", availability: "production" }
      end
      registry = { schema_version: 1, specification_version: version, applications: entries }
      raw = registry.to_json
      @root.join("registry.json").write({ format_version: 1, sequence:, specification_version: version, manifest_sha256: manifest,
        registry_sha256: Digest::SHA256.hexdigest(raw), registry_json: raw, registry: }.to_json)
    end
  end
end
