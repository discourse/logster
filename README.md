![logster logo](https://raw.githubusercontent.com/discourse/logster/main/website/images/logo-logster-cropped-small.png)

Logster is an embedded Ruby "exception reporting service" admins can view on live websites, at `http://example.com/logs`

## Interface

![Screenshot](https://raw.githubusercontent.com/discourse/logster/main/website/images/logster-screenshot.png)

## Installation

Add these lines to your application's Gemfile:

    gem 'redis'
    gem 'logster'

And then execute:

    $ bundle

To make logster web available add the following to your `routes.rb`:

```
constraints lambda { |req| req.session["admin"] } do
  mount Logster::Web => "/logs"
end
```

By default, Logster will only run in development and production environments.

## Supported versions

Logster supports maintained release series only:

- Ruby 3.3, 3.4, and 4.0
- Rails 8.0 and 8.1
- Rack 3.1 and 3.2
- redis-rb 6.x
- Redis Open Source 8.10

Support for a release series ends when its upstream security support ends. Ruby head is also tested proactively, and the CI matrix is the source of truth for the combinations tested by Logster.

To run logster in other environments, in `config/application.rb`

```
Logster.set_environments([:development, :staging, :production])
```

### Configuration

Logster can be configured using `Logster.config`:

- `Logster.config.application_version`: set to a unique identifier denoting version of your app. The "solve" function takes this version into account when suppressing errors.
- `Logster.config.authorize_request` : Optional defense-in-depth authorization callback. It receives the Rack environment and must return a truthy value to allow access. The application must still mount Logster behind its normal administrator authentication constraint.

- `Logster.config.enable_js_error_reporting` : enable js error reporting from clients
- `Logster.config.rate_limit_error_reporting` : controls automatic 1 minute rate limiting for JS error reporting.
- `Logster.config.web_title` : `<title>` tag for logster error page.

- `Logster.config.enable_custom_patterns_via_ui` : enable the settings page (`/settings`) where you can add suppression and grouping patterns.

- `Logster.config.allow_grouping` : Enable grouping of similar messages into one messages with an array of `env` of the grouped messages. Similar messages are messages that have identical backtraces, severity and log message.

- `Logster.config.maximum_message_length` : set a maximum length for log messages that are shown in the message panel and in the message rows in the UI. Messages that exceed the specified length will be truncated and an ellipsis will be appended to indicate that the message has been truncated. Default value is 2000.

- `Logster.config.maximum_message_size_bytes` : set a maximum size for message objects. Default value is 10,000. If a message size exceeds this limit, Logster will first remove all occurrences of `gems_dir` (more on this config below) from the backtrace and computes the size again; if the message is still above the limit, Logster will remove as many as character as needed from the backtrace to bring the size below the limit. It's discouraged to set this config to a really low value (e.g. less than 2000) because a message needs a minimum amount of data in order to make sense (the minimum amount varies per message), so the closer the limit is to the minimum amount of space needed, the more of the backtrace will be removed. Keep this in mind when tweaking this config.

- `Logster.config.max_env_bytes` : set a maximum size for `env`. Default value is 1000. In case `env` is an array of hashes, this limit applies to the individual hashes in the array rather than the whole array. If an `env` hash exceeds this limit, Logster will take the biggest subset of key-value pairs whose size is below the limit. If the hash has a key with the name `time`, it will always be included.

- `Logster.config.max_env_count_per_message` : default value is 50. Logster can merge messages that have the same backtrace, severity and log message into one grouping message that have many `env` hashes. This config specifies the maximum number of `env` hashes a grouping message is allowed to keep. If this limit is reached and a new similar message is created and it needs to be merged, Logster will remove the oldest `env` hash from the grouping message and adds the new one.

- `Logster.config.env_expandable_keys` : an array of `env` keys. Default value is `[]`. For a message that occurred several times, the viewer shows how often each version, server, site and URL occurs in the stored `env` hashes. It does the same for the keys in this array.

- `Logster.config.project_directories` : This should be an array of hashes that map paths on the local filesystem to GitHub repository URLs. If this feature is enabled, Logster will parse backtraces and try to construct a GitHub URL to the exact file and line number for each line in the backtrace. For a Rails app, the config may look like this: `Logster.config.project_directories = [{ path: Rails.root.to_s, url: "https://github.com/<your_org>/<your_repo>" }]`. The GitHub links that are constructed will use the `master` branch. If you want Logster to use the `application_version` attribute from the `env` so that the GitHub links point to the exact version of the app when the log message is created, add `main_app: true` key to the hash.

- `Logster.config.enable_backtrace_links` : Enable/disable the backtrace links feature.

- `Logster.config.gems_dir` : The value of this config is `Gem.dir + "/gems/"` by default. You probably don't need to change this config, but it's available in case your application gems are installed in a different directory.

- `Logster.config.back_to_site_link_path` : Path for the backlink to site.

- `Logster.config.back_to_site_link_text` : Text for the backlink to site.

### Exceptions

Logster stores the class and the message of an exception and of each of its causes. The viewer shows each exception with its own backtrace, and its cause below it. Logster looks for the exception in these places, in this order:

1. The `exception` option of `add_with_opts`.
2. An exception that is logged directly, as in `logger.error(e)`.
3. The exception that is being handled when the message is logged:

```ruby
begin
  topic.publish
rescue PublishError
  Rails.logger.warn("Failed to publish topic #{topic.id}")
end
```

To leave out the exception that is being handled, for example because its message contains private data, pass `exception: nil`:

```ruby
Logster.logger.add_with_opts(Logger::WARN, "Payment failed", nil, exception: nil)
```

The exceptions of a message use about 4 KB at most, in addition to `maximum_message_size_bytes`. They do not affect how messages are grouped. When messages are grouped, Logster keeps the exceptions of the first message that has them.

### Sensitive data

For web requests, Logster stores the request params, the URL, the referer and a short list of headers. Cookies, the `Authorization` header and the session are never stored.

Logster replaces the value of a param with `[redacted]` when the name of the param looks sensitive, for example `password`, `api_key` or `token`. This applies to nested params and to the query strings of the URL and the referer. In a Rails app, Logster also applies the filters in `config.filter_parameters`, so add the params that are specific to your app there. If one of these filters raises an error, Logster redacts all the params of the request.

Versions up to 3.0.1 did not store nested params. If your app has nested params with private data, such as `user[birth_date]`, check that your filters cover them.

Logster does not redact:

- Secrets in the path of a URL, such as `/password-reset/<token>`.
- Secrets in a URL that is itself a param of the stored URL, such as `?return_to=%2Flogin%3Ftoken%3D<token>`.
- Log messages, exception messages and backtraces.
- Data that your app adds with `Logster.add_to_env` or passes as `env`, such as the arguments of a background job.

### HTTP endpoint security

Logster's supplied browser client sends mutating viewer requests with their required HTTP methods and the `X-Requested-With: XMLHttpRequest` header. Custom viewer integrations must do the same. JavaScript error reports may use that header or a browser-verified `Sec-Fetch-Site: same-origin` request, which allows same-origin `navigator.sendBeacon` reporting. Cross-site fetch metadata and mismatching origins from clients without same-origin fetch metadata are rejected. Mounting `Logster::Web` behind an administrator authentication constraint remains required; `authorize_request` can add a second authorization check inside the Rack application.

### Tracking Error Rate

Logster allows you to register a callback when the rate of errors has exceeded
a given limit.

Tracking buckets available are one minute and an hour.

Example:

```
Logster.register_rate_limit_per_minute(Logger::WARN, 60) do |rate|
  puts "O no! The error rate is now #{rate} errors/min"
end

Logster.register_rate_limit_per_hour([Logger::WARN, Logger::ERROR, Logger::FATAL], 60) do |rate|
  puts "O no! The error rate is now #{rate} errors/hour"
end
```

### Note

If you are seeing the error `No such middleware to insert before: ActionDispatch::DebugExceptions` after installing logster,
then you are using a conflicting gem like `better_errors` or `web-console`.

To avoid this error, make sure logster is added behind those conflicting gems in your Gemfile.

### Mount using warden (devise)

```
  admin_constraint = lambda do |request|
    request.env['warden'].authenticate? and request.env['warden'].user.admin?
  end

  constraints admin_constraint do
    mount Logster::Web, at: "/logs"
  end
```

### Mount using devise (method 2)

Change :admin_user symbol with your devise user, example :user.
In -> lambda block change admin? method with your authorization method
Or simply define a admin? method in you user model.

```
  authenticate :admin_user, ->(u) { u.admin? } do
    mount Logster::Web, at: "/logs"
  end
```

Out of the box, logster will use the default redis connection, to customise, in `config/application.rb`

```
Logster.store = Logster::RedisStore.new(redis_connection)
```

### Heroku Deployment

In case you may be using the `rails_12factor` gem in a production deployment on Heroku, the standard `Rails.logger` will not cooperate properly with Logster. Extend Rails.logger in your `config/application.rb` or `config/initializers/logster.rb` with:

```
if Rails.env.production?
    Rails.logger.extend(ActiveSupport::Logger.broadcast(Logster.logger))
end
```

## Thanks

Logster UI is built using [Ember.js](http://emberjs.com/)

## Contributing

1. Fork it ( https://github.com/discourse/logster/fork )
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Run `bundle install`
4. Run `bundle exec rake dev`. This installs any missing frontend and website dependencies, starts both development servers, and opens Logster in your browser.
5. Visit `http://localhost:9292/report_error` to add sample log data. The Ember app at `http://localhost:4200/logs/` reloads automatically as you make frontend changes.
6. Once you're done making changes, run `./build_client_app.sh` to make and copy a production build to the assets folder.
7. Commit your changes (`git commit -am 'Add some feature'`)
8. Push to the branch (`git push origin my-new-feature`)
9. Create a new Pull Request
