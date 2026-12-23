import { render, settled } from "@ember/test-helpers";
import { setupRenderingTest } from "ember-qunit";
import { hbs } from "ember-cli-htmlbars";
import { module, test } from "qunit";
import Group from "client-app/models/group";
import Message from "client-app/models/message";

module("Integration | Component | message-row", function (hooks) {
  setupRenderingTest(hooks);

  test("a grouped row uses its first message as the title", async function (assert) {
    this.set(
      "group",
      Group.create({
        group: true,
        regex: "/Unicode payload/",
        count: 3,
        messages: [
          { message: "Unicode payload failed: café ☕", severity: 2 },
          { message: "Unicode payload failed: façade", severity: 2 },
        ],
      })
    );

    this.set("selectRow", () => {});
    await render(
      hbs`<MessageRow @model={{this.group}} @selectRow={{this.selectRow}} />`
    );

    assert
      .dom(".message-body")
      .hasText("Unicode payload failed: café ☕");
    assert.dom(".count").hasText("3");
    assert.dom(".count").hasAttribute("title", "3 messages");
  });

  test("tells the first line of a message from the others", async function (assert) {
    this.set("selectRow", () => {});
    this.set(
      "message",
      Message.create({
        message: "\nNoMethodError (<b>oops</b>)\n\napp/a.rb:1\napp/b.rb:2",
        count: 60,
        severity: 4,
      })
    );
    await render(
      hbs`<MessageRow @model={{this.message}} @selectRow={{this.selectRow}} />`
    );

    assert
      .dom(".message-body")
      .hasText("NoMethodError (<b>oops</b>) app/a.rb:1 app/b.rb:2");
    assert.dom(".message-rest").hasText("app/a.rb:1 app/b.rb:2");
    assert.dom(".count").hasAttribute("title", "60 events");
    assert.dom(".protected").doesNotExist();

    this.message.set("protected", true);
    await settled();
    assert.dom(".protected svg").exists();

    this.set("message", Message.create({ message: "one line", count: 1 }));
    await settled();
    assert.dom(".message-body").hasText("one line");
    assert.dom(".message-rest").doesNotExist();
    assert.dom(".count").doesNotExist();
  });
});
