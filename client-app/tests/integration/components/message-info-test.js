import { module, test } from "qunit";
import { setupRenderingTest } from "ember-qunit";
import {
  click,
  find,
  findAll,
  render,
  select,
  settled,
} from "@ember/test-helpers";
import { hbs } from "ember-cli-htmlbars";
import Group from "client-app/models/group";
import Message from "client-app/models/message";
import { mutatePreload, uninitialize } from "client-app/lib/preload";
import sinon from "sinon";

const backtrace = "test backtrace:26";
const messageTitle = "This Is Title";

const message = Message.create({
  backtrace,
  message: messageTitle,
  env: { c: "cc", d: "dd" },
});

module("Integration | Component | message-info", function (hooks) {
  setupRenderingTest(hooks);

  hooks.afterEach(() => uninitialize());

  test("shows the error, its backtrace and the environment together", async function (assert) {
    this.set("message", message);
    await render(hbs`<MessageInfo @currentMessage={{this.message}} />`);

    assert.dom(".message-title").hasText(messageTitle);
    assert.dom(".message-text").doesNotExist("the title is not repeated");
    assert.dom(".message-backtrace").hasText(`Backtrace ${backtrace}`);
    assert.dom(".event-env .env-table tr").exists({ count: 2 });
    assert.dom(".event-env .env-table tr").hasText("c cc");
    assert.dom(".nav-select").doesNotExist("there is a single event");
    assert.dom(".event-tags").doesNotExist();
    assert.dom(".message-count").doesNotExist();
    assert.dom(".group-bar").doesNotExist();
  });

  test("keeps the parts of the message that the title and backtrace do not show", async function (assert) {
    const longLine = "x".repeat(300);
    this.set(
      "message",
      Message.create({ backtrace, message: `RuntimeError (boom)\n${backtrace}` })
    );
    await render(hbs`<MessageInfo @currentMessage={{this.message}} />`);
    assert.dom(".message-title").hasText("RuntimeError (boom)");
    assert.dom(".message-text").doesNotExist();

    this.set("message", Message.create({ backtrace, message: "one\ntwo" }));
    await settled();
    assert.dom(".message-text pre").hasText("one two");

    this.set("message", Message.create({ backtrace, message: longLine }));
    await settled();
    assert.dom(".message-title").hasText(`${"x".repeat(200)}…`);
    assert.dom(".message-text pre").hasText(longLine);
  });

  test("says when a message has no backtrace", async function (assert) {
    this.set("message", Message.create({ message: messageTitle, backtrace: "" }));
    await render(hbs`<MessageInfo @currentMessage={{this.message}} />`);

    assert.dom(".message-title").hasText(messageTitle);
    assert
      .dom(".message-backtrace .placeholder")
      .hasText("No backtrace was stored for this message.");
  });

  test("browses the events of a message", async function (assert) {
    this.setProperties({
      message: Message.create({
        backtrace,
        message: messageTitle,
        count: 7,
        first_timestamp: 1,
        timestamp: 3,
        env: [
          {
            hostname: "web-1",
            HTTP_HOST: "forum.example.com",
            REQUEST_METHOD: "GET",
            REQUEST_URI: "/new",
          },
          { hostname: "web-2", REQUEST_METHOD: "POST", REQUEST_URI: "/old" },
        ],
      }),
      position: 0,
      navigate: (position) => this.set("position", position),
    });
    await render(hbs`<MessageInfo
      @currentMessage={{this.message}}
      @currentEnvPosition={{this.position}}
      @envChangedAction={{this.navigate}}
    />`);

    assert.dom(".message-count").hasText("7 events");
    assert.dom(".event-breakdown h3").hasText("In the latest 2 events");
    assert.dom(".nav-select option:checked").hasText("1 of 2 · GET /new");
    assert.dom(".request-method").hasText("GET");
    assert.dom(".request-url").hasText("forum.example.com/new");

    await click("[title='Older event']");
    assert.dom(".request-method").hasText("POST");
    assert.dom(".request-url").hasText("/old");
    assert.dom(".event-tag-value.current").hasText("web-2 50%");
    assert.dom(".event-env").includesText("web-2");

    await click("[title='Show the latest event with web-1']");
    assert.dom(".request-method").hasText("GET");
    assert.dom(".request-url").hasText("forum.example.com/new");
  });

  test("browses the messages of a grouping pattern", async function (assert) {
    const group = Group.create({
      group: true,
      regex: "/timeout/",
      messages: [
        { key: "b", message: "timeout b", backtrace, env: {} },
        { key: "a", message: "timeout a", backtrace, env: {} },
      ],
    });
    this.setProperties({
      group,
      message: group.messages[0],
      position: 0,
      navigate: (position) =>
        this.setProperties({ position, message: group.messages[position] }),
    });
    await render(hbs`<MessageInfo
      @currentRow={{this.group}}
      @currentMessage={{this.message}}
      @currentGroupPosition={{this.position}}
      @groupedMessageChangedAction={{this.navigate}}
    />`);

    assert.dom(".group-pattern").hasText("Grouped by /timeout/");
    assert.dom(".message-title").hasText("timeout b");

    await select(".group-bar select", "1");
    assert.dom(".message-title").hasText("timeout a");
  });

  test("tells a message without env from one that is loading", async function (assert) {
    this.setProperties({
      message: Message.create({ backtrace, message: messageTitle }),
      loading: true,
    });
    await render(
      hbs`<MessageInfo @currentMessage={{this.message}} @loadingEnv={{this.loading}} />`
    );
    assert.dom(".event-env p").hasText("Loading…");

    this.set("loading", false);
    assert.dom(".event-env p").hasText("No environment was stored for this message.");
  });

  test("moves the actions into a menu on small screens", async function (assert) {
    this.setProperties({ message, actionsInMenu: true });
    await render(hbs`<MessageInfo
      @currentMessage={{this.message}}
      @showShare={{true}}
      @actionsInMenu={{this.actionsInMenu}}
    />`);

    assert.dom(".message-actions button").exists({ count: 2 });
    assert.dom(".message-actions button.share").exists();

    await click(".message-actions button.expand");
    assert.dom(".actions-menu button").exists({ count: 3 });
    assert.dom(".actions-menu button.remove").exists();
    assert.dom(".actions-menu button.protect").exists();

    this.set("actionsInMenu", false);
    assert.dom(".message-actions button.expand").doesNotExist();
    assert.dom(".message-actions button").exists({ count: 4 });
  });

  test("opens the menu upwards when there is no room below", async function (assert) {
    this.set("message", message);
    await render(
      hbs`<MessageInfo @currentMessage={{this.message}} @actionsInMenu={{true}} />`
    );
    const button = find(".message-actions button.expand");

    button.click();
    await settled();
    assert.dom(".actions-menu").doesNotHaveClass("opens-up");
    button.click();
    await settled();

    find(".message-info").style.marginTop = `${window.innerHeight * 2}px`;
    button.click();
    await settled();
    assert.dom(".actions-menu").hasClass("opens-up");
  });

  test("shows the severity", async function (assert) {
    this.set("message", Message.create({ message: messageTitle, severity: 2 }));
    await render(hbs`<MessageInfo @currentMessage={{this.message}} />`);
    assert.dom(".severity-badge").hasText("Warning");

    this.set("message", Message.create({ message: messageTitle, severity: 5 }));
    assert.dom(".severity-badge").doesNotExist("the severity is unknown");
  });

  test("offers to solve when an event has an application version", async function (assert) {
    const target = Message.create({ backtrace, message: messageTitle, env: {} });
    this.set("message", target);
    await render(hbs`<MessageInfo @currentMessage={{this.message}} />`);
    assert.dom("button.solve").doesNotExist();

    target.set("env", [{ hostname: "a" }, { application_version: "abc" }]);
    await settled();
    assert.dom("button.solve").exists();
  });

  test("protect and unprotect update the available action immediately", async function (assert) {
    const currentMessage = Message.create({
      backtrace,
      message: messageTitle,
      env: {},
      protected: false,
    });
    const protect = sinon
      .stub(currentMessage, "protect")
      .callsFake(() => currentMessage.set("protected", true));
    const unprotect = sinon
      .stub(currentMessage, "unprotect")
      .callsFake(() => currentMessage.set("protected", false));
    this.setProperties({ currentMessage, noop: () => {} });

    await render(
      hbs`<MessageInfo
        @currentMessage={{this.currentMessage}}
        @removeMessage={{this.noop}}
        @solveMessage={{this.noop}}
        @actionsInMenu={{false}}
      />`
    );

    assert.dom("button.protect").exists();
    await click("button.protect");
    assert.true(protect.calledOnce);
    assert.dom("button.protect").doesNotExist();
    assert.dom("button.unprotect").exists("the action changes without selecting another row");

    await click("button.unprotect");
    assert.true(unprotect.calledOnce);
    assert.dom("button.unprotect").doesNotExist();
    assert.dom("button.protect").exists("the action changes back immediately");
  });

  test("failed protection requests restore the model and row", async function (assert) {
    const currentMessage = Message.create({
      backtrace,
      message: messageTitle,
      env: {},
      protected: false,
    });
    sinon.stub(currentMessage, "protect").callsFake(async () => {
      currentMessage.set("protected", true);
      throw new Error("request failed");
    });
    this.setProperties({ currentMessage, noop: () => {} });

    await render(
      hbs`<MessageInfo
        @currentMessage={{this.currentMessage}}
        @removeMessage={{this.noop}}
        @solveMessage={{this.noop}}
        @actionsInMenu={{false}}
      />
      <MessageRow @model={{this.currentMessage}} @selectRow={{this.noop}} />`
    );

    await click("button.protect");

    assert.false(currentMessage.protected, "the model returns to its previous state");
    assert.dom("button.protect").exists("the action returns to its previous state");
    assert.dom(".message-row .protected svg").doesNotExist("the row does not show a lock");
  });

  test("copy reports success to the user", async function (assert) {
    const originalClipboard = Object.getOwnPropertyDescriptor(
      navigator,
      "clipboard"
    );
    const writeText = sinon.stub();
    writeText.onFirstCall().resolves();
    writeText.onSecondCall().rejects(new Error("permission denied"));
    Object.defineProperty(navigator, "clipboard", {
      configurable: true,
      value: { writeText },
    });

    const currentMessage = Message.create({
      backtrace,
      message: messageTitle,
      env: { HTTP_HOST: "forum.example.com" },
      exceptions: [
        { class: "PublishError", message: "could not publish" },
        { class: "ConnectionLost", message: "gone", backtrace: "a.rb:1" },
      ],
    });
    this.setProperties({ currentMessage, noop: () => {} });

    try {
      await render(
        hbs`<MessageInfo
          @currentMessage={{this.currentMessage}}
          @removeMessage={{this.noop}}
          @solveMessage={{this.noop}}
          @actionsInMenu={{false}}
        />`
      );
      await click("button.copy");

      assert.true(writeText.calledOnce);
      assert.strictEqual(
        writeText.firstCall.args[0],
        [
          `Message\n\n${messageTitle}`,
          "Exceptions\n\nPublishError: could not publish",
          "Caused by ConnectionLost: gone\na.rb:1",
          `Backtrace of PublishError\n\n${backtrace}`,
          "Env\n\nHTTP HOSTS: forum.example.com",
        ].join("\n\n")
      );
      assert.dom("button.copy").hasText("Copied!");
      assert.dom("button.copy").hasClass("copied");

      await click("button.copy");
      assert.true(writeText.calledTwice);
      assert.dom("button.copy").hasText("Copy failed");
      assert.dom("button.copy").hasClass("copy-failed");
    } finally {
      if (originalClipboard) {
        Object.defineProperty(navigator, "clipboard", originalClipboard);
      } else {
        delete navigator.clipboard;
      }
    }
  });

  test("protecting a message swaps the buttons", async function (assert) {
    const target = Message.create({ backtrace, message: messageTitle, env: {} });
    this.set("message", target);
    await render(
      hbs`<MessageInfo @currentMessage={{this.message}} @actionsInMenu={{false}} />`
    );

    const buttons = () =>
      findAll(".message-actions button").map((b) => b.className.split(" ")[0]);
    assert.deepEqual(buttons(), ["remove", "protect", "copy"]);

    target.set("protected", true);
    await settled();
    assert.deepEqual(buttons(), ["unprotect", "copy"], "protect swaps in unprotect");

    target.set("protected", false);
    await settled();
    assert.deepEqual(buttons(), ["remove", "protect", "copy"], "and back again");
  });

  test("the solve button waits for env to arrive", async function (assert) {
    mutatePreload("application_version", null);
    const target = Message.create({ backtrace, message: messageTitle });
    this.set("message", target);
    await render(
      hbs`<MessageInfo @currentMessage={{this.message}} @actionsInMenu={{false}} />`
    );

    assert
      .dom(".message-actions button.solve")
      .doesNotExist("hidden while env is still loading");

    target.set("env", { application_version: "abc123" });
    await settled();
    assert
      .dom(".message-actions button.solve")
      .exists("shown once env arrives with an application version");

    target.set("env", { HTTP_HOST: "example.com" });
    await settled();
    assert
      .dom(".message-actions button.solve")
      .doesNotExist("hidden again when env has no application version");
  });
});
