import Component from "@glimmer/component";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { tracked } from "@glimmer/tracking";
import { modifier } from "ember-modifier";
import { summarizeEvents } from "client-app/lib/event-tags";

const VISIBLE_VALUES = 3;

const share = modifier((element, [percent]) => {
  element.style.setProperty("--share", `${percent}%`);
});

export default class EventTags extends Component {
  @tracked expanded = [];

  get tags() {
    return summarizeEvents(this.args.events).map((tag) => {
      const current = [this.args.current?.[tag.key]].flat().map(String);
      const values = (
        this.expanded.includes(tag.key)
          ? tag.values
          : tag.values.slice(0, VISIBLE_VALUES)
      ).map((item) => ({ ...item, isCurrent: current.includes(item.value) }));
      return { ...tag, values, hidden: tag.values.length - values.length };
    });
  }

  @action
  expand(key) {
    this.expanded = [...this.expanded, key];
  }

  <template>
    <dl class="event-tags" ...attributes>
      {{#each this.tags key="key" as |tag|}}
        <div class="event-tag">
          <dt title={{tag.label}}>{{tag.label}}</dt>
          <dd>
            {{#each tag.values key="value" as |item|}}
              <button
                class="event-tag-value {{if item.isCurrent 'current'}}"
                type="button"
                title="Show the latest event with {{item.value}}"
                {{share item.percent}}
                {{on "click" (fn @navigate item.position)}}
              ><span class="event-tag-text">{{item.value}}</span>
                <span class="event-tag-percent">{{item.percent}}%</span></button>
            {{/each}}
            {{#if tag.hidden}}
              <button
                class="event-tag-more link-btn"
                type="button"
                {{on "click" (fn this.expand tag.key)}}
              >{{tag.hidden}} more</button>
            {{/if}}
          </dd>
        </div>
      {{/each}}
    </dl>
  </template>
}
