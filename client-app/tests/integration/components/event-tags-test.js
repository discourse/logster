import { module, test } from "qunit";
import { setupRenderingTest } from "ember-qunit";
import { click, findAll, render } from "@ember/test-helpers";
import { hbs } from "ember-cli-htmlbars";
import { mutatePreload, uninitialize } from "client-app/lib/preload";

const EVENTS = [
  { hostname: "web-1", REQUEST_URI: "/d", time: 4 },
  { hostname: "web-2", REQUEST_URI: "/c", time: 3 },
  { hostname: "web-2", REQUEST_URI: "/b", time: 2, db: ["one", "two"] },
  { hostname: "web-2", REQUEST_URI: "/a", time: 1, db: "two" },
];

function tags() {
  return Object.fromEntries(
    findAll(".event-tag").map((tag) => [
      tag.querySelector("dt").textContent,
      Array.from(tag.querySelectorAll("button"), (button) =>
        button.textContent.trim().replace(/\s+/g, " ")
      ),
    ])
  );
}

module("Integration | Component | event-tags", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    mutatePreload("env_expandable_keys", ["hostname", "db"]);
    this.setProperties({
      events: EVENTS,
      navigate: (position) => this.set("position", position),
    });
  });

  hooks.afterEach(() => uninitialize());

  test("shows how often each value occurs, the most frequent first", async function (assert) {
    await render(
      hbs`<EventTags @events={{this.events}} @navigate={{this.navigate}} />`
    );

    assert.deepEqual(tags(), {
      Server: ["web-2 75%", "web-1 25%"],
      URL: ["/d 25%", "/c 25%", "/b 25%", "1 more"],
      db: ["two 50%", "one 25%"],
    });

    await click(".event-tag-more");
    assert.deepEqual(tags().URL, ["/d 25%", "/c 25%", "/b 25%", "/a 25%"]);
  });

  test("highlights the values of the current event", async function (assert) {
    this.set("current", EVENTS[2]);
    await render(
      hbs`<EventTags @events={{this.events}} @current={{this.current}} @navigate={{this.navigate}} />`
    );

    assert.deepEqual(
      findAll(".event-tag-value.current .event-tag-text").map(
        (value) => value.textContent
      ),
      ["web-2", "/b", "two", "one"]
    );
  });

  test("opens the latest event with a value", async function (assert) {
    await render(
      hbs`<EventTags @events={{this.events}} @navigate={{this.navigate}} />`
    );

    await click("[title='Show the latest event with web-2']");
    assert.strictEqual(this.position, 1);
  });
});
