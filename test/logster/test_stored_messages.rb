# frozen_string_literal: true

require_relative "../test_helper"
require "logster/redis_store"

# The rows below are what logster 3.0.1 wrote to Redis. Do not update them to
# match the code: apps keep such rows when they upgrade.
class TestStoredMessages < Minitest::Test
  KEY = "2778cc6e6848c710c013ab28ccbf034b"
  GROUPING_KEY = "0c18d83bdb77358c0c7376e54f1ad73e05cce6f0"
  MESSAGE = <<~'JSON'.strip
    {"message":"ArgumentError (bad é)\napp.rb:1","progname":"web-exception","severity":3,"timestamp":1700000000000,"key":"2778cc6e6848c710c013ab28ccbf034b","backtrace":"/app/a.rb:1:in 'x'\n/app/b.rb:2:in 'y'","count":1,"protected":false}
  JSON
  ENV_ROW = <<~'JSON'.strip
    {"hostname":"web-1","process_id":42,"application_version":"abc123","HTTP_USER_AGENT":"Firefox","params":{"page":"2"},"time":1700000000000}
  JSON

  def setup
    @store = Logster::RedisStore.new
    @store.clear_all
    @store.redis.hset("__LOGSTER__MAP", KEY, MESSAGE)
    @store.redis.hset("__LOGSTER__GMAP", GROUPING_KEY, KEY)
    @store.redis.rpush("__LOGSTER__LATEST", KEY)
    @store.redis.lpush("logster-env-#{KEY}", ENV_ROW)
    @allow_grouping = Logster.config.allow_grouping
    Logster.config.allow_grouping = true
  end

  def teardown
    Logster.config.allow_grouping = @allow_grouping
    @store.clear_all
  end

  def report_same_error
    @store.report(
      Logger::ERROR,
      "web-exception",
      "ArgumentError (bad é)\napp.rb:1",
      backtrace: "/app/a.rb:1:in 'x'\n/app/b.rb:2:in 'y'",
      exception: ArgumentError.new("bad é"),
      env: {
        "application_version" => "abc123",
      },
    )
  end

  def test_loads_unchanged
    message = @store.latest.first

    assert_nil(message.exceptions)
    assert_equal(MESSAGE, message.to_json(exclude_env: true))
    assert_equal(JSON.parse(ENV_ROW), message.env)
  end

  def test_new_occurrences_are_merged
    report_same_error

    assert_equal(1, @store.count)
    message = @store.get(KEY)
    assert_equal(2, message.count)
    assert_equal("bad é", message.exceptions.first["message"])
    assert_equal(2, message.env.size)
  end

  def test_can_be_solved
    @store.solve(KEY)
    report_same_error

    assert_equal(0, @store.count)
  end
end
