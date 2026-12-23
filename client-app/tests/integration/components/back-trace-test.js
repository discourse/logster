import { module, test } from "qunit";
import { setupRenderingTest } from "ember-qunit";
import { find, findAll, render } from "@ember/test-helpers";
import { hbs } from "ember-cli-htmlbars";
import { parseBacktrace } from "client-app/lib/backtrace";
import { mutatePreload, uninitialize } from "client-app/lib/preload";

module("Integration | Component | back-trace", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    uninitialize();
  });

  hooks.afterEach(function () {
    uninitialize();
  });

  async function renderBacktrace(context, backtrace, env) {
    context.set("lines", parseBacktrace(backtrace, env));
    await render(hbs`<BackTrace @lines={{this.lines}} />`);
  }

  test("backtrace lines display and work correctly", async function (assert) {
    const backtrace = `/var/www/discourse/vendor/bundle/ruby/2.6.0/gems/activerecord-6.0.1/lib/active_record/relation/finder_methods.rb:317:in \`exists?'
/var/www/discourse/lib/permalink_constraint.rb:6:in \`matches?'
/var/www/discourse/plugins/discourse-prometheus/lib/middleware/metrics.rb:17:in \`call'
activerecord-6.0.1/lib/active_record/relation/finder_methods.rb:317:in \`exists?'`;
    await renderBacktrace(this, backtrace);

    const [gem, app, plugin, gem2] = findAll("a");
    assert.strictEqual(
      gem.href,
      "https://github.com/rails/rails/tree/v6.0.1/activerecord/lib/active_record/relation/finder_methods.rb#L317"
    );

    assert.strictEqual(
      app.href,
      "https://github.com/discourse/discourse/blob/ce512452b512b909c38e9c63f2a0e1f8c17a2399/lib/permalink_constraint.rb#L6"
    );

    assert.strictEqual(
      plugin.href,
      "https://github.com/discourse/discourse-prometheus/blob/master/lib/middleware/metrics.rb#L17"
    );

    assert.strictEqual(
      gem2.href,
      "https://github.com/rails/rails/tree/v6.0.1/activerecord/lib/active_record/relation/finder_methods.rb#L317"
    );

    let gemLine = find("div.backtrace-line");
    assert.strictEqual(
      gemLine.textContent.trim(),
      "activerecord-6.0.1/lib/active_record/relation/finder_methods.rb:317:in `exists?'",
      "gem lines are truncated"
    );
  });

  test("non-ruby backtraces don't break things", async function (assert) {
    this.set(
      "backtrace",
      `m/<@https://discourse-cdn.com/assets/application-f59d2.br.js:1:27448
m@https://discourse-cdn.com/assets/application-f59d2.br.js:1:27560
string@https://discourse-cdn.com/assets/application-f59d2.br.js:1:27869`
    );
    await renderBacktrace(this, this.backtrace);
    const lines = this.backtrace.split("\n");
    findAll("div.backtrace-line").forEach((node, index) => {
      assert.strictEqual(node.textContent.trim(), lines[index]);
    });
  });

  test("non-gem backtraces don't break things", async function (assert) {
    this.set(
      "backtrace",
      `/ruby/gems/activesupport-7.0.4.1/lib/active_support/deprecation/behaviors.rb:33:in \`block in <class:Deprecation>'
/ruby/gems/activesupport-7.0.4.1/lib/active_support/deprecation/reporting.rb:26:in \`block (2 levels) in warn'
/ruby/gems/activesupport-7.0.4.1/lib/active_support/deprecation/reporting.rb:26:in \`each'
/ruby/gems/activesupport-7.0.4.1/lib/active_support/deprecation/reporting.rb:26:in \`block in warn'
<internal:kernel>:90:in \`tap'
/ruby/gems/activesupport-7.0.4.1/lib/active_support/deprecation/reporting.rb:22:in \`warn'`
    );
    await renderBacktrace(this, this.backtrace);
    const lines = this.backtrace.split("\n");
    findAll("div.backtrace-line").forEach((node, index) => {
      assert.strictEqual(node.textContent.trim(), lines[index]);
    });
  });

  test("paths inside the app are relative and keep their links", async function (assert) {
    mutatePreload("root_dir", "/var/www/discourse");
    this.set(
      "backtrace",
      `/var/www/discourse/lib/permalink_constraint.rb:6:in \`matches?'
/var/www/discourse_other/lib/a.rb:1:in \`call'`
    );
    await renderBacktrace(this, this.backtrace);

    assert.deepEqual(
      findAll("div.backtrace-line").map((line) => line.textContent.trim()),
      [
        "lib/permalink_constraint.rb:6:in `matches?'",
        "/var/www/discourse_other/lib/a.rb:1:in `call'",
      ]
    );
    assert.true(
      find("a").href.endsWith("/lib/permalink_constraint.rb#L6"),
      "the link is found from the full path"
    );
  });

  test("lines of an earlier release are not library lines", async function (assert) {
    mutatePreload("root_dir", "/app/releases/2");
    await renderBacktrace(
      this,
      ["a.rb:1", "b.rb:2", "c.rb:3", "d.rb:4"]
        .map((line) => `/app/releases/1/lib/${line}:in 'call'`)
        .concat("rack-3.2.9/lib/rack.rb:1:in 'call'", "bin/rails:4:in '<main>'")
        .join("\n")
    );

    assert.dom(".backtrace-fold").doesNotExist();
    assert.deepEqual(
      findAll(".backtrace-line.library").map((line) => line.textContent.trim()),
      ["rack-3.2.9/lib/rack.rb:1:in 'call'"]
    );
  });

  test("lines outside the app are library lines", async function (assert) {
    mutatePreload("root_dir", "/app/releases/2");
    await renderBacktrace(
      this,
      "/app/releases/2/lib/a.rb:1:in 'call'\n/opt/tools/b.rb:2:in 'call'"
    );

    assert.dom(".backtrace-line.library").exists({ count: 1 });
    assert.dom(".backtrace-line.library").includesText("/opt/tools/b.rb:2");
  });

  test("long lines made of slashes are parsed quickly", function (assert) {
    for (const start of ["", "/var/www/discourse/"]) {
      const startedAt = performance.now();
      parseBacktrace(`${start}${"a/".repeat(1500)}`);
      const duration = performance.now() - startedAt;
      assert.true(duration < 300, `took ${Math.round(duration)}ms`);
    }
  });

  test("Github links use commit sha", async function (assert) {
    const backtrace = `/var/www/discourse/lib/permalink_constraint.rb:6:in \`matches?'`;
    let env = [
      { application_version: "123abc" },
      { application_version: "abc123" },
    ];
    await renderBacktrace(this, backtrace, env);
    let href = find("a").href;
    assert.strictEqual(
      href,
      "https://github.com/discourse/discourse/blob/123abc/lib/permalink_constraint.rb#L6",
      "uses the first application_version if there are multiple versions"
    );

    env = { application_version: "567def" };
    await renderBacktrace(this, backtrace, env);
    href = find("a").href;
    assert.strictEqual(
      href,
      "https://github.com/discourse/discourse/blob/567def/lib/permalink_constraint.rb#L6",
      "uses application_version when env is only a hash"
    );

    await renderBacktrace(this, backtrace, null);
    href = find("a").href;
    assert.strictEqual(
      href,
      "https://github.com/discourse/discourse/blob/ce512452b512b909c38e9c63f2a0e1f8c17a2399/lib/permalink_constraint.rb#L6",
      "falls back to preload if env doesn't contain application_version"
    );

    mutatePreload("application_version", null);
    await renderBacktrace(this, backtrace);
    href = find("a").href;
    assert.strictEqual(
      href,
      "https://github.com/discourse/discourse/blob/master/lib/permalink_constraint.rb#L6",
      "falls back to master branch when neither preload nor application_version in env are available"
    );
  });

  test("folds library lines between the lines of the app", async function (assert) {
    mutatePreload("root_dir", "/app");
    await renderBacktrace(
      this,
      [
        "/ruby/gems/rack-3.2.9/lib/rack.rb:1:in 'raise'",
        "/app/models/topic.rb:2:in 'publish'",
        "/ruby/gems/rack-3.2.9/lib/rack.rb:3:in 'call'",
        "/app/jobs/publish.rb:4:in 'perform'",
        "actionpack (8.1.4) lib/base.rb:5:in 'call'",
        "sidekiq-8.0.1/lib/sidekiq.rb:6:in 'call'",
        "/usr/lib/ruby/3.4.0/net/http.rb:7:in 'call'",
        "/ruby/bundler/gems/logster-abc123/lib/logster.rb:8:in 'call'",
        "/usr/local/bin/puma:9:in 'load'",
        "<internal:kernel>:10:in 'loop'",
      ].join("\n")
    );

    assert.dom("details").exists({ count: 1 }, "short runs stay visible");
    assert.dom("details").doesNotHaveAttribute("open");
    assert.dom("details summary").hasText("6 library lines");
    assert.dom("details .backtrace-line").exists({ count: 6 });
    assert.deepEqual(
      findAll(".backtrace > .backtrace-line").map((line) =>
        line.querySelector(".line-file").textContent.trim()
      ),
      ["rack.rb:1", "topic.rb:2", "rack.rb:3", "publish.rb:4"]
    );
  });

  test("shows a backtrace that only has library lines", async function (assert) {
    await renderBacktrace(
      this,
      Array.from({ length: 5 }, (_, i) => `rack-3.2.9/lib/a.rb:${i}`).join("\n")
    );

    assert.dom("details").doesNotExist();
    assert.dom(".backtrace-line").exists({ count: 5 });
  });
});
