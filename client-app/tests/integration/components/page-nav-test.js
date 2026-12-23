import { module, test } from "qunit";
import { setupRenderingTest } from "ember-qunit";
import { click, findAll, render, select } from "@ember/test-helpers";
import { hbs } from "ember-cli-htmlbars";

module("Integration | Component | page-nav", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(async function () {
    this.setProperties({
      list: ["c", "b", "a"],
      position: 0,
      describe: (item) => item,
      navigate: (position) => this.set("position", position),
    });
    await render(hbs`<PageNav
      @noun="event"
      @list={{this.list}}
      @position={{this.position}}
      @describe={{this.describe}}
      @navigate={{this.navigate}}
    />`);
  });

  function disabledButtons() {
    return findAll("button:disabled").map((button) => button.title);
  }

  test("moves between the latest and the oldest item", async function (assert) {
    assert.dom("option:checked").hasText("1 of 3 · c");
    assert.deepEqual(disabledButtons(), ["Latest event", "Newer event"]);

    await click("[title='Older event']");
    assert.dom("option:checked").hasText("2 of 3 · b");
    assert.deepEqual(disabledButtons(), []);

    await click("[title='Oldest event']");
    assert.dom("option:checked").hasText("3 of 3 · a");
    assert.deepEqual(disabledButtons(), ["Older event", "Oldest event"]);

    await click("[title='Newer event']");
    assert.dom("option:checked").hasText("2 of 3 · b");

    await click("[title='Latest event']");
    assert.dom("option:checked").hasText("1 of 3 · c");
  });

  test("jumps to the selected item", async function (assert) {
    await select("select", "2");
    assert.strictEqual(this.position, 2);

    await click("[title='Newer event']");
    assert.dom("option:checked").hasText("2 of 3 · b");
  });
});
