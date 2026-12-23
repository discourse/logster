# frozen_string_literal: true

ENV["RAILS_ENV"] = "test"

require "redis"
require_relative "../dummy/config/environment"

require_relative "../test_helper"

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
    Rails.application.routes.append do
      get "/warn", to: ->(_env) { [200, {}, [Rails.logger.warn("from a request").to_s]] }
    end

    Rack::MockRequest.new(Rails.application).get("/warn", "HTTP_USER_AGENT" => "Firefox")

    message = Logster.store.latest.find { |m| m.message == "from a request" }
    assert_equal "Firefox", message.env["HTTP_USER_AGENT"]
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
