Rails.application.config.to_prepare do
  config = Rails.application.config
  identifiers = LandingController::ARTWORK_IDS + ShellRegistry::ICONS.values
  config.x.site_art = SiteArt.new(config.x.site_art_root, identifiers:)
end
