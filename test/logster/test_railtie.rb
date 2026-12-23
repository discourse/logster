# frozen_string_literal: true

ENV["RAILS_ENV"] = "test"

require "redis"
require_relative "../dummy/config/environment"

require_relative "../test_helper"

Rails.application.routes.append do
  get "/warn", to: ->(_env) { [200, {}, [Rails.logger.warn("from a request").to_s]] }
  put "/form",
      to: ->(env) do
        Rails.logger.warn("before the app reads the params")
        [200, {}, [ActionDispatch::Request.new(env).params["a"].to_s]]
      end
  get "/boom",
      to: ->(_env) do
        raise "connection lost"
      rescue StandardError
        raise ArgumentError, "could not publish"
      end
end

class TestRailtie < Minitest::Test
  def test_sets_logger
    refute_nil Logster.logger

    if Rails.version >= "7.1"
      assert_includes Rails.logger.broadcasts, Logster.logger
    else
      assert_equal Rails.logger, Logster.logger
    end
  end

  def test_logs_include_the_request_when_js_error_reporting_is_disabled
    Logster.store.clear_all
    Rack::MockRequest.new(Rails.application).get("/warn", "HTTP_USER_AGENT" => "Firefox")

    message = Logster.store.latest.find { |m| m.message == "from a request" }
    assert_equal "Firefox", message.env["HTTP_USER_AGENT"]
  end

  def test_logging_leaves_the_params_of_the_request_to_the_app
    response = Rack::MockRequest.new(Rails.application).put("/form", params: { a: "1" })

    assert_equal "1", response.body
  end

  def test_unhandled_exceptions_are_stored_with_their_causes
    Logster.store.clear_all
    Rack::MockRequest.new(Rails.application).get("/boom")

    message = Logster.store.latest.find { |m| m.progname == "web-exception" }
    assert_equal %w[ArgumentError RuntimeError], message.exceptions.map { |e| e["class"] }
    assert_equal "connection lost", message.exceptions.last["message"]
    assert_nil message.exceptions.first["backtrace"]
  end

  def test_times_in_the_environment_are_stored_as_iso8601
    Logster.store.clear_all
    Logster.logger.add_with_opts(Logger::WARN, "a job", nil, env: { "at" => Time.utc(2026, 1, 2) })

    message = Logster.store.latest.find { |m| m.message == "a job" }
    assert_equal "2026-01-02T00:00:00.000Z", message.env["at"]
  end

  def test_viewer_knows_the_root_of_the_app
    ENV["LOGSTER_ENV"] = "development"

    _, _, body =
      Logster::Middleware::Viewer.new(nil).call(
        Rack::MockRequest.env_for("/logs/development-preload.json"),
      )

    assert_equal Rails.root.to_s, JSON.parse(body.first)["root_dir"]
  ensure
    ENV.delete("LOGSTER_ENV")
  end

  def test_js_errors_are_refused_when_js_error_reporting_is_disabled
    Logster.store.clear_all

    response =
      Rack::MockRequest.new(Rails.application).post(
        "/logs/report_js_error?message=hello",
        "HTTP_X_REQUESTED_WITH" => "XMLHttpRequest",
      )

    assert_equal 403, response.status
    refute_includes Logster.store.latest.map(&:progname), "javascript"
  end
end
