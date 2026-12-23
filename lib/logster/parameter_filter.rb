# frozen_string_literal: true

require "uri"

module Logster
  class ParameterFilter
    REDACTED = "[redacted]"
    MAX_STRING_SIZE = 101
    MAX_ARRAY_SIZE = 21

    SENSITIVE_NAME =
      /
        passw | passphrase | pwd | secret | token | credential | authorization |
        session | cookie | [cx]srf | jwt | bearer | saml |
        (?: api | access | private )_?key | [_-]key |
        (?<![a-z]) (?: auth | key | otp | sig | sso ) (?![a-z])
      /ix

    URL_PARAM = /(?<=[?&#])([^=&#\s]+)=([^&#\s]*)/

    # app_filters: the `filter_parameters` of a Rails app
    def initialize(app_filters = nil)
      if app_filters && !app_filters.empty?
        @app_filter = ActiveSupport::ParameterFilter.new(app_filters, mask: REDACTED)
      end
    end

    def filter_params(params)
      params = filter_value(params)
      @app_filter ? @app_filter.filter(params) : params
    end

    def filter_url(url)
      url.scrub.gsub(URL_PARAM) { "#{$1}=#{filter_url_param($1, $2)}" }
    end

    private

    def filter_value(value)
      case value
      when nil
        nil
      when Hash
        value.to_h do |k, v|
          name = k.to_s.scrub
          [name, sensitive?(name) ? REDACTED : filter_value(v)]
        end
      when Array
        value.first(MAX_ARRAY_SIZE).map { |v| filter_value(v) }
      else
        filter_url(value.to_s[0, MAX_STRING_SIZE])
      end
    end

    def filter_url_param(name, value)
      name = unescape(name)

      return REDACTED if sensitive?(name)
      @app_filter ? @app_filter.filter_param(name, value) : value
    end

    def sensitive?(name)
      SENSITIVE_NAME.match?(name)
    end

    def unescape(name)
      URI.decode_uri_component(name).scrub
    rescue ArgumentError
      name
    end
  end
end
