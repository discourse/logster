import { module, test } from "qunit";
import { setupRenderingTest } from "ember-qunit";
import { findAll, render } from "@ember/test-helpers";
import { hbs } from "ember-cli-htmlbars";
import Message from "client-app/models/message";

const EXCEPTIONS = [
  { class: "PublishError", message: "could not publish" },
  {
    class: "ConnectionLost",
    message: "connection lost\n<b>line 2</b>",
    backtrace: "app/a.rb:1:in 'connect'\napp/b.rb:2:in 'publish'",
    shared_frames: 57,
  },
];

module("Integration | Component | exception-chain", function (hooks) {
  setupRenderingTest(hooks);

  test("shows each exception with the frames it does not share", async function (assert) {
    this.set("exceptions", EXCEPTIONS);
    await render(hbs`<ExceptionChain @exceptions={{this.exceptions}} />`);

    assert.deepEqual(
      findAll(".exception-title").map((title) => title.innerText),
      [
        "PublishError: could not publish",
        "Caused by ConnectionLost: connection lost\n<b>line 2</b>",
      ]
    );
    assert.dom(".backtrace-line").exists({ count: 2 });
    assert.dom(".exception-shared-frames").exists({ count: 1 });
    assert
      .dom(".exception-shared-frames")
      .hasText("then the same 57 lines as PublishError");
  });

  test("does not mention shared lines when there are none", async function (assert) {
    this.set("exceptions", [{ ...EXCEPTIONS[1], shared_frames: 0 }]);
    await render(hbs`<ExceptionChain @exceptions={{this.exceptions}} />`);

    assert.dom(".exception-shared-frames").doesNotExist();
  });

  test("message-info shows exceptions above the backtrace", async function (assert) {
    this.set(
      "message",
      Message.create({
        message: "failed",
        backtrace: "app/c.rb:3:in 'run'",
        exceptions: EXCEPTIONS,
      })
    );
    await render(hbs`<MessageInfo @currentMessage={{this.message}} />`);

    assert.dom(".content.backtrace.active .exception").exists({ count: 2 });
    assert
      .dom(".exception + .exception + .exceptions-backtrace-title")
      .hasText("Backtrace of PublishError");
  });

  test("names the log call when the message has a backtrace of its own", async function (assert) {
    this.set(
      "message",
      Message.create({
        message: "failed",
        backtrace: "app/c.rb:3:in 'run'",
        exceptions: [EXCEPTIONS[1]],
      })
    );
    await render(hbs`<MessageInfo @currentMessage={{this.message}} />`);

    assert.dom(".exceptions-backtrace-title").hasText("Logged from");
    assert
      .dom(".exception-shared-frames")
      .hasText("then the same 57 lines as the log call below");
  });

  test("message-info is unchanged for messages without exceptions", async function (assert) {
    this.set(
      "message",
      Message.create({ message: "failed", backtrace: "app/c.rb:3:in 'run'" })
    );
    await render(hbs`<MessageInfo @currentMessage={{this.message}} />`);

    assert.dom(".content.backtrace").hasText("app/c.rb:3:in 'run'");
    assert.dom(".exception").doesNotExist();
  });
});
