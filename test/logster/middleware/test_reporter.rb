# frozen_string_literal: true

require_relative "../../test_helper"
require "rack"
require "logster/redis_store"
require "logster/middleware/reporter"

class TestReporter < Minitest::Test
  def setup
    Logster.store = Logster::RedisStore.new
    Logster.store.clear_all
    Logster.config.enable_js_error_reporting = true
    Logster.config.rate_limit_error_reporting = true
  end

  def report_env(path, extra = {})
    Rack::MockRequest.env_for(
      path,
      {
        :method => "POST",
        "HTTP_X_REQUESTED_WITH" => "XMLHttpRequest",
        "HTTP_SEC_FETCH_SITE" => "same-origin",
      }.merge(extra),
    )
  end

  def test_logs_errors
    reporter = Logster::Middleware::Reporter.new(nil)
    env = report_env("/logs/report_js_error?message=hello")
    status, headers = reporter.call(env)

    assert_equal(200, status)
    assert_equal("no-store", headers["cache-control"])
    assert_equal("nosniff", headers["x-content-type-options"])
    assert_equal(1, Logster.store.count)
  end

  def test_redacts_secrets_in_reported_urls
    reporter = Logster::Middleware::Reporter.new(nil)
    page = Rack::Utils.escape("https://example.com/reset?token=hunter2&page=1")
    env = report_env("/logs/report_js_error?message=hello&url=#{page}&window_location=#{page}")
    reporter.call(env)

    message = Logster.store.latest[-1]

    assert_includes(message.message, "https://example.com/reset?token=[redacted]&page=1")
    refute_includes(message.to_json, "hunter2")
  end

  def test_logs_severity_of_errors
    Logster.config.rate_limit_error_reporting = false

    reporter = Logster::Middleware::Reporter.new(nil)
    env = report_env("/logs/report_js_error?message=hello")
    reporter.call(env)

    assert_equal(Logger::Severity::WARN, Logster.store.latest[-1].severity)

    reporter = Logster::Middleware::Reporter.new(nil)
    env = report_env("/logs/report_js_error?message=hello&severity=invalid")
    reporter.call(env)

    assert_equal(Logger::Severity::WARN, Logster.store.latest[-1].severity)

    reporter = Logster::Middleware::Reporter.new(nil)
    env = report_env("/logs/report_js_error?message=hello&severity=error")
    reporter.call(env)

    assert_equal(Logger::Severity::ERROR, Logster.store.latest[-1].severity)
  end

  def test_respects_ban_on_errors
    Logster.config.enable_js_error_reporting = false

    reporter = Logster::Middleware::Reporter.new(nil)
    env = report_env("/logs/report_js_error?message=hello")
    status, = reporter.call(env)

    assert_equal(403, status)
    assert_equal(0, Logster.store.count)
  end

  def test_rate_limiting
    reporter = Logster::Middleware::Reporter.new(nil)
    env = report_env("/logs/report_js_error?message=hello")
    status, = reporter.call(env)

    assert_equal(200, status)
    assert_equal(1, Logster.store.count)

    reporter = Logster::Middleware::Reporter.new(nil)
    env = report_env("/logs/report_js_error?message=hello2")
    status, = reporter.call(env)

    assert_equal(429, status)
    assert_equal(1, Logster.store.count)

    reporter = Logster::Middleware::Reporter.new(nil)
    env = report_env("/logs/report_js_error?message=hello2", "REMOTE_ADDR" => "100.1.1.2")
    status, = reporter.call(env)

    assert_equal(200, status)
    assert_equal(2, Logster.store.count)
  end

  def test_requires_post
    reporter = Logster::Middleware::Reporter.new(nil)
    env = Rack::MockRequest.env_for("/logs/report_js_error?message=hello")

    status, headers = reporter.call(env)

    assert_equal(405, status)
    assert_equal("POST", headers["allow"])
    assert_equal(0, Logster.store.count)
  end

  def test_rejects_requests_without_csrf_signals
    reporter = Logster::Middleware::Reporter.new(nil)
    env = Rack::MockRequest.env_for("/logs/report_js_error?message=hello", method: "POST")

    status, = reporter.call(env)

    assert_equal(403, status)
    assert_equal(0, Logster.store.count)
  end

  def test_accepts_same_origin_beacon_requests
    reporter = Logster::Middleware::Reporter.new(nil)
    env =
      Rack::MockRequest.env_for(
        "/logs/report_js_error?message=hello",
        :method => "POST",
        "HTTP_HOST" => "10.0.0.5:3000",
        "HTTP_ORIGIN" => "https://logs.example.com",
        "HTTP_SEC_FETCH_SITE" => "same-origin",
      )

    status, = reporter.call(env)

    assert_equal(200, status)
    assert_equal(1, Logster.store.count)
  end

  def test_rejects_cross_site_beacon_requests
    reporter = Logster::Middleware::Reporter.new(nil)
    env =
      Rack::MockRequest.env_for(
        "/logs/report_js_error?message=hello",
        :method => "POST",
        "HTTP_ORIGIN" => "https://attacker.example.com",
        "HTTP_SEC_FETCH_SITE" => "cross-site",
      )

    status, = reporter.call(env)

    assert_equal(403, status)
    assert_equal(0, Logster.store.count)
  end

  def test_ajax_requests_without_fetch_metadata_reject_mismatched_origins
    reporter = Logster::Middleware::Reporter.new(nil)
    env =
      Rack::MockRequest.env_for(
        "/logs/report_js_error?message=hello",
        :method => "POST",
        "HTTP_X_REQUESTED_WITH" => "XMLHttpRequest",
        "HTTP_ORIGIN" => "https://attacker.example.com",
      )

    status, = reporter.call(env)

    assert_equal(403, status)
    assert_equal(0, Logster.store.count)
  end
end
