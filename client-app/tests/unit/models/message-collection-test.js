import { module, test } from "qunit";
import { settled } from "@ember/test-helpers";
import sinon from "sinon";
import Group from "client-app/models/group";
import Message from "client-app/models/message";
import MessageCollection from "client-app/models/message-collection";

module("Unit | Model | message collection", function () {
  test("showMoreBefore sends known grouping patterns", async function (assert) {
    const collection = MessageCollection.create();
    collection.rows.addObjects([
      { key: "first" },
      { group: true, regex: "/timeout/", row_id: "group-1" },
      { group: true, regex: "/database/", row_id: "group-2" },
    ]);
    const load = sinon.stub(collection, "load").resolves({ messages: [] });

    await collection.showMoreBefore();

    assert.deepEqual(load.firstCall.args, [
      {
        before: "first",
        knownGroups: ["/timeout/", "/database/"],
      },
    ]);
  });

  test("finds the selected message in a replacement group", function (assert) {
    const currentGroup = Group.create({
      group: true,
      regex: "/timeout/",
      messages: [{ key: "one" }, { key: "two" }],
    });
    const replacementGroup = Group.create({
      group: true,
      regex: "/timeout/",
      messages: [{ key: "one" }, { key: "two" }],
    });
    const collection = MessageCollection.create({
      currentRow: currentGroup,
      currentGroupedMessagesPosition: 1,
    });

    assert.strictEqual(collection.findEquivalentMessageIndex(replacementGroup), 1);
  });

  function deferEnv(message) {
    let resolve;
    sinon.stub(message, "loadEnv").returns(new Promise((r) => (resolve = r)));
    return resolve;
  }

  test("keeps the viewed event when the message occurs again", async function (assert) {
    const event = (time) => ({ time });
    const old = Message.create({ key: "a", env: [event(2), event(1)] });
    const updated = Message.create({ key: "a" });
    const collection = MessageCollection.create();
    collection.selectRow(old);
    collection.envChanged(1);

    const resolve = deferEnv(updated);
    collection.selectRow(updated);
    assert.deepEqual(
      updated.events,
      [event(2), event(1)],
      "the known events stay while the new ones load"
    );

    resolve([event(3), event(2), event(1)]);
    await settled();
    assert.strictEqual(collection.currentEnvPosition, 2);
    assert.deepEqual(updated.events[2], event(1));
  });

  test("keeps the viewed event and the matching events during a search", async function (assert) {
    const event = (time) => ({ time });
    const old = Message.create({ key: "a", env: [event(3), event(2), event(1)] });
    const matching = [event(4), event(3), event(2), event(1)];
    const updated = Message.create({ key: "a", env: matching });
    const loadEnv = sinon.stub(updated, "loadEnv").resolves([]);
    const collection = MessageCollection.create();
    collection.selectRow(old);
    collection.envChanged(1);

    collection.selectRow(updated);
    await settled();

    assert.true(loadEnv.notCalled, "the server already sent the matching events");
    assert.deepEqual(updated.events, matching);
    assert.deepEqual(updated.events[collection.currentEnvPosition], event(2));
  });

  test("starts at the latest event of another message", function (assert) {
    const collection = MessageCollection.create();
    collection.selectRow(Message.create({ key: "a", env: [{ a: 1 }, { a: 2 }] }));
    collection.envChanged(1);
    collection.selectRow(Message.create({ key: "b", env: [{ b: 1 }, { b: 2 }] }));

    assert.strictEqual(collection.currentEnvPosition, 0);
  });

  test("stops loading when moving on to a message that is already loaded", async function (assert) {
    const group = Group.create({
      group: true,
      regex: "/timeout/",
      messages: [{ key: "one" }, { key: "two", env: {} }],
    });
    const collection = MessageCollection.create();
    const resolve = deferEnv(group.messages[0]);
    collection.selectRow(group);
    assert.true(collection.loadingEnv);

    collection.groupedMessageChanged(1);
    assert.false(collection.loadingEnv);

    resolve({ a: 1 });
    await settled();
    assert.deepEqual(group.messages[0].env, { a: 1 });
    assert.false(collection.loadingEnv);
  });
});
