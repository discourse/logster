# frozen_string_literal: true

require "uri"

module Logster
  class ParameterFilter
    REDACTED = "[redacted]"
    MAX_STRING_SIZE = 101
    MAX_ARRAY_SIZE = 21
    MAX_DEPTH = 32

    SENSITIVE_NAME =
      /
        passw | passphrase | passcode | pwd | secret | token | credential |
        authorization | session | cookie | [cx]srf | jwt | bearer | saml |
        signature | hmac | verifier | cvv | cvc | cards?[\[\]\d_-]*number |
        (?: api | access | private )_?key | [_-]key |
        (?<![a-z]) (?: auth | key | otp | pass | pin | sig | ssn | sso ) (?![a-z])
      /ix

    URL_PARAM = /(?<=[?&#])([^=&#\s]+)=([^&#\s]*)/

    # app_filters: the `filter_parameters` of a Rails app
    def initialize(app_filters = nil)
      if app_filters && !app_filters.empty?
        @app_filter = ActiveSupport::ParameterFilter.new(app_filters, mask: REDACTED)
      end
    end

    def filter_params(params)
      apply_app_filter(filter_value(params))
    end

    def filter_url(url)
      Message.scrub_params(url.to_s).gsub(URL_PARAM) { "#{$1}=#{filter_url_param($1, $2)}" }
    end

    private

    # path: the names of the enclosing params, as in "user[address]"
    def filter_value(value, path = nil)
      case value
      when nil
        nil
      when Hash
        value.to_h do |k, v|
          name = Message.scrub_params(k.to_s)
          full_name = path ? "#{path}[#{name}]" : name
          [name, sensitive?(full_name) ? REDACTED : filter_value(v, full_name)]
        end
      when Array
        value.first(MAX_ARRAY_SIZE).map { |v| filter_value(v, path) }
      else
        filter_url(value.to_s[0, MAX_STRING_SIZE])
      end
    end

    def filter_url_param(name, value)
      name = unescape(name)

      return REDACTED if sensitive?(name)
      return value if !@app_filter

      # "user[pin]=1" becomes { "user" => { "pin" => "1" } }, which is what the
      # filters of the app expect
      keys = name.scan(/[^\[\]]+/).first(MAX_DEPTH)
      keys = [name] if keys.empty?
      params = keys.reverse.reduce(value) { |nested, key| { key => nested } }
      keys.reduce(apply_app_filter(params)) { |v, key| Hash === v ? v[key] : v }
    end

    def apply_app_filter(params)
      @app_filter ? @app_filter.filter(params) : params
    rescue StandardError
      # the filter did not get to every value, so any of them can be sensitive
      params.transform_values { REDACTED }
    end

    def sensitive?(name)
      # "signingKey" is matched like "signing_key"
      SENSITIVE_NAME.match?(name.gsub(/(?<=[a-z\d])(?=[A-Z])/, "_"))
    end

    def unescape(name)
      URI.decode_uri_component(name).scrub
    rescue ArgumentError
      name
    end
  end
end
