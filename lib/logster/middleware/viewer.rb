# frozen_string_literal: true

require "json"
require "uri"

module Logster
  module Middleware
    class Viewer
      PATH_INFO = "PATH_INFO".freeze
      SCRIPT_NAME = "SCRIPT_NAME".freeze
      REQUEST_METHOD = "REQUEST_METHOD".freeze
      ASSET_NAME = /\A[a-zA-Z0-9._-]+\z/
      LEGACY_SCRIPTS = %w[vendor.js].freeze
      LOGSTER_RESPONSE = "logster.response".freeze
      STATIC_RESPONSE = "logster.static_response".freeze
      DYNAMIC_SECURITY_HEADERS = {
        "cache-control" => "no-store",
        "referrer-policy" => "no-referrer",
        "x-content-type-options" => "nosniff",
        "x-frame-options" => "DENY",
      }.freeze
      STATIC_SECURITY_HEADERS = {
        "cache-control" => "public, max-age=0, must-revalidate",
        "referrer-policy" => "no-referrer",
        "x-content-type-options" => "nosniff",
      }.freeze
      MESSAGE_ROUTE = %r{\A/message/([0-9a-f]+)\z}
      PROTECT_ROUTE = %r{\A/protect/([0-9a-f]+)\z}
      UNPROTECT_ROUTE = %r{\A/unprotect/([0-9a-f]+)\z}
      SOLVE_ROUTE = %r{\A/solve/([0-9a-f]+)\z}
      CLEAR_ROUTE = %r{\A/clear\z}
      PATTERNS_ROUTE = %r{\A/patterns/([a-zA-Z0-9_]+)\.json\z}
      RESET_COUNT_ROUTE = %r{\A/reset-count\.json\z}
      SOLVE_GROUP_ROUTE = %r{\A/solve-group\z}
      MUTATING_ROUTES = [
        [MESSAGE_ROUTE, %w[DELETE]],
        [PROTECT_ROUTE, %w[PUT]],
        [UNPROTECT_ROUTE, %w[DELETE]],
        [SOLVE_ROUTE, %w[PUT]],
        [CLEAR_ROUTE, %w[POST]],
        [PATTERNS_ROUTE, %w[POST PUT DELETE]],
        [RESET_COUNT_ROUTE, %w[PUT]],
        [SOLVE_GROUP_ROUTE, %w[POST]],
      ].freeze

      def initialize(app)
        @app = app

        @logs_path = Logster.config.subdirectory
        @path_regex = Regexp.new("^(#{@logs_path}$)|^(#{@logs_path}(/.*))$")
        (@store = Logster.store) || raise(ArgumentError.new("store"))

        @assets_path = File.expand_path("../../../../assets", __FILE__)
        @fileserver = Rack::Files.new(@assets_path)
      end

      def call(env)
        env.delete(LOGSTER_RESPONSE)
        env.delete(STATIC_RESPONSE)
        response = dispatch(env)
        return response unless env.delete(LOGSTER_RESPONSE)

        status, headers, body = response
        security_headers =
          env.delete(STATIC_RESPONSE) ? STATIC_SECURITY_HEADERS : DYNAMIC_SECURITY_HEADERS
        [status, security_headers.merge(headers), body]
      end

      def dispatch(env)
        path = env[PATH_INFO]
        script_name = env[SCRIPT_NAME]

        path = script_name + path if script_name && script_name.length > 0

        if resource = resolve_path(path)
          env[LOGSTER_RESPONSE] = true

          if (authorize_request = Logster.config.authorize_request) && !authorize_request.call(env)
            return not_allowed("Not authorized")
          end

          return not_found if parent_directory_segment?(resource)

          if allowed_methods = allowed_methods_for(resource)
            if !allowed_methods.include?(env[REQUEST_METHOD])
              return method_not_allowed(allowed_methods)
            end
            return not_allowed("CSRF validation failed") unless valid_csrf_request?(env)
          end

          if resource =~ %r{\A/(?:.*\.(?:ico|js|png|handlebars|css|woff|ttf|woff2|svg|otf|eot))\z}
            serve_file(env, resource)
          elsif resource == "/messages.json" && env[REQUEST_METHOD] == "POST"
            serve_messages(Rack::Request.new(env))
          elsif (route_match = MESSAGE_ROUTE.match(resource))
            return method_not_allowed("DELETE") if env[REQUEST_METHOD] != "DELETE"

            key = route_match[1]
            message = Logster.store.get(key)
            return 404, {}, ["Message not found"] unless message

            Logster.store.delete(message)
            [303, { "location" => "#{@logs_path}/" }, []]
          elsif (route_match = PROTECT_ROUTE.match(resource) || UNPROTECT_ROUTE.match(resource))
            off = resource.start_with?("/unprotect/")
            key = route_match[1]

            message = Logster.store.get(key)
            return 404, {}, ["Message not found"] unless message

            if off
              if Logster.store.unprotect(key)
                [303, { "location" => "#{@logs_path}/show/#{key}?protected=false" }, []]
              else
                [500, {}, ["Failed"]]
              end
            else
              if Logster.store.protect(key)
                [303, { "location" => "#{@logs_path}/show/#{key}?protected=true" }, []]
              else
                [500, {}, ["Failed"]]
              end
            end
          elsif (route_match = SOLVE_ROUTE.match(resource))
            key = route_match[1]

            message = Logster.store.get(key)
            return 404, {}, ["Message not found"] unless message

            Logster.store.solve(key)

            [303, { "location" => "#{@logs_path}" }, []]
          elsif CLEAR_ROUTE.match?(resource)
            return method_not_allowed("POST") if env[REQUEST_METHOD] != "POST"
            Logster.store.clear
            [200, {}, ["Messages cleared"]]
          elsif resource =~ %r{\A/show/([0-9a-f]+)(\.json)?\z}
            key = $1
            json = $2 == ".json"

            message = Logster.store.get(key)
            return 404, {}, ["Message not found"] unless message

            if json
              [200, { "content-type" => "application/json; charset=utf-8" }, [message.to_json]]
            else
              preload = { "/show/#{key}" => message }
              js_app(preload)
            end
          elsif resource =~ %r{\A/settings(\.json)?\z}
            json = $1 == ".json"
            if json
              ignore_count = Logster.store.get_all_ignore_count
              suppression = []

              Logster.store.ignore&.each do |pattern|
                string_pattern = Regexp === pattern ? pattern.inspect : pattern.to_s
                count = ignore_count[string_pattern] || 0
                suppression << { value: string_pattern, count: count, hard: true }
              end

              Logster::SuppressionPattern
                .find_all(raw: true)
                .each do |pattern|
                  count = ignore_count[pattern] || 0
                  suppression << { value: pattern, count: count }
                end

              grouping =
                Logster::GroupingPattern.find_all(raw: true).map { |pattern| { value: pattern } }
              [
                200,
                { "content-type" => "application/json; charset=utf-8" },
                [JSON.generate(suppression: suppression, grouping: grouping)],
              ]
            else
              js_app
            end
          elsif (route_match = PATTERNS_ROUTE.match(resource))
            unless Logster.config.enable_custom_patterns_via_ui
              return(
                not_allowed(
                  "Custom patterns via the UI is disabled. You can enable it by committing this line to your app source code:\nLogster.config.enable_custom_patterns_via_ui = true",
                )
              )
            end

            set_name = route_match[1]
            req = Rack::Request.new(env)
            return method_not_allowed(%w[POST PUT DELETE]) if req.request_method == "GET"

            update_patterns(set_name, req)
          elsif RESET_COUNT_ROUTE.match?(resource)
            req = Rack::Request.new(env)
            return method_not_allowed("PUT") if req.request_method != "PUT"
            pattern = nil
            if [true, "true"].include?(req.params["hard"])
              pattern =
                Logster.store.ignore.find do |patt|
                  str = Regexp === patt ? patt.inspect : patt.to_s
                  str == req.params["pattern"]
                end
            else
              pattern =
                Logster::SuppressionPattern
                  .find_all(raw: true)
                  .find { |patt| patt == req.params["pattern"] }
            end
            return not_found("Pattern not found") unless pattern
            pattern = Regexp === pattern ? pattern.inspect : pattern.to_s
            Logster.store.remove_ignore_count(pattern)
            [200, {}, ["OK"]]
          elsif resource == "/"
            js_app
          elsif resource =~ %r{\A/fetch-env/([0-9a-f]+)\.json\z}
            key = $1
            env = Logster.store.get_env(key)
            if env
              [200, { "content-type" => "application/json; charset=utf-8" }, [JSON.generate(env)]]
            else
              not_found
            end
          elsif SOLVE_GROUP_ROUTE.match?(resource)
            return not_allowed unless Logster.config.enable_custom_patterns_via_ui
            req = Rack::Request.new(env)
            return method_not_allowed("POST") if req.request_method != "POST"
            group =
              Logster.store.find_pattern_groups { |patt| patt.inspect == req.params["regex"] }.first
            return not_found("No such pattern group exists") if !group
            group.messages_keys.each { |k| Logster.store.solve(k) }
            [200, {}, []]
          elsif resource == "/development-preload.json" && ENV["LOGSTER_ENV"] == "development"
            [
              200,
              { "content-type" => "application/json; charset=utf-8" },
              [JSON.generate(preloaded_data)],
            ]
          else
            not_found
          end
        else
          @app.call(env)
        end
      end

      protected

      def parent_directory_segment?(resource)
        Rack::Utils.unescape_path(resource).split("/").include?("..")
      rescue ArgumentError
        true
      end

      def allowed_methods_for(resource)
        route = MUTATING_ROUTES.find { |pattern, _| pattern.match?(resource) }
        route&.last
      end

      def valid_csrf_request?(env)
        return false unless env["HTTP_X_REQUESTED_WITH"] == "XMLHttpRequest"

        fetch_site = env["HTTP_SEC_FETCH_SITE"]
        return false if fetch_site && !%w[same-origin same-site none].include?(fetch_site)
        return true if fetch_site == "same-origin"

        origin = env["HTTP_ORIGIN"]
        !origin || origin == Rack::Request.new(env).base_url
      end

      def serve_file(env, path)
        env[STATIC_RESPONSE] = true
        env[PATH_INFO] = path
        # accl redirect is going to be trouble, ensure its bypassed
        env["sendfile.type"] = ""
        @fileserver.call(env)
      end

      def serve_messages(req)
        params = req.params

        opts = { before: params["before"], after: params["after"] }

        if (filter = params["filter"])
          filter = filter.split("_").map { |s| s.to_i }
          opts[:severity] = filter
        end

        if search = params["search"]
          search = (parse_regex(search) || search) if params["regex_search"] == "true"
          opts[:search] = search
        end
        search = opts[:search]
        opts[:known_groups] = params["known_groups"] if params["known_groups"]
        opts[:with_env] = (String === search && search.size > 0) || Regexp === search

        payload = {
          messages: @store.latest(opts),
          total: @store.count,
          search: params["search"] || "",
          filter: filter || "",
        }

        json = JSON.generate(payload)
        [200, { "content-type" => "application/json" }, [json]]
      end

      def update_patterns(set_name, req)
        klass = get_class(set_name)
        return not_found("Unknown set name") unless klass

        request_method = req.request_method
        pattern = req.params["pattern"]

        record = request_method == "POST" ? klass.new(pattern) : klass.find(pattern)
        return not_found unless record

        case request_method
        when "POST"
          args = {}
          if Logster::SuppressionPattern === record &&
               [true, "true"].include?(req.params["retroactive"])
            args[:retroactive] = true
          end
          record.save(args)
        when "PUT"
          record.modify(req.params["new_pattern"])
        when "DELETE"
          record.destroy
        else
          return method_not_allowed(%w[POST PUT DELETE])
        end

        [200, { "content-type" => "application/json" }, [JSON.generate(pattern: record.to_s)]]
      rescue => err
        error_message = err.message

        unless Logster::Pattern::PatternError === err # likely a bug, give us the backtrace
          error_message += "\n\n#{err.backtrace.join("\n")}"
          return 500, {}, [error_message]
        end

        [400, {}, [error_message]]
      end

      def get_class(set_name)
        case set_name
        when "suppression"
          Logster::SuppressionPattern
        when "grouping"
          Logster::GroupingPattern
        else
          nil
        end
      end

      def not_found(message = "Not found")
        [404, {}, [message]]
      end

      def not_allowed(message = "Not allowed")
        [403, {}, [message]]
      end

      def method_not_allowed(allowed_methods)
        allowed_methods = allowed_methods.join(", ") if Array === allowed_methods
        [405, { "allow" => allowed_methods }, []]
      end

      def parse_regex(string)
        if string =~ %r{/(.+)/(.*)}
          s = $1
          flags = Regexp::IGNORECASE if $2 && $2.include?("i")
          begin
            Regexp.new(s, flags)
          rescue StandardError
            nil
          end
        end
      end

      def resolve_path(path)
        $3 || "/" if path =~ @path_regex
      end

      def css(name, csp_nonce)
        "<link rel='stylesheet' type='text/css' href='#{@logs_path}/stylesheets/#{name}' nonce='#{csp_nonce}'>"
      end

      def script(name, csp_nonce)
        "<script src='#{@logs_path}/javascript/#{name}' nonce='#{csp_nonce}'></script>"
      end

      def module_script(name, csp_nonce)
        "<script type='module' src='#{@logs_path}/javascript/#{name}' nonce='#{csp_nonce}'></script>"
      end

      def modulepreload(name, csp_nonce)
        "<link rel='modulepreload' href='#{@logs_path}/javascript/#{name}' nonce='#{csp_nonce}'>"
      end

      # Vite's own build manifest, plus the application config the build emits
      # alongside it.
      def asset_manifest
        @asset_manifest ||=
          begin
            vite = JSON.parse(read_asset("manifest.json"))
            entry = vite.values.find { |chunk| chunk.is_a?(Hash) && chunk["isEntry"] }
            raise KeyError, "the Vite build emitted no entry chunk" unless entry

            validate_asset_manifest(
              "scripts" => plain_scripts,
              "module" => asset_basename(entry.fetch("file")),
              "modulepreload" => preloaded_chunks(vite, entry),
              "stylesheets" => Array(entry["css"]).map { |href| asset_basename(href) },
              "config" => JSON.parse(read_asset("logster-config.json")),
            )
          rescue JSON::ParserError, KeyError, TypeError, Errno::ENOENT => error
            raise RuntimeError, "Logster asset manifest is invalid: #{error.message}"
          end
      end

      def read_asset(name)
        path = File.join(@assets_path, name)
        unless File.file?(path)
          raise RuntimeError,
                "Logster asset manifest is missing; rebuild the gem with ./build_client_app.sh"
        end
        File.read(path)
      end

      def asset_basename(path)
        File.basename(path.to_s)
      end

      # classicEmberSupport emits this to set EmberENV before the deferred
      # module entry runs. It is absent once the app no longer needs the shim.
      def plain_scripts
        LEGACY_SCRIPTS.select { |name| File.file?(File.join(@assets_path, "javascript", name)) }
      end

      # Every chunk the entry pulls in eagerly, once each, in discovery order.
      def preloaded_chunks(vite, chunk, names = [], seen = {})
        Array(chunk["imports"]).each do |key|
          next if seen[key]
          seen[key] = true

          imported = vite[key]
          raise KeyError, "the Vite manifest is missing chunk #{key}" unless imported

          names << asset_basename(imported.fetch("file"))
          preloaded_chunks(vite, imported, names, seen)
        end
        names
      end

      def validate_asset_manifest(manifest)
        %w[modulepreload stylesheets].each do |type|
          names = manifest.fetch(type)
          unless names.is_a?(Array) && names.all? { |name| ASSET_NAME.match?(name.to_s) }
            raise JSON::ParserError, "Invalid #{type} asset manifest"
          end
        end
        unless ASSET_NAME.match?(manifest.fetch("module").to_s)
          raise JSON::ParserError, "Invalid module asset manifest"
        end
        unless manifest["config"].is_a?(Hash)
          raise JSON::ParserError, "Invalid client application config"
        end

        manifest
      end

      def encoded_client_app_config
        config = JSON.parse(JSON.generate(asset_manifest.fetch("config")))
        config["environment"] = "production"
        config["rootURL"] = "#{@logs_path}/"
        Rack::Utils.escape_html(URI.encode_uri_component(JSON.generate(config)))
      end

      def to_json_and_escape(payload)
        Rack::Utils.escape_html(JSON.generate(payload))
      end

      def preload_backtrace_data
        gems_data = []
        Gem::Specification.find_all do |gem|
          url = gem.metadata["source_code_uri"] || gem.homepage
          gems_data << { name: gem.name, url: url } if url && url.match(%r{^https?://github.com/})
        end
        { gems_data: gems_data, directories: Logster.config.project_directories }
      end

      def preloaded_data
        preload = {
          env_expandable_keys: Logster.config.env_expandable_keys,
          patterns_enabled: Logster.config.enable_custom_patterns_via_ui,
          application_version: Logster.config.application_version,
        }
        backtrace_links_enabled = Logster.config.enable_backtrace_links
        gems_dir = Logster.config.gems_dir
        gems_dir += "/" if gems_dir[-1] != "/"
        preload.merge!(gems_dir: gems_dir, backtrace_links_enabled: backtrace_links_enabled)
        preload[:root_dir] = ::Rails.root.to_s if defined?(::Rails.root) && ::Rails.root

        preload.merge!(preload_backtrace_data) if backtrace_links_enabled
        if Logster.config.back_to_site_link_text && Logster.config.back_to_site_link_path
          preload.merge!(
            back_to_site_link_text: Logster.config.back_to_site_link_text,
            back_to_site_link_path: Logster.config.back_to_site_link_path,
          )
        end
        preload
      end

      def js_app(preload = {})
        csp_nonce = SecureRandom.hex
        preload = preloaded_data.merge(preload)
        manifest = asset_manifest
        stylesheets = manifest.fetch("stylesheets").map { |name| css(name, csp_nonce) }.join("\n")
        javascript = [
          # The plain scripts set up EmberENV, so they run before the module entry.
          *manifest.fetch("scripts").map { |name| script(name, csp_nonce) },
          *manifest.fetch("modulepreload").map { |name| modulepreload(name, csp_nonce) },
          module_script(manifest.fetch("module"), csp_nonce),
        ].join("\n")
        body = <<~HTML
          <!doctype html>
          <html>
            <head>
              <link rel="shortcut icon" href="#{@logs_path}/images/icon_64x64.png">
              <link rel="apple-touch-icon" href="#{@logs_path}/images/icon_144x144.png" />
              <title>#{Logster.config.web_title || "Logs"}</title>
              <meta name="viewport" content="width=device-width, minimum-scale=1.0, maximum-scale=1.0, user-scalable=yes">
              <meta name="color-scheme" content="dark light">
              #{stylesheets}
              <meta id="preloaded-data" data-root-path="#{@logs_path}" data-preloaded="#{to_json_and_escape(preload)}">
              <meta name="client-app/config/environment" content="#{encoded_client_app_config}" />
            </head>
            <body>
              #{javascript}
            </body>
          </html>
        HTML

        [
          200,
          {
            "content-type" => "text/html; charset=utf-8",
            "content-security-policy" =>
              "default-src 'none'; script-src 'nonce-#{csp_nonce}' 'strict-dynamic'; style-src 'self' 'nonce-#{csp_nonce}'; font-src 'self'; img-src 'self'; connect-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self';",
          },
          [body],
        ]
      end
    end
  end
end
