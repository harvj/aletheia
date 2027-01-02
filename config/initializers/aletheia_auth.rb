Rails.application.config.to_prepare do
  config = Rails.application.config.x
  registrations = AletheiaAuth.registrations(ENV.fetch("CONTINUUM_AUTH_REGISTRATIONS", "{}"))
  config.auth_registration = registrations[AletheiaAuth::SIGN_IN_HOST]
  # Until its entry is removed, Intelligence content keeps using the client that owns it in Auth.
  content_registration = registrations["intelligence.harvj.com"] || config.auth_registration
  config.intelligence_content = if content_registration
    IntelligenceContent.new(registration: content_registration, logger: Rails.logger)
  end
  config.auth_provider = ->(registration) { AletheiaAuth.new(registration) }
  config.shell_registry = ShellRegistry.new(ENV["CONTINUUM_SHELL_REGISTRY"], v4_manifest: ENV["CONTINUUM_SHELL_V4_MANIFEST"])
end
