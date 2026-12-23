# frozen_string_literal: true

require "digest/sha1"
require "securerandom"
require "logster/parameter_filter"

module Logster
  class Message
    LOGSTER_ENV = "_logster_env".freeze
    ALLOWED_ENV = %w[
      HTTP_HOST
      REQUEST_URI
      REQUEST_METHOD
      HTTP_USER_AGENT
      HTTP_ACCEPT
      HTTP_REFERER
      HTTP_X_FORWARDED_FOR
      HTTP_X_REAL_IP
      hostname
      process_id
      application_version
      time
    ]
    URL_ENV = %w[REQUEST_URI HTTP_REFERER]

    attr_accessor :timestamp,
                  :severity,
                  :progname,
                  :key,
                  :count,
                  :protected,
                  :first_timestamp,
                  :env_buffer,
                  :exceptions
    attr_reader :message, :env, :backtrace

    def initialize(severity, progname, message, timestamp = nil, key = nil, count: 1)
      @timestamp = timestamp || get_timestamp
      @severity = severity
      @progname = self.class.scrub_params(progname)
      @message = self.class.scrub_params(message)
      @key = key || SecureRandom.hex
      @backtrace = nil
      @count = count || 1
      @protected = false
      @first_timestamp = nil
      @env_buffer = []
      @exceptions = nil
    end

    def to_h(exclude_env: false)
      h = {
        message: @message,
        progname: @progname,
        severity: @severity,
        timestamp: @timestamp,
        key: @key,
        backtrace: @backtrace,
        count: @count,
        protected: @protected,
      }

      h[:first_timestamp] = @first_timestamp if @first_timestamp
      h[:exceptions] = @exceptions if @exceptions
      h[:env] = @env unless exclude_env

      h
    end

    def to_json(opts = nil)
      exclude_env = Hash === opts && opts.delete(:exclude_env)
      JSON.generate(to_h(exclude_env: exclude_env), opts)
    end

    def self.from_json(json)
      parsed = ::JSON.parse(json)
      msg =
        new(
          parsed["severity"],
          parsed["progname"],
          parsed["message"],
          parsed["timestamp"],
          parsed["key"],
        )
      msg.backtrace = parsed["backtrace"]
      msg.env = parsed["env"]
      msg.count = parsed["count"]
      msg.protected = parsed["protected"]
      msg.first_timestamp = parsed["first_timestamp"]
      msg.exceptions = parsed["exceptions"]
      msg
    end

    def backtrace=(backtrace)
      @backtrace = self.class.scrub_params(backtrace)
    end

    def env=(env)
      @env = self.class.scrub_params(env)
    end

    def self.hostname
      @hostname ||=
        begin
          command = Logster.config.use_full_hostname ? `hostname -f` : `hostname`
          command.strip!
          command
        rescue StandardError
          "<unknown>"
        end
    end

    def populate_from_env(env)
      env ||= {}
      if Array === env
        env =
          env.map do |single_env|
            single_env = self.class.default_env.merge(single_env)
            if !single_env.key?("time") && !single_env.key?(:time)
              single_env["time"] = @timestamp || get_timestamp
            end
            single_env
          end
      else
        env = self.class.default_env.merge(env)
        env["time"] = @timestamp || get_timestamp if !env.key?("time") && !env.key?(:time)
      end
      self.env = Message.populate_from_env(env)
    end

    def self.default_env
      env = { "hostname" => hostname, "process_id" => Process.pid }
      env[
        "application_version"
      ] = Logster.config.application_version if Logster.config.application_version
      env
    end

    # in its own method so it can be overridden
    def grouping_hash
      { message: message, severity: self.severity, backtrace: self.backtrace }
    end

    # todo - memoize?
    def grouping_key
      Digest::SHA1.hexdigest JSON.generate grouping_hash
    end

    # todo - memoize?
    def solved_keys
      if Array === env
        versions = env.map { |single_env| single_env["application_version"] }
      else
        versions = [env["application_version"]]
      end
      versions.compact!

      if backtrace && backtrace.length > 0
        versions.map { |version| Digest::SHA1.hexdigest "#{version} #{backtrace}" }
      end
    end

    def merge_similar_message(other)
      self.first_timestamp ||= self.timestamp
      self.timestamp = [self.timestamp, other.timestamp].max
      self.count += other.count || 1

      if Hash === other.env && !other.env.key?("time") && !other.env.key?(:time)
        other.env["time"] = other.timestamp
      end

      if Array === other.env
        env_buffer.unshift(*other.env)
      else
        env_buffer.unshift(other.env)
      end
      true
    end

    def has_env_buffer?
      env_buffer.size > 0
    end

    def self.populate_from_env(env)
      if Array === env
        env.map { |single_env| self.populate_env_helper(single_env) }
      else
        self.populate_env_helper(env)
      end
    end

    def self.populate_env_helper(env)
      return env[LOGSTER_ENV] if env[LOGSTER_ENV]
      return env if !rack_request?(env)

      filter = ParameterFilter.new(env["action_dispatch.parameter_filter"])
      scrubbed = default_env
      params = request_params(env)
      scrubbed["params"] = filter.filter_params(params) if params.length > 0
      ALLOWED_ENV.each { |k| scrubbed[k] = env[k] if env[k] }
      URL_ENV.each { |k| scrubbed[k] = filter.filter_url(scrubbed[k]) if scrubbed[k] }

      env[LOGSTER_ENV] = scrubbed
    end

    # "rack.input" alone is not enough, it is optional since Rack 3.1
    def self.rack_request?(env)
      env.include?("rack.url_scheme") || env.include?("rack.input")
    end

    # `env` is a copy. The app does not see the params that Rack parses here, so
    # it must still be able to read the body.
    def self.request_params(env)
      request = Rack::Request.new(env)
      return request.params if !unread_form?(request)

      input = env["rack.input"]
      return request.GET if !input.respond_to?(:rewind)
      return request.GET if input.respond_to?(:pos) && input.pos != 0

      begin
        request.params
      ensure
        input.rewind
      end
    rescue StandardError
      {}
    end

    def self.unread_form?(request)
      request.env["rack.input"] && !request.env["rack.request.form_hash"] &&
        !request.env["rack.request.form_error"] && (request.form_data? || request.parseable_data?)
    end

    private_class_method :rack_request?, :request_params, :unread_form?

    def <=>(other)
      time = self.timestamp <=> other.timestamp
      return time if time && time != 0

      self.key <=> other.key
    end

    def =~(pattern)
      case pattern
      when Hash
        IgnorePattern.new(nil, pattern).matches? self
      when String
        IgnorePattern.new(pattern, nil).matches? self
      when Regexp
        IgnorePattern.new(pattern, nil).matches? self
      when IgnorePattern
        pattern.matches? self
      else
        nil
      end
    end

    def self.scrub_params(params)
      if Array === params
        params.map { |p| scrub_params(p) }
      elsif Hash === params
        params.to_h { |k, v| [scrub_params(k), scrub_params(v)] }
      elsif String === params
        params = to_utf8(params) if params.encoding != Encoding::UTF_8 && !params.ascii_only?
        params.valid_encoding? ? params : params.scrub
      else
        params
      end
    end

    def self.to_utf8(text)
      # binary strings always have a valid encoding, but JSON can't represent them
      return text.dup.force_encoding(Encoding::UTF_8) if text.encoding == Encoding::BINARY

      text.encode(Encoding::UTF_8)
    rescue Encoding::ConverterNotFoundError
      text.dup.force_encoding(Encoding::UTF_8)
    rescue EncodingError
      text.scrub.encode(Encoding::UTF_8, invalid: :replace, undef: :replace)
    end

    private_class_method :to_utf8

    def drop_redundant_envs(limit)
      env.slice!(limit..-1) if Array === env
    end

    def apply_env_size_limit(size_limit)
      if Array === env
        env.each { |e| truncate_env(e, size_limit) }
      elsif Hash === env
        truncate_env(env, size_limit)
      end
    end

    def apply_message_size_limit(limit, gems_dir: nil)
      size = self.to_json(exclude_env: true).bytesize
      if size > limit && @backtrace
        @backtrace.gsub!(gems_dir, "") if gems_dir
        @backtrace.strip!
        size = self.to_json(exclude_env: true).bytesize
        backtrace_limit = limit - (size - @backtrace.bytesize)
        return if backtrace_limit <= 0 || size <= limit
        truncate_backtrace(backtrace_limit)
      end
    end

    def truncate_backtrace(bytes_limit)
      @backtrace = @backtrace.byteslice(0...bytes_limit)
      @backtrace.slice!(-1) while !@backtrace[-1].valid_encoding? && @backtrace.size > 1
    end

    protected

    def truncate_env(env, limit)
      return if JSON.generate(env).bytesize <= limit

      params = env["params"]
      keep_smallest_values(env, limit, required_key: [:time, "time"].find { |k| env.key?(k) })
      return if !(Hash === params) || env.key?("params")

      env["params"] = {}
      available = limit - JSON.generate(env).bytesize + "{}".bytesize
      env["params"] = keep_smallest_values(params.dup, available)
      env.delete("params") if env["params"].empty?
    end

    def keep_smallest_values(hash, limit, required_key: nil)
      braces = "{}".bytesize
      comma = ",".bytesize
      sizes = hash.to_h { |k, v| [k, JSON.generate(k => v).bytesize - braces] }
      kept_keys = [required_key].compact
      sum = braces + kept_keys.sum { |k| sizes[k] }

      (hash.keys - kept_keys)
        .sort_by { |k| sizes[k] }
        .each do |k|
          extra = kept_keys.empty? ? 0 : comma
          break if sum + sizes[k] + extra > limit
          kept_keys << k
          sum += sizes[k] + extra
        end

      hash.keep_if { |k| kept_keys.include?(k) }
    end

    def get_timestamp
      (Time.now.to_f * 1000).to_i
    end
  end
end
