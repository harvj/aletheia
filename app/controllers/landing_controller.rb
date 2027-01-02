class LandingController < ActionController::Base
  include AletheiaSessionAccess
  SECTIONS = %w[network library intelligence].freeze
  ARTWORK = %w[background favicon favicon_png].freeze
  APPEARANCE_MODES = %w[light dark].freeze
  INTELLIGENCE_ICON_SIZES = [16, 32, 48].freeze
  INTELLIGENCE_ARTWORK_IDS = (%w[background background_dark] +
    APPEARANCE_MODES.product(INTELLIGENCE_ICON_SIZES).map { |mode, size| "favicon_#{mode}_png_#{size}" })
    .map { |kind| "continuum.intelligence_#{kind}" }.freeze
  ARTWORK_KEYS = (SECTIONS.product(ARTWORK).map { |section, kind| "#{section}_#{kind}" } +
    APPEARANCE_MODES.map { |mode| "network_background_#{mode}" }).freeze
  ARTWORK_NAMESPACES = %w[aletheia continuum].freeze
  ARTWORK_IDS = ARTWORK_NAMESPACES.product(ARTWORK_KEYS).map { |namespace, key| "#{namespace}.#{key}" }.freeze
  NEUTRAL_FAVICON = '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"/>'.freeze
  NEUTRAL_FAVICON_PATH = "/favicon/neutral.svg"

  def show
    holder = session_holder if deliberate_navigation?
    if holder
      response.headers["Cache-Control"] = "no-store"
      return holder == request.host ? redirect_to("/login?resume=1") : request_shared_session(holder)
    end

    @section = section
    @managed_content = Rails.application.config.x.intelligence_content&.current if @section == "intelligence"
    @page_title = @managed_content&.title || @section.capitalize
    config = Rails.application.config.x
    @release_label = config.release_identity&.label || "v#{config.version}"
    @footer_credit = config.shell_registry&.v4_selected? ? "harvj" : "Jim Harvey"
    @auth_session = resolve_session
    @auth_registration = session_registration(@auth_session) if @auth_session
    snapshot = artwork.snapshot
    @background = artwork_asset(snapshot, "background")
    variants = background_variants(snapshot)
    @backgrounds = variants if variants.size == APPEARANCE_MODES.size
    if @section == "intelligence" && @backgrounds
      @background = variants.fetch("light")
    end
    @background ||= variants.values.first unless @backgrounds
    @appearance_favicons = shared_favicons
    @favicons = favicons(snapshot)
    response.headers["Cache-Control"] = "no-store"
  end

  def background
    snapshot = artwork.snapshot
    candidates = [artwork_asset(snapshot, "background"), *background_variants(snapshot).values]
    asset = candidates.compact.find { |candidate| candidate.digest == params[:digest] }
    return head :not_found unless asset

    serve_image(asset.bytes, asset.media_type)
  end

  def favicon_discovery
    icons = favicons(artwork.snapshot)
    icon = shared_favicons&.dig("light", 48) || icons.find { |candidate| candidate.media_type == "image/png" } || icons.first
    response.headers["Cache-Control"] = "no-store"
    redirect_to icon ? favicon_path(icon) : NEUTRAL_FAVICON_PATH
  end

  def favicon
    snapshot = artwork.snapshot
    icons = favicons(snapshot) + snapshot.values_at(*ShellRegistry::ICONS.values).compact
    icons += shared_favicons.values.flat_map(&:values) if shared_favicons
    asset = icons.find do |icon|
      icon.digest == params[:digest] && icon.extension == ".#{params[:extension]}"
    end
    return head :not_found unless asset

    serve_image(asset.bytes, asset.media_type)
  end

  def neutral_favicon
    serve_image(NEUTRAL_FAVICON, "image/svg+xml")
  end

  helper_method :favicon_path

  def ready
    ActiveRecord::Base.connection_pool.with_connection { |connection| connection.select_value("SELECT 1") }
    head :ok
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::StatementInvalid
    head :service_unavailable
  end

  private

  def section
    request.host.split(".").first
  end

  def artwork_asset(snapshot, kind)
    ARTWORK_NAMESPACES.each do |namespace|
      asset = snapshot["#{namespace}.#{section}_#{kind}"]
      return asset if asset
    end
    nil
  end

  def background_variants(snapshot)
    case section
    when "network"
      APPEARANCE_MODES.index_with { |mode| artwork_asset(snapshot, "background_#{mode}") }.compact
    when "intelligence"
      { "light" => intelligence_asset("background"), "dark" => intelligence_asset("background_dark") }.compact
    else
      {}
    end
  end

  def intelligence_asset(kind)
    @intelligence_artwork ||= Rails.application.config.x.intelligence_site_art.snapshot
    @intelligence_artwork["continuum.intelligence_#{kind}"]
  end

  # Every Aletheia host uses the pinned Intelligence icons. An incomplete set
  # falls back to the host's own Site Art icon.
  def shared_favicons
    icons = APPEARANCE_MODES.index_with do |mode|
      INTELLIGENCE_ICON_SIZES.index_with { |size| intelligence_asset("favicon_#{mode}_png_#{size}") }.compact
    end
    icons if icons.values.all? { |sizes| sizes.size == INTELLIGENCE_ICON_SIZES.size }
  end

  def favicons(snapshot)
    primary = artwork_asset(snapshot, "favicon")
    png = artwork_asset(snapshot, "favicon_png")
    return [primary] if primary&.media_type == "image/png"

    [png, primary].compact
  end

  def favicon_path(icon)
    "/favicon/#{icon.digest}#{icon.extension}"
  end

  def serve_image(bytes, media_type)
    response.headers["Content-Security-Policy"] = "default-src 'none'; sandbox"
    response.headers["X-Content-Type-Options"] = "nosniff"
    expires_in 1.year, public: true, immutable: true
    send_data bytes, type: media_type, disposition: "inline"
  end

  def artwork
    Rails.application.config.x.site_art
  end
end
