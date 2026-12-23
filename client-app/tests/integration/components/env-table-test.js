import { module, test } from "qunit";
import { setupRenderingTest } from "ember-qunit";
import { click, findAll, render } from "@ember/test-helpers";
import { hbs } from "ember-cli-htmlbars";
import { mutatePreload, uninitialize } from "client-app/lib/preload";

function rows() {
  return findAll(".env-table tr").map((row) =>
    Array.from(row.children, (cell) => cell.textContent.trim().replace(/\s+/g, " ")).join(": ")
  );
}

module("Integration | Component | env-table", function (hooks) {
  setupRenderingTest(hooks);

  hooks.afterEach(() => uninitialize());

  test("lists the values of an event", async function (assert) {
    this.set("event", {
      hostname: "web-1",
      time: new Date("2010-01-01T01:00:00").getTime(),
    });
    await render(hbs`<EnvTable @event={{this.event}} />`);

    assert.deepEqual(rows(), [
      "hostname: web-1",
      "time: 1 Jan 2010, 1:00:00 am",
    ]);
  });

  test("shows values of any type", async function (assert) {
    this.set("event", {
      params: { page: "2", time: 5, user: { id: 1 } },
      html: "<b>bold</b>",
      nothing: null,
      no: false,
      empty: {},
      none: [],
      list: [1, null, { a: 1 }],
    });
    await render(hbs`<EnvTable @event={{this.event}} />`);

    assert.deepEqual(rows(), [
      "html: <b>bold</b>",
      "nothing: null",
      "no: false",
      "empty: {}",
      "none: []",
      'list: 1, null, {"a":1}',
      "params: page 2 time 5 user id 1",
      "page: 2",
      "time: 5",
      "user: id 1",
      "id: 1",
    ]);
  });

  test("expands long lists of the configured keys", async function (assert) {
    mutatePreload("env_expandable_keys", ["databases", "short"]);
    this.set("event", {
      databases: ["one", "two", "three", "four"],
      short: ["one", "two"],
      other: ["one", "two", "three", "four"],
    });
    await render(hbs`<EnvTable @event={{this.event}} />`);

    assert.deepEqual(rows(), [
      "databases: one, 3 more",
      "short: one, two",
      "other: one, two, three, four",
    ]);

    await click(".expand-list");
    assert.strictEqual(rows()[0], "databases: one, two, three, four");
  });
});
