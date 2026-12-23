import Component from "@glimmer/component";
import { eq, fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import FaIcon from "@fortawesome/ember-fontawesome/components/fa-icon";

// Browses a list that is sorted from the latest to the oldest item.
export default class PageNav extends Component {
  get last() {
    return this.args.list.length - 1;
  }

  get atLatest() {
    return this.args.position === 0;
  }

  get atOldest() {
    return this.args.position === this.last;
  }

  get newer() {
    return this.args.position - 1;
  }

  get older() {
    return this.args.position + 1;
  }

  get options() {
    const { list, describe } = this.args;
    return list.map((item, index) =>
      [`${index + 1} of ${list.length}`, describe?.(item)]
        .filter(Boolean)
        .join(" · ")
    );
  }

  @action
  select(event) {
    this.args.navigate(Number(event.target.value));
  }

  <template>
    <div class="nav-controls" ...attributes>
      <button
        disabled={{this.atLatest}}
        class="nav-btn"
        type="button"
        title="Latest {{@noun}}"
        aria-label="Latest {{@noun}}"
        {{on "click" (fn @navigate 0)}}
      >
        <FaIcon @icon="angles-left" />
      </button>

      <button
        disabled={{this.atLatest}}
        class="nav-btn"
        type="button"
        title="Newer {{@noun}}"
        aria-label="Newer {{@noun}}"
        {{on "click" (fn @navigate this.newer)}}
      >
        <FaIcon @icon="angle-left" />
      </button>

      <select
        class="nav-select"
        aria-label="Select {{@noun}}"
        {{on "change" this.select}}
      >
        {{#each this.options as |label index|}}
          <option value={{index}} selected={{eq index @position}}>{{label}}</option>
        {{/each}}
      </select>

      <button
        disabled={{this.atOldest}}
        class="nav-btn"
        type="button"
        title="Older {{@noun}}"
        aria-label="Older {{@noun}}"
        {{on "click" (fn @navigate this.older)}}
      >
        <FaIcon @icon="angle-right" />
      </button>

      <button
        disabled={{this.atOldest}}
        class="nav-btn"
        type="button"
        title="Oldest {{@noun}}"
        aria-label="Oldest {{@noun}}"
        {{on "click" (fn @navigate this.last)}}
      >
        <FaIcon @icon="angles-right" />
      </button>
    </div>
  </template>
}
