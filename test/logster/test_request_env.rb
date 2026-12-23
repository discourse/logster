# frozen_string_literal: true

require_relative "../test_helper"
require "rack"

class TestRequestEnv < Minitest::Test
  def setup
    @store = Logster::TestStore.new
  end

  def report(path, opts = {})
    env = Rack::MockRequest.env_for("/", opts)
    env["REQUEST_URI"] = path
    env["QUERY_STRING"] = path.b.partition("?").last
    yield env if block_given?
    @store.report(Logger::WARN, "test", "message", env: env).env
  end

  def test_redacts_sensitive_params_whatever_their_name_looks_like
    names = %w[
      password
      user_password
      Password
      api_key
      apiKey
      accessKey
      auth
      key
      token
      authenticity_token
      client_secret
      sso
      sig
      otp
      session_id
      pass
      passcode
      pin
      ssn
      cvv
      card_number
      cardNumber
      X-Amz-Signature
      hmac
      oauth_verifier
      signingKey
      userOtp
    ]

    names.each_slice(8) do |slice|
      params = report("/?#{slice.map { |name| "#{name}=hunter2" }.join("&")}")["params"]

      assert_equal(slice.to_h { |name| [name, "[redacted]"] }, params)
    end
  end

  def test_keeps_params_whose_name_only_resembles_a_sensitive_one
    params = {
      "author" => "sam",
      "lessons" => "3",
      "keyword" => "ruby",
      "design" => "flat",
      "compass" => "north",
      "pinned" => "true",
      "className" => "big",
      "card_brand" => "visa",
      "number" => "7",
    }

    assert_equal(params, report("/?#{Rack::Utils.build_query(params)}")["params"])
  end

  def test_keeps_nested_params_and_redacts_the_sensitive_ones
    body = {
      "topic" => {
        "title" => "hello",
      },
      "users" => [{ "name" => "bob", "password" => "hunter2" }],
      "credentials" => {
        "login" => "bob",
      },
    }

    params = report("/", method: "POST", params: body)["params"]

    assert_equal(
      {
        "topic" => {
          "title" => "hello",
        },
        "users" => [{ "name" => "bob", "password" => "[redacted]" }],
        "credentials" => "[redacted]",
      },
      params,
    )
  end

  def test_truncates_long_values_at_every_depth
    body = { "raw" => "a" * 500, "post" => { "raw" => "b" * 500 } }

    params = report("/", method: "POST", params: body)["params"]

    assert_operator(params["raw"].size, :<, 200)
    assert_operator(params["post"]["raw"].size, :<, 200)
  end

  def test_uploaded_files_are_serializable
    file = Rack::Multipart::UploadedFile.new(io: StringIO.new("content"), filename: "avatar.png")

    params = report("/", method: "POST", params: { "file" => file })["params"]

    assert_equal("avatar.png", JSON.parse(JSON.generate(params)).dig("file", "filename"))
  end

  def test_redacts_the_query_string_of_urls
    env =
      report("/reset?user[password]=hunter2&page=2&token=hunter2") do |e|
        e["HTTP_REFERER"] = "https://example.com/login?api_key=hunter2&page=1#access_token=hunter2"
      end

    assert_equal("/reset?user[password]=[redacted]&page=2&token=[redacted]", env["REQUEST_URI"])
    assert_equal(
      "https://example.com/login?api_key=[redacted]&page=1#access_token=[redacted]",
      env["HTTP_REFERER"],
    )
  end

  def test_redacts_percent_encoded_names_in_urls
    env = report("/?user%5Bpassword%5D=hunter2&t%6Fken=hunter2&bad%ZZname=1")

    refute_includes(env["REQUEST_URI"], "hunter2")
    assert_includes(env["REQUEST_URI"], "bad%ZZname=1")
  end

  def test_redacts_the_number_of_cards
    env = report("/?card[number]=4111&card[brand]=visa&cards[][number]=4111")

    assert_equal(
      {
        "card" => {
          "number" => "[redacted]",
          "brand" => "visa",
        },
        "cards" => [{ "number" => "[redacted]" }],
      },
      env["params"],
    )
    refute_includes(env["REQUEST_URI"], "4111")
  end

  def test_requests_without_a_body_are_scrubbed_like_any_other
    env =
      report("/topics?token=hunter2") do |e|
        # optional since Rack 3.1, and left out by Falcon for requests without a body
        e.delete("rack.input")
        e["HTTP_COOKIE"] = "_t=hunter2"
        e["HTTP_AUTHORIZATION"] = "Bearer hunter2"
        e["rack.session"] = { "user" => "hunter2" }
      end

    assert_equal(
      %w[REQUEST_METHOD REQUEST_URI hostname params process_id time],
      env.keys.map(&:to_s).sort,
    )
    refute_includes(env.to_json, "hunter2")
  end

  def test_requests_with_unparsable_params_are_still_reported
    env =
      report("/topics?a=1&a[b]=2") do |e|
        e["rack.input"] = StringIO.new
        e["HTTP_HOST"] = "example.com"
      end

    assert_equal("example.com", env["HTTP_HOST"])
    refute_includes(env.keys, "params")
  end

  def test_requests_with_invalid_encoding_are_still_reported
    env = report("/topics?\xFF=1&token=hunter2") { |e| e["HTTP_REFERER"] = "/\xFF?token=hunter2" }

    refute_includes(env.to_json, "hunter2")
  end

  def report_part(charset, value)
    body = +"--B\r\nContent-Disposition: form-data; name=\"title\"\r\n"
    body << "Content-Type: text/plain; charset=#{charset}\r\n\r\n"
    body = "#{body}".b << value.b << "\r\n--B--\r\n".b

    type = "multipart/form-data; boundary=B"
    report("/", :method => "PUT", :input => body, "CONTENT_TYPE" => type) do |e|
      e["HTTP_HOST"] = "example.com"
    end
  end

  def test_requests_with_text_in_another_encoding_are_still_reported
    assert_equal("café", report_part("windows-1252", "caf\xE9")["params"]["title"])
    assert_equal("caf\uFFFD", report_part("windows-1252", "caf\x81")["params"]["title"])
    assert_equal("example.com", report_part("utf-16", "ab")["HTTP_HOST"])
  end

  def test_requests_whose_body_cannot_be_read_are_still_reported
    env =
      report("/", method: "POST", input: "a=1") do |e|
        e["HTTP_HOST"] = "example.com"
        e["rack.input"].close
      end

    assert_equal("example.com", env["HTTP_HOST"])
  end

  def form(input)
    Rack::MockRequest.env_for(
      "/?b=2",
      :method => "PUT",
      "CONTENT_TYPE" => "application/x-www-form-urlencoded",
    ).merge("rack.input" => input)
  end

  def test_leaves_the_body_of_the_request_to_the_app
    env = form(StringIO.new("a=1"))

    2.times do
      reported = @store.report(Logger::WARN, "test", "message", env: env).env
      assert_equal({ "a" => "1", "b" => "2" }, reported["params"])
    end
    assert_equal("a=1", env["rack.input"].read)
  end

  def test_does_not_read_a_body_that_it_cannot_restore
    half_read = StringIO.new("a=1&c=3").tap { |input| input.read(4) }
    stream = Class.new { def read(*) = raise("read the body") }.new

    [half_read, stream].each do |input|
      reported = @store.report(Logger::WARN, "test", "message", env: form(input)).env
      assert_equal({ "b" => "2" }, reported["params"])
    end
    assert_equal("c=3", half_read.read)
  end

  def require_parameter_filter
    require "active_support"
    require "active_support/parameter_filter"
  rescue LoadError
    skip "Active Support is not available"
  end

  def test_filters_of_the_app_that_fail_do_not_lose_the_report
    require_parameter_filter

    fails_on_nil = ->(name, value) { value.replace("[custom]") if name == "code" }
    env = report("/?code&page=2") { |e| e["action_dispatch.parameter_filter"] = [fails_on_nil] }

    assert_equal({ "code" => "[redacted]", "page" => "[redacted]" }, env["params"])

    needs_all_params = ->(name, value, params) do
      value.replace("[custom]") if name == "code" && params.fetch("page")
    end
    env =
      report("/?code=hunter2&page=2") do |e|
        e["action_dispatch.parameter_filter"] = [needs_all_params]
      end

    assert_equal({ "code" => "[custom]", "page" => "2" }, env["params"])
    assert_equal("/?code=[redacted]&page=2", env["REQUEST_URI"])
  end

  def test_filters_of_the_app_match_names_in_any_script
    require_parameter_filter

    env =
      report("/?contrase\xC3\xB1a%ZZ=hunter2".b) do |e|
        e["QUERY_STRING"] = ""
        e["action_dispatch.parameter_filter"] = [:contraseña]
      end

    refute_includes(env["REQUEST_URI"], "hunter2")
  end

  def test_filters_of_the_app_apply_to_nested_names_in_urls
    require_parameter_filter

    env =
      report("/?user[zip]=hunter2&user[city]=Paris&items[][code]=hunter2&[]=1") do |e|
        e["QUERY_STRING"] = ""
        e["action_dispatch.parameter_filter"] = ["user.zip", /\Acode\z/]
      end

    assert_equal(
      "/?user[zip]=[redacted]&user[city]=Paris&items[][code]=[redacted]&[]=1",
      env["REQUEST_URI"],
    )

    deep = "/?a#{"[b]" * 20_000}=1"
    assert_equal(deep, Logster::ParameterFilter.new([:zip]).filter_url(deep))
  end

  def test_applies_the_filters_configured_in_the_rails_app
    require_parameter_filter

    env =
      report("/?login_code=hunter2&card[number]=hunter2&card[brand]=visa&iban=hunter2") do |e|
        e["action_dispatch.parameter_filter"] = [
          :login_code,
          "card.number",
          ->(name, value) { value.replace("[custom]") if name == "iban" },
        ]
      end

    assert_equal(
      {
        "login_code" => "[redacted]",
        "card" => {
          "number" => "[redacted]",
          "brand" => "visa",
        },
        "iban" => "[custom]",
      },
      env["params"],
    )
    assert_includes(env["REQUEST_URI"], "login_code=[redacted]")
    assert_includes(env["REQUEST_URI"], "iban=[custom]")
  end

  def test_custom_data_added_to_a_request_is_kept
    env = Rack::MockRequest.env_for("/?token=hunter2")
    Logster.add_to_env(env, "username", "sam")

    reported = @store.report(Logger::WARN, "test", "message", env: env).env

    assert_equal("sam", reported["username"])
    assert_equal({ "token" => "[redacted]" }, reported["params"])

    # Discourse.warn passes the scrubbed env back to the store
    reported = @store.report(Logger::WARN, "test", "message", env: reported).env

    assert_equal("sam", reported["username"])
    assert_equal({ "token" => "[redacted]" }, reported["params"])
  end

  def test_large_params_are_trimmed_rather_than_dropped
    body = { "title" => "hello", "post" => 20.times.to_h { |i| ["field#{i}", "a" * 100] } }

    env = report("/", method: "POST", params: body)

    assert_equal("hello", env["params"]["title"])
    assert_operator(env.to_json.bytesize, :<=, Logster.config.max_env_bytes)
  end
end
