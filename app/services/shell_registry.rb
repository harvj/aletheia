require "uri"

# The Infrastructure verifier owns signatures, publication ordering and atomic
# installation. The application consumes its protected local snapshot.
class ShellRegistry
  MAX_BYTES = 1024 * 1024
  EXCLUDED = %w[auth infrastructure site-art staging].freeze

  V4_VERSIONS = %w[4.0.0 4.1.0].freeze
  V4_ENTRY_ROOTS = {
    "muzeum" => "https://muzeum.fm/",
    "remote-gaming" => "https://gaming.harvj.com/",
    "remote-gaming-development" => "https://dev-gaming.harvj.com/",
    "continuum-engine" => "https://funding.harvj.com/"
  }.freeze

  # Auth is not in the signed catalogue, so its entry is fixed here and links to the issuer.
  AUTH_ID = "auth"
  AUTH_ENTRY = { "id" => AUTH_ID, "name" => "Auth", "canonical_url" => "#{AletheiaAuth::ISSUER}/" }.freeze

  # Site Art records for the application menu. A missing record keeps the bundled icon.
  ICONS = {
    "muzeum" => "muzeum.favicon",
    "remote-gaming" => "remote-gaming.favicon",
    "remote-gaming-development" => "remote-gaming.favicon_staging",
    "continuum-engine" => "continuum-engine.favicon",
    AUTH_ID => "auth.favicon"
  }.freeze

  def initialize(path, v4_manifest: nil)
    @path = path
    @v4_manifest = v4_manifest
    @mutex = Mutex.new
    @entries = [].freeze
    @sequence = 0
  end

  def v4_selected?
    @v4_manifest.is_a?(String) && @v4_manifest.match?(/\A[a-f0-9]{64}\z/)
  end

  def destinations(ids)
    @mutex.synchronize do
      refresh
      entries = @entries.select { |entry| entry["id"] != "continuum" && ids.include?(entry["id"]) }
      ids.include?(AUTH_ID) ? entries + [AUTH_ENTRY] : entries
    end
  end

  private

  def refresh
    return if @path.blank?

    data = JSON.parse(File.binread(@path, MAX_BYTES + 1), allow_duplicate_key: false)
    return unless data.is_a?(Hash) && data["format_version"].eql?(1) &&
      data["sequence"].is_a?(Integer) && data["sequence"] > @sequence &&
      supported_publication?(data)

    raw = data["registry_json"]
    return unless raw.is_a?(String) && raw.bytesize <= MAX_BYTES && Digest::SHA256.hexdigest(raw) == data["registry_sha256"]

    registry = JSON.parse(raw, allow_duplicate_key: false)
    return unless registry == data["registry"] && registry.is_a?(Hash) &&
      registry["schema_version"].eql?(1) && registry["specification_version"] == data["specification_version"]

    entries = registry["applications"]
    return unless entries.is_a?(Array) && entries.size <= 64 && entries.all? { |entry| valid_entry?(entry) } &&
      entries.pluck("id").uniq.size == entries.size && entries.pluck("canonical_url").uniq.size == entries.size

    @entries = entries.filter_map do |entry|
      next unless entry["availability"] == "production"

      destination = entry.slice("id", "name", "canonical_url")
      root = destination.fetch("canonical_url")
      if V4_VERSIONS.include?(data["specification_version"]) && V4_ENTRY_ROOTS[destination.fetch("id")] == root
        destination["entry_url"] = root + "login"
      end
      destination.transform_values(&:freeze).freeze
    end.freeze
    @sequence = data["sequence"]
  rescue SystemCallError, JSON::ParserError, URI::Error, IOError, ArgumentError
    # Retain the most recent valid snapshot when the publisher is unavailable.
  end

  def supported_publication?(data)
    version = data["specification_version"]
    return false unless version.is_a?(String)
    return version.match?(/\A1\.\d+\.\d+\z/) if @v4_manifest.nil?

    V4_VERSIONS.include?(version) && v4_selected? &&
      data["manifest_sha256"] == @v4_manifest
  end

  def valid_entry?(entry)
    return false unless entry.is_a?(Hash) && entry["availability"].in?(%w[production withdrawn])

    id, name, url = entry.values_at("id", "name", "canonical_url")
    return false unless id.is_a?(String) && AletheiaAuth::DESTINATION.match?(id) && !EXCLUDED.include?(id) &&
      name.is_a?(String) && name.present? && name.bytesize <= 128 && url.is_a?(String)

    uri = URI.parse(url)
    uri.scheme == "https" && uri.port == 443 && uri.host.present? && uri.path == "/" &&
      uri.userinfo.nil? && uri.query.nil? && uri.fragment.nil? &&
      !uri.host.match?(/\A(?:auth|art|infrastructure)\.harvj\.com\z|(?:\A|[.-])staging(?:[.-]|\z)/)
  end
end
