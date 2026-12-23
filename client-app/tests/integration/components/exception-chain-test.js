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
    omitted_frames: 57,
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
    assert.dom(".exception-omitted-frames").exists({ count: 1 });
    assert
      .dom(".exception-omitted-frames")
      .hasText("… 57 more lines");
  });

  test("does not mention omitted lines when there are none", async function (assert) {
    this.set("exceptions", [{ ...EXCEPTIONS[1], omitted_frames: 0 }]);
    await render(hbs`<ExceptionChain @exceptions={{this.exceptions}} />`);

    assert.dom(".exception-omitted-frames").doesNotExist();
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
      .hasText("Backtrace");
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
