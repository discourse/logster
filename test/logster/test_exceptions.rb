# frozen_string_literal: true

require_relative "../test_helper"
require "logster/redis_store"
require "logster/defer_logger"

class TestExceptions < Minitest::Test
  class ConnectionLost < StandardError
  end

  class PublishError < StandardError
  end

  def setup
    @store = Logster::TestStore.new
    @logger = Logster::Logger.new(@store)
  end

  def connect(message = "connection lost")
    raise ConnectionLost, message
  end

  def publish(cause_message = "connection lost")
    connect(cause_message)
  rescue ConnectionLost
    raise PublishError, "could not publish"
  end

  def rescued
    yield
  rescue Exception => e
    e
  end

  def with_config(settings)
    previous = settings.keys.to_h { |name| [name, Logster.config.public_send(name)] }
    settings.each { |name, value| Logster.config.public_send("#{name}=", value) }
    yield
  ensure
    previous.each { |name, value| Logster.config.public_send("#{name}=", value) }
  end

  def stored
    JSON.parse(@store.reported.last.to_json)
  end

  def test_stores_the_exception_and_its_causes
    @logger.error(rescued { publish })

    error, cause = stored["exceptions"]

    assert_equal(2, stored["exceptions"].size)
    assert_equal("TestExceptions::PublishError", error["class"])
    assert_equal("could not publish", error["message"])
    assert_equal("TestExceptions::ConnectionLost", cause["class"])
    assert_equal("connection lost", cause["message"])
  end

  def test_stores_only_the_frames_that_are_not_in_the_enclosing_backtrace
    exception = rescued { publish }
    @logger.error(exception)

    error, cause = stored["exceptions"]

    assert_equal(exception.backtrace.join("\n"), stored["backtrace"])
    refute_includes(error.keys, "backtrace")
    # raised in connect, called by publish, which is also in the enclosing backtrace
    assert_equal(exception.cause.backtrace.first(2), cause["backtrace"].split("\n"))
    assert_equal(exception.cause.backtrace.size - 2, cause["shared_frames"])
  end

  def test_message_includes_the_hints_ruby_gives
    @logger.error(rescued { [1].frist })

    message = stored["exceptions"].first["message"]

    assert_includes(message, "undefined method 'frist'") if RUBY_VERSION >= "3.4"
    assert_match(/Did you mean\?\s+first/, message)
    refute_includes(message, "(NoMethodError)")
  end

  def test_stores_the_exception_being_handled_when_a_string_is_logged
    begin
      publish
    rescue PublishError => e
      @logger.warn("Failed to sync topic 42: #{e.message}")
    end

    assert_equal("Failed to sync topic 42: could not publish", stored["message"])
    assert_includes(stored["backtrace"].lines.first, __method__.to_s)

    error, cause = stored["exceptions"]

    assert_equal("TestExceptions::PublishError", error["class"])
    assert_includes(error["backtrace"].lines.first, "publish")
    assert_equal("TestExceptions::ConnectionLost", cause["class"])
  end

  def test_stores_no_exception_when_none_is_being_handled
    rescued { publish }
    @logger.warn("unrelated")

    refute_includes(stored.keys, "exceptions")
  end

  def test_the_exception_can_be_passed_explicitly
    exception = rescued { publish }

    @logger.add_with_opts(Logger::ERROR, "Job exception", "sidekiq", exception: exception)

    assert_equal("Job exception", stored["message"])
    assert_equal(exception.backtrace.join("\n"), stored["backtrace"])
    assert_equal(
      %w[TestExceptions::PublishError TestExceptions::ConnectionLost],
      stored["exceptions"].map { |e| e["class"] },
    )
  end

  def test_keeps_the_frames_of_an_exception_logged_with_another_backtrace
    exception = rescued { publish }

    @logger.add_with_opts(Logger::ERROR, "x", nil, exception: exception, backtrace: "elsewhere:1")

    assert_equal("elsewhere:1", stored["backtrace"])
    frames = stored["exceptions"].first["backtrace"].split("\n")
    assert_equal(exception.backtrace.first, frames.first)
    assert_equal(exception.backtrace.size, frames.size)
  end

  def test_recognizes_shared_frames_when_the_paths_are_rewritten
    exception = rescued { publish }
    cleaned = exception.backtrace.map { |frame| frame.sub(%r{\A.*/}, "gem (1.0) lib/") }

    @logger.add_with_opts(Logger::ERROR, "x", nil, exception: exception, backtrace: cleaned)

    refute_includes(stored["exceptions"].first.keys, "backtrace")
  end

  def test_the_exception_being_handled_can_be_left_out
    begin
      publish
    rescue PublishError
      @logger.add_with_opts(Logger::WARN, "failed", nil, exception: nil)
    end

    refute_includes(stored.keys, "exceptions")
  end

  def test_an_exception_option_that_is_not_an_exception_is_ignored
    @logger.add_with_opts(Logger::WARN, "failed", nil, exception: "timeout")

    assert_equal("failed", stored["message"])
    refute_includes(stored.keys, "exceptions")
  end

  def test_options_reused_by_the_caller_do_not_keep_the_exception
    opts = { env: {} }
    begin
      publish
    rescue PublishError
      @logger.add_with_opts(Logger::WARN, "handling an error", nil, opts)
    end
    @logger.add_with_opts(Logger::WARN, "unrelated", nil, opts)

    assert_equal({ env: {} }, opts)
    refute_includes(stored.keys, "exceptions")
  end

  def test_a_normal_exit_is_not_an_exception
    begin
      exit
    rescue SystemExit
      @logger.warn("shutting down")
    end

    refute_includes(stored.keys, "exceptions")
  end

  def test_large_exceptions_stay_within_their_size_limit
    exception =
      rescued do
        20
          .times
          .reduce(nil) { |cause, _| rescued { raise PublishError, "é" * 50_000, cause: cause } }
          .then { |cause| raise PublishError, "last", cause: cause }
      end

    @logger.error(exception)

    assert_operator(JSON.generate(stored["exceptions"]).bytesize, :<=, 4_000)
    assert_equal("last", stored["exceptions"].first["message"])
    assert_operator(stored["exceptions"].size, :>, 1)
  end

  def test_cut_backtraces_are_marked_and_keep_the_number_of_shared_frames
    exception = PublishError.new("deep")
    exception.set_backtrace(
      [*Array.new(500) { |i| "app/recursive.rb:#{i}:in 'call'" }, "app/main.rb:1"],
    )

    @logger.add_with_opts(Logger::ERROR, "x", nil, exception: exception, backtrace: "app/main.rb:1")

    error = stored["exceptions"].first
    assert_equal(
      ["app/recursive.rb:0:in 'call'", "..."],
      error["backtrace"].split("\n").values_at(0, -1),
    )
    assert_equal(1, error["shared_frames"])
  end

  def test_causes_do_not_change_how_messages_are_grouped
    with_config(maximum_message_size_bytes: 600) do
      ["short", "long" * 200].each { |text| @logger.error(rescued { publish(text) }) }
    end

    assert_equal(1, @store.reported.map(&:grouping_key).uniq.size)
    assert_equal(2, @store.reported.map(&:exceptions).uniq.size)
  end

  def test_exceptions_that_cannot_describe_themselves_are_still_stored
    broken = Class.new(StandardError) { def message = raise("no message for you") }

    @logger.add_with_opts(Logger::ERROR, "failed", nil, exception: rescued { raise broken })

    assert_equal("failed", stored["message"])
    assert_equal(1, stored["exceptions"].size)

    hostile = Class.new(StandardError) { def backtrace = raise("no backtrace for you") }

    @logger.add_with_opts(
      Logger::ERROR,
      "failed again",
      nil,
      exception: hostile.new,
      backtrace: "a:1",
    )

    assert_equal("failed again", stored["message"])
    assert_equal("[details unavailable: RuntimeError]", stored["exceptions"].first["message"])
  end

  def test_exceptions_that_raise_a_script_error_are_still_stored
    unfinished = Class.new(StandardError) { def message = raise(NotImplementedError) }
    unfinished.define_method(:detailed_message) { |**| raise NotImplementedError }
    begin
      raise unfinished
    rescue StandardError
      @logger.error("failed")
    end

    assert_equal("failed", stored["message"])
    assert_equal(1, stored["exceptions"].size)

    unfinished = Class.new(StandardError) { def cause = raise(NotImplementedError) }
    @logger.add_with_opts(Logger::ERROR, "failed again", nil, exception: unfinished.new)

    assert_equal("failed again", stored["message"])
  end

  def test_exceptions_with_unusual_methods_keep_their_message
    odd_cause = Class.new(StandardError) { def cause = "a string" }
    old_signature = Class.new(StandardError) { def detailed_message = "without keywords" }

    [odd_cause, old_signature].each do |error|
      @logger.add_with_opts(Logger::ERROR, "failed", nil, exception: error.new("connection lost"))
      assert_equal(["connection lost"], stored["exceptions"].map { |e| e["message"] })
    end
  end

  def test_exceptions_containing_binary_text_can_be_serialized
    @logger.error(rescued { publish("caf\xC3\xA9 \xE9".b) })

    assert_equal("café \uFFFD", stored["exceptions"].last["message"])
  end

  def test_deferred_loggers_keep_the_exception_being_handled
    Logster::Scheduler.disable
    logger = Logster::DeferLogger.new(@store)

    begin
      publish
    rescue PublishError
      logger.warn("failed")
    end

    assert_equal("TestExceptions::PublishError", stored["exceptions"].first["class"])
  ensure
    Logster::Scheduler.enable
  end

  def test_exceptions_survive_storage_and_grouping_in_redis
    store = Logster::RedisStore.new
    store.clear_all
    exception = rescued { publish }

    with_config(allow_grouping: true) do
      # stored before the message carried exceptions
      store.report(Logger::ERROR, nil, "failed", backtrace: exception.backtrace)
      store.report(
        Logger::ERROR,
        nil,
        "failed",
        backtrace: exception.backtrace,
        exception: exception,
      )
    end

    message = store.latest.first

    assert_equal(1, store.count)
    assert_equal(2, message.count)
    assert_equal(
      ["could not publish", "connection lost"],
      message.exceptions.map { |e| e["message"] },
    )
  ensure
    store.clear_all
  end
end
