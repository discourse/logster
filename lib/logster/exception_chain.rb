# frozen_string_literal: true

module Logster
  # Describes an exception and its causes as plain data, outermost first:
  #
  #   [
  #     { "class" => "PublishError", "message" => "could not publish" },
  #     {
  #       "class" => "ConnectionLost",
  #       "message" => "connection lost",
  #       "backtrace" => "app/models/topic.rb:12:in 'Topic#connect'",
  #       "shared_frames" => 57,
  #     },
  #   ]
  #
  # Each backtrace leaves out the frames it shares with the enclosing one, which
  # is the backtrace of the previous exception.
  module ExceptionChain
    MAX_EXCEPTIONS = 10
    MAX_BYTES = 4_000

    def self.describe(exception, enclosing_backtrace)
      descriptions =
        causes(exception).map do |e|
          backtrace = Message.scrub_params(e.backtrace || [])
          description = describe_one(e, backtrace, enclosing_backtrace)
          enclosing_backtrace = backtrace
          description
        end

      limit_size(Message.scrub_params(descriptions))
    rescue StandardError, ScriptError => e
      # apps can override the methods of an exception, and an error in one of
      # them must not lose the report
      [{ "class" => exception.class.to_s, "message" => "[details unavailable: #{e.class}]" }]
    end

    def self.causes(exception)
      chain = []
      while ::Exception === exception && chain.size < MAX_EXCEPTIONS &&
              chain.none? { |e| e.equal?(exception) }
        chain << exception
        exception = exception.cause
      end
      chain
    end

    def self.describe_one(exception, backtrace, enclosing_backtrace)
      shared =
        backtrace
          .reverse
          .zip(enclosing_backtrace.reverse)
          .take_while { |a, b| b && (a == b || location(a) == location(b)) }
          .size
      frames = backtrace.first(backtrace.size - shared)
      description = { "class" => exception.class.to_s, "message" => message_of(exception) }

      if frames.any?
        gems_dir = Logster.config.gems_dir.to_s
        description["backtrace"] = frames.map { |frame| frame.delete_prefix(gems_dir) }.join("\n")
        description["shared_frames"] = shared
      end

      description
    end

    # Rails rewrites the paths of the backtraces it logs, but keeps "file.rb:12"
    def self.location(frame)
      frame[%r{[^/:]++:\d+}] || frame
    end

    def self.message_of(exception)
      # adds the "Did you mean?" and code snippet hints to the message
      message = exception.detailed_message(highlight: false)
      Message.scrub_params(message).sub(" (#{exception.class})", "")
    rescue StandardError, ScriptError
      plain_message_of(exception)
    end

    def self.plain_message_of(exception)
      Message.scrub_params(exception.message.to_s)
    rescue StandardError, ScriptError => e
      "[message unavailable: #{e.class}]"
    end

    def self.limit_size(descriptions)
      return descriptions if JSON.generate(descriptions).bytesize <= MAX_BYTES

      # a third of the limit is for messages and a third for backtraces, which
      # leaves room for the keys and the escaped characters
      text_size = MAX_BYTES / descriptions.size / 3
      descriptions.each do |description|
        description["message"] = truncate(description["message"], text_size)
        next if !description["backtrace"]

        description["backtrace"] = truncate_frames(description["backtrace"], text_size)
      end
    end

    def self.truncate(text, bytes)
      text.bytesize <= bytes ? text : text.byteslice(0, bytes).scrub("") + "..."
    end

    def self.truncate_frames(backtrace, bytes)
      return backtrace if backtrace.bytesize <= bytes

      frames = truncate(backtrace, bytes).split("\n")
      # the last frame is cut in the middle
      frames.size > 1 ? [*frames[0...-1], "..."].join("\n") : frames.first
    end

    private_class_method :causes,
                         :describe_one,
                         :location,
                         :message_of,
                         :plain_message_of,
                         :limit_size,
                         :truncate,
                         :truncate_frames
  end
end
