import Component from "@glimmer/component";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { tracked } from "@glimmer/tracking";
import moment from "moment";
import Preload from "client-app/lib/preload";

const MAX_VISIBLE_ITEMS = 3;

function toText(value) {
  return typeof value === "string" ? value : JSON.stringify(value);
}

export default class EnvTable extends Component {
  @tracked expanded = [];

  get rows() {
    const rows = Object.entries(this.args.event).map(([key, value]) =>
      this.toRow(key, value)
    );
    return [
      ...rows.filter((row) => !row.nested),
      ...rows.filter((row) => row.nested),
    ];
  }

  toRow(key, value) {
    if (key === "time" && typeof value === "number" && !this.args.isNested) {
      const time = moment(value);
      return {
        key,
        text: time.format("D MMM YYYY, h:mm:ss a"),
        title: time.format(),
      };
    }

    if (Array.isArray(value) && value.length > 0) {
      const items = value.map(toText);
      return this.isFolded(key, items)
        ? { key, text: items[0], more: items.length - 1 }
        : { key, text: items.join(", ") };
    }

    const isHash = typeof value === "object" && value !== null;
    return isHash && Object.keys(value).length > 0
      ? { key, nested: value }
      : { key, text: toText(value) };
  }

  isFolded(key, items) {
    return (
      items.length > MAX_VISIBLE_ITEMS &&
      !this.args.isNested &&
      !this.expanded.includes(key) &&
      (Preload.get("env_expandable_keys") || []).includes(key)
    );
  }

  @action
  expand(key) {
    this.expanded = [...this.expanded, key];
  }

  <template>
    <table class="env-table" ...attributes>
      <tbody>
        {{#each this.rows key="key" as |row|}}
          <tr title={{row.title}}>
            <th scope="row">{{row.key}}</th>
            <td>
              {{~#if row.nested~}}
                <EnvTable @event={{row.nested}} @isNested={{true}} />
              {{~else~}}
                {{row.text}}
              {{~/if~}}
              {{~#if row.more~}}
                ,
                <button
                  class="link-btn expand-list"
                  type="button"
                  {{on "click" (fn this.expand row.key)}}
                >{{row.more}} more</button>
              {{~/if~}}
            </td>
          </tr>
        {{/each}}
      </tbody>
    </table>
  </template>
}
