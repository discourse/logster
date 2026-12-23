import { module, test } from "qunit";
import { setupRenderingTest } from "ember-qunit";
import { click, findAll, render, settled } from "@ember/test-helpers";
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
  return element.innerText.trim().replace(/\s+/g, " ");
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
      "Caused by ConnectionLost Original error connection lost <b>line 2</b> app/a.rb:1:in 'connect' app/b.rb:2:in 'publish' then the same 57 lines as PublishError";
    assert.deepEqual(findAll(".trace").map(text), [
      `PublishError could not publish app/c.rb:3:in 'run' ${cause}`,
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

    assert.deepEqual(findAll(".trace-heading").map(text), [
      "Logged from",
      "While handling PublishError",
      "Caused by ConnectionLost Original error",
    ]);
    assert.dom(".backtrace-fold summary").hasText("3 library lines");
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
      findAll(".trace-heading").map(text),
      ["PublishError", "Caused by ConnectionLost Original error"],
      "a tree names all its exceptions"
    );
  });

  test("only opens the first and the last exception of a long chain", async function (assert) {
    const chain = (length) =>
      Array.from({ length }, (_, i) => ({
        class: `Error${i}`,
        message: `step ${i}`,
      }));
    const openTraces = () =>
      findAll(".trace > details[open] > summary .exception-class").map(text);

    await renderMessage(this, { key: "a", exceptions: chain(3) });
    assert.deepEqual(openTraces(), ["Error0", "Error1", "Error2"]);

    this.set(
      "message",
      Message.create({ key: "b", message: "failed", exceptions: chain(5) })
    );
    await settled();
    assert.deepEqual(openTraces(), ["Error0", "Error4"]);
    assert.strictEqual(
      text(findAll(".trace-heading")[1]),
      "Caused by Error1 step 1"
    );
    assert.dom(".trace-origin").exists({ count: 1 });

    await click(findAll(".trace-heading")[1]);
    assert.deepEqual(openTraces(), ["Error0", "Error1", "Error4"]);

    this.set(
      "message",
      Message.create({ key: "c", message: "failed", exceptions: chain(5) })
    );
    await settled();
    assert.deepEqual(openTraces(), ["Error0", "Error4"], "another message");

    await click(".segmented button:last-child");
    assert.strictEqual(openTraces().length, 5, "all lines opens everything");
  });

  test("says when older causes may be missing", async function (assert) {
    await renderMessage(this, {
      exceptions: Array.from({ length: 10 }, () => PUBLISH_ERROR),
    });

    assert.dom(".trace-origin").doesNotExist();
    assert
      .dom(".message-backtrace > .placeholder")
      .hasText("Only the first 10 exceptions of a chain are stored.");
  });

  test("All lines opens the exceptions that were closed", async function (assert) {
    await renderMessage(this, {
      exceptions: Array.from({ length: 5 }, (_, i) => ({
        class: `Error${i}`,
        message: "failed",
        backtrace: `app/${i}.rb:1`,
      })),
    });
    findAll(".trace > details")[0].open = false;

    await click(".segmented button:last-child");

    assert.true(findAll(".trace > details").every((details) => details.open));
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
