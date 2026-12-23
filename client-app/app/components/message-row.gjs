import Component from "@glimmer/component";
import { on } from "@ember/modifier";
import FaIcon from "@fortawesome/ember-fontawesome/components/fa-icon";
import TimeFormatter from "client-app/components/time-formatter";

export default class MessageRow extends Component {
  get lines() {
    const [firstLine, ...rest] = (this.args.model.displayMessage || "")
      .trim()
      .split("\n");
    return { first: firstLine, rest: rest.join(" ") };
  }

  <template>
    <div
      class="message-row {{@model.rowClass}} {{if @model.selected 'selected'}}"
      role="button"
      {{on "click" @selectRow}}
      ...attributes
    >
      <div class="severity">
        {{#if @model.glyph}}
          <FaIcon
            @icon={{@model.glyph}}
            @prefix={{@model.prefix}}
            class={{@model.klass}}
          />
        {{/if}}
      </div>

      <div class="message-body">
        {{this.lines.first}}
        {{#if this.lines.rest}}
          <span class="message-rest">{{this.lines.rest}}</span>
        {{/if}}
      </div>

      {{#if @model.showCount}}
        <div
          class="count"
          title="{{@model.count}} {{if @model.group 'messages' 'events'}}"
        >{{@model.count}}</div>
      {{/if}}

      {{#if @model.protected}}
        <div
          class="protected"
          title="message is protected, clearing will not remove it"
        >
          <FaIcon @icon="lock" />
        </div>
      {{/if}}

      <div class="time">
        <TimeFormatter @timestamp={{@model.timestamp}} />
      </div>
    </div>
  </template>
}
