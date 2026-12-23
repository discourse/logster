import { module, test } from "qunit";
import { setupRenderingTest } from "ember-qunit";
import { click, findAll, render } from "@ember/test-helpers";
import { hbs } from "ember-cli-htmlbars";
import Message from "client-app/models/message";

const PUBLISH_ERROR = { class: "PublishError", message: "could not publish" };
const CONNECTION_LOST = {
  class: "ConnectionLost",
  message: "connection lost\n<b>line 2</b>",
  backtrace: "app/a.rb:1:in 'connect'\napp/b.rb:2:in 'publish'",
  shared_frames: 57,
};

function text(element) {
  return element.innerText.trim().replace(/\s*\n\s*/g, "\n");
}

module("Integration | Component | message-backtrace", function (hooks) {
  setupRenderingTest(hooks);

  hooks.afterEach(() =>
    window.localStorage.removeItem("logster-showAllBacktraceLines")
  );

  async function renderMessage(context, attributes) {
    context.set(
      "message",
      Message.create({
        message: "failed",
        backtrace: "app/c.rb:3:in 'run'",
        ...attributes,
      })
    );
    await render(hbs`<MessageBacktrace @message={{this.message}} />`);
  }

  test("shows a tree of exceptions, each above its cause", async function (assert) {
    await renderMessage(this, { exceptions: [PUBLISH_ERROR, CONNECTION_LOST] });

    const cause =
      "Caused by ConnectionLost\nconnection lost\n<b>line 2</b>\napp/a.rb:1:in 'connect'\napp/b.rb:2:in 'publish'\nthen the same 57 lines as PublishError";
    assert.deepEqual(findAll(".trace").map(text), [
      `PublishError\ncould not publish\napp/c.rb:3:in 'run'\n${cause}`,
      cause,
    ]);
    assert.dom(".trace .trace").exists({ count: 1 });
  });

  test("starts at the log call when the exception has its own backtrace", async function (assert) {
    await renderMessage(this, {
      backtrace: [
        "logger-1.7.0/lib/logger.rb:1:in 'add'",
        "logger-1.7.0/lib/logger.rb:2:in 'warn'",
        "logger-1.7.0/lib/logger.rb:3:in 'call'",
        "app/c.rb:3:in 'run'",
      ].join("\n"),
      exceptions: [
        { ...PUBLISH_ERROR, backtrace: "app/d.rb:4:in 'publish'" },
        CONNECTION_LOST,
      ],
    });

    assert.deepEqual(
      findAll(".trace-heading").map((heading) => heading.innerText.trim()),
      [
        "Logged from",
        "While handling PublishError",
        "Caused by ConnectionLost",
      ]
    );
    assert.dom("details summary").hasText("3 library lines");
    assert.dom(".trace .trace .trace").exists({ count: 1 });
  });

  test("names the parent of an exception that shares its lines", async function (assert) {
    await renderMessage(this, { exceptions: [CONNECTION_LOST] });

    assert
      .dom(".trace-shared")
      .hasText("then the same 57 lines as the log call");
  });

  test("does not mention shared lines when there are none", async function (assert) {
    await renderMessage(this, {
      exceptions: [{ ...CONNECTION_LOST, shared_frames: 0 }],
    });

    assert.dom(".trace-shared").doesNotExist();
  });

  test("does not repeat a single exception that the title already shows", async function (assert) {
    const message = "PublishError (could not publish)";
    await renderMessage(this, { message, exceptions: [PUBLISH_ERROR] });
    assert.dom(".trace").hasText("app/c.rb:3:in 'run'");

    await renderMessage(this, {
      message,
      exceptions: [
        PUBLISH_ERROR,
        { class: "ConnectionLost", message: "no reply" },
      ],
    });
    assert.deepEqual(
      findAll(".trace-heading").map((heading) => heading.innerText.trim()),
      ["PublishError", "Caused by ConnectionLost"],
      "a tree names all its exceptions"
    );
  });

  test("only shows the backtrace of messages without exceptions", async function (assert) {
    await renderMessage(this, {});

    assert.dom(".trace").exists({ count: 1 });
    assert.dom(".trace").hasText("app/c.rb:3:in 'run'");
    assert.dom(".segmented").doesNotExist("there is nothing to fold");
  });

  test("remembers the choice to show all lines", async function (assert) {
    const backtrace = [
      "app/c.rb:3:in 'run'",
      ...Array.from({ length: 4 }, (_, i) => `rack-3.2.9/lib/a.rb:${i}`),
    ].join("\n");
    await renderMessage(this, { backtrace });
    assert.dom(".segmented [aria-pressed='true']").hasText("App code");
    assert.dom("details").exists();

    await click(".segmented button:last-child");
    assert.dom("details").doesNotExist();
    assert.dom(".backtrace-line").exists({ count: 5 });

    await renderMessage(this, { backtrace });
    assert.dom(".segmented [aria-pressed='true']").hasText("All lines");
  });
});
