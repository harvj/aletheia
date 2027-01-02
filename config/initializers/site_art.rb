Rails.application.config.to_prepare do
  config = Rails.application.config
  identifiers = LandingController::ARTWORK_IDS + ShellRegistry::ICONS.values
  config.x.intelligence_site_art = SiteArt.new(Rails.root.join("artwork/intelligence"),
    identifiers: LandingController::INTELLIGENCE_ARTWORK_IDS)
  config.x.site_art = SiteArt.new(config.x.site_art_root, identifiers:)
end
