import Component from "@glimmer/component";
import { registerDestructor } from "@ember/destroyable";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { tracked } from "@glimmer/tracking";
import { modifier } from "ember-modifier";
import FaIcon from "@fortawesome/ember-fontawesome/components/fa-icon";
import ActionsMenu from "client-app/components/actions-menu";
import EnvTable from "client-app/components/env-table";
import EventTags from "client-app/components/event-tags";
import MessageBacktrace from "client-app/components/message-backtrace";
import PageNav from "client-app/components/page-nav";
import TimeFormatter from "client-app/components/time-formatter";
import Preload from "client-app/lib/preload";
import { formatTime } from "client-app/lib/utilities";

// Starts at the top for another message, but stays in place when the same
// message is updated or when browsing its events.
const scrollToTop = modifier((element, [key]) => {
  if (element.dataset.message !== String(key)) {
    element.dataset.message = key;
    for (const panel of [element, ...element.children]) {
      panel.scrollTop = 0;
    }
  }
});

const SEVERITIES = ["Debug", "Info", "Warning", "Error", "Fatal"];

function describeEvent({ time, REQUEST_METHOD, REQUEST_URI }) {
  const request = [REQUEST_METHOD, REQUEST_URI].filter(Boolean).join(" ");
  return [time && formatTime(time), request].filter(Boolean).join(" · ");
}

function describeMessage(message) {
  return message.title;
}

function formatExceptions(exceptions) {
  return exceptions
    .map((exception, index) =>
      [
        `${index ? "Caused by " : ""}${exception.class}: ${exception.message}`,
        exception.backtrace,
      ]
        .filter(Boolean)
        .join("\n")
    )
    .join("\n\n");
}

export default class MessageInfo extends Component {
  @tracked copyState = "idle";
  @tracked protectionOverrides = new Map();
  copyResetTimer = null;

  constructor() {
    super(...arguments);
    registerDestructor(this, () => clearTimeout(this.copyResetTimer));
  }

  get isProtected() {
    const message = this.args.currentMessage;
    return this.protectionOverrides.has(message)
      ? this.protectionOverrides.get(message)
      : Boolean(message.protected);
  }

  get events() {
    return this.args.currentMessage.events;
  }

  get event() {
    return this.events[this.args.currentEnvPosition ?? 0];
  }

  get requestURL() {
    const { HTTP_HOST = "", REQUEST_URI } = this.event ?? {};
    return REQUEST_URI && `${HTTP_HOST}${REQUEST_URI}`;
  }

  get severity() {
    return SEVERITIES[this.args.currentMessage.severity];
  }

  get hasSeveralEvents() {
    return this.events.length > 1;
  }

  get hasOlderEvents() {
    return this.args.currentMessage.count > this.events.length;
  }

  get backtraceTitle() {
    const [exception] = this.args.currentMessage.exceptions || [];
    if (!exception) {
      return "Backtrace";
    }
    // when the first exception has no backtrace, the message's belongs to it
    return exception.backtrace
      ? "Logged from"
      : `Backtrace of ${exception.class}`;
  }

  get showSolveAllButton() {
    return Boolean(this.args.currentRow?.group);
  }

  get showSolveButton() {
    if (this.showSolveAllButton) {
      return false;
    }
    return this.args.currentMessage.env
      ? this.args.currentMessage.canSolve
      : Boolean(Preload.get("application_version"));
  }

  get buttons() {
    const buttons = [];
    const isProtected = this.isProtected;

    if (!isProtected && this.showSolveButton) {
      buttons.push({
        klass: "solve",
        action: this.solve,
        icon: "check-square",
        label: "Solve",
        prefix: "far",
        danger: true,
      });
    }

    if (this.showSolveAllButton) {
      buttons.push({
        klass: "solve-all",
        action: this.solveAll,
        icon: "check-square",
        label: "Solve All",
        prefix: "far",
        danger: true,
      });
    }

    if (isProtected) {
      buttons.push({
        klass: "unprotect",
        action: this.unprotect,
        icon: "unlock",
        prefix: "fas",
        label: "Unprotect",
      });
    } else {
      buttons.push(
        {
          klass: "remove",
          action: this.remove,
          icon: "trash-alt",
          label: "Remove",
          prefix: "far",
          danger: true,
        },
        {
          klass: "protect",
          action: this.protect,
          icon: "lock",
          prefix: "fas",
          label: "Protect",
        }
      );
    }

    const copySucceeded = this.copyState === "copied";
    const copyFailed = this.copyState === "failed";
    buttons.push({
      klass: `copy${copySucceeded ? " copied" : ""}${copyFailed ? " copy-failed" : ""}`,
      action: this.copy,
      icon: copySucceeded ? "check" : copyFailed ? "exclamation-circle" : "copy",
      prefix: copySucceeded || copyFailed ? "fas" : "far",
      label: copySucceeded ? "Copied!" : copyFailed ? "Copy failed" : "Copy",
      live: true,
    });

    return buttons;
  }

  @action
  showEnv(event) {
    event.target
      .closest(".message-info")
      .querySelector(".event-env")
      .scrollIntoView();
  }

  @action
  async copy() {
    const currentMessage = this.args.currentMessage;
    const header = currentMessage.showCount
      ? `Message (${currentMessage.count} copies reported)`
      : "Message";
    const message = `${header}\n\n${currentMessage.message}`;
    const exceptions = currentMessage.exceptions
      ? `Exceptions\n\n${formatExceptions(currentMessage.exceptions)}`
      : "";
    const backtrace = `${this.backtraceTitle}\n\n${currentMessage.backtrace}`;
    const httpHosts = [
      ...new Set(this.events.map((event) => event.HTTP_HOST).filter(Boolean)),
    ].join(", ");
    const envText = httpHosts ? `Env\n\nHTTP HOSTS: ${httpHosts}` : "";
    const text = [message, exceptions, backtrace, envText]
      .filter(Boolean)
      .join("\n\n");

    try {
      await this.writeToClipboard(text);
      this.showCopyStatus("copied");
    } catch {
      this.showCopyStatus("failed");
    }
  }

  async writeToClipboard(text) {
    if (navigator.clipboard?.writeText) {
      await navigator.clipboard.writeText(text);
      return;
    }

    const textarea = document.createElement("textarea");
    document.body.appendChild(textarea);
    textarea.value = text;
    textarea.select();
    const copied = document.execCommand("copy");
    textarea.remove();

    if (!copied) {
      throw new Error("Clipboard copy failed");
    }
  }

  showCopyStatus(state) {
    clearTimeout(this.copyResetTimer);
    this.copyState = state;
    this.copyResetTimer = setTimeout(() => {
      this.copyState = "idle";
      this.copyResetTimer = null;
    }, 2_000);
  }

  setProtectionState(message, isProtected) {
    const overrides = new Map(this.protectionOverrides);
    overrides.set(message, isProtected);
    this.protectionOverrides = overrides;
  }

  clearProtectionState(message) {
    const overrides = new Map(this.protectionOverrides);
    overrides.delete(message);
    this.protectionOverrides = overrides;
  }

  @action
  async protect() {
    const message = this.args.currentMessage;
    const previousState = this.isProtected;
    this.setProtectionState(message, true);

    try {
      await message.protect();
    } catch {
      message.set("protected", previousState);
    } finally {
      this.clearProtectionState(message);
    }
  }

  @action
  async unprotect() {
    const message = this.args.currentMessage;
    const previousState = this.isProtected;
    this.setProtectionState(message, false);

    try {
      await message.unprotect();
    } catch {
      message.set("protected", previousState);
    } finally {
      this.clearProtectionState(message);
    }
  }

  @action
  remove() {
    this.args.removeMessage(this.args.currentMessage);
  }

  @action
  solve() {
    this.args.solveMessage(this.args.currentMessage);
  }

  @action
  solveAll() {
    this.args.currentRow.solveAll();
  }

  @action
  share() {
    window.location.pathname = this.args.currentMessage.shareUrl;
  }

  <template>
    <div class="message-info" ...attributes>
      {{#if @currentMessage}}
        {{#if @currentRow.group}}
          <div class="group-bar">
            <span class="group-pattern">Grouped by
              <code>{{@currentRow.regex}}</code></span>
            <PageNav
              @noun="message"
              @list={{@currentRow.messages}}
              @position={{@currentGroupPosition}}
              @describe={{describeMessage}}
              @navigate={{@groupedMessageChangedAction}}
            />
          </div>
        {{/if}}

        <header class="message-header">
          <div class="message-heading">
            {{#if this.severity}}
              <span class="severity-badge {{@currentMessage.rowClass}}">
                {{~this.severity~}}
              </span>
            {{/if}}
            <h2 class="message-title">{{@currentMessage.title}}</h2>
          </div>

          <div class="message-meta">
            {{#if @currentMessage.showCount}}
              <span class="message-count">{{@currentMessage.count}} events</span>
            {{/if}}
            {{#if @currentMessage.first_timestamp}}
              <span>First seen
                <TimeFormatter
                  @timestamp={{@currentMessage.first_timestamp}}
                /></span>
              <span>Last seen
                <TimeFormatter @timestamp={{@currentMessage.timestamp}} /></span>
            {{else if @currentMessage.timestamp}}
              <TimeFormatter @timestamp={{@currentMessage.timestamp}} />
            {{/if}}
            {{#if @currentMessage.progname}}
              <span class="message-progname">{{@currentMessage.progname}}</span>
            {{/if}}
          </div>

          <div class="message-actions">
            <ActionsMenu
              @actionsInMenu={{@actionsInMenu}}
              @showShare={{@showShare}}
              @share={{this.share}}
            >
              {{#each this.buttons as |actionButton|}}
                <button
                  class="{{actionButton.klass}} btn {{if actionButton.danger 'danger'}}"
                  type="button"
                  title={{actionButton.label}}
                  {{on "click" actionButton.action}}
                >
                  <FaIcon
                    @icon={{actionButton.icon}}
                    @prefix={{actionButton.prefix}}
                  />
                  <span aria-live={{if actionButton.live "polite"}}>
                    {{actionButton.label}}
                  </span>
                </button>
              {{/each}}
            </ActionsMenu>
          </div>
        </header>

        <div class="message-details" {{scrollToTop @currentMessage.key}}>
          <div class="message-error">
            {{#if @currentMessage.details}}
              <section class="message-text">
                <h3>Message</h3>
                <pre>{{@currentMessage.details}}</pre>
              </section>
            {{/if}}

            <MessageBacktrace @message={{@currentMessage}} />
          </div>

          <aside class="message-event">
            <section class="event-current">
              {{#if this.hasSeveralEvents}}
                <PageNav
                  @noun="event"
                  @list={{this.events}}
                  @position={{@currentEnvPosition}}
                  @describe={{describeEvent}}
                  @navigate={{@envChangedAction}}
                />
              {{/if}}

              <div class="event-request">
                {{#if this.requestURL}}
                  {{#if this.event.REQUEST_METHOD}}
                    <span class="request-method">{{this.event.REQUEST_METHOD}}</span>
                  {{/if}}
                  <code class="request-url">{{this.requestURL}}</code>
                {{/if}}
                <button
                  class="show-env link-btn"
                  type="button"
                  {{on "click" this.showEnv}}
                >Environment</button>
              </div>
            </section>

            {{#if this.hasSeveralEvents}}
              <section class="event-breakdown">
                <h3>
                  {{#if this.hasOlderEvents}}
                    In the latest {{this.events.length}} events
                  {{else}}
                    In all {{this.events.length}} events
                  {{/if}}
                </h3>
                <EventTags
                  @events={{this.events}}
                  @current={{this.event}}
                  @navigate={{@envChangedAction}}
                />
              </section>
            {{/if}}

            <section class="event-env">
              <h3>Environment</h3>
              {{#if this.event}}
                <EnvTable @event={{this.event}} />
              {{else if @loadingEnv}}
                <p class="placeholder">Loading…</p>
              {{else}}
                <p class="placeholder">No environment was stored for this message.</p>
              {{/if}}
            </section>
          </aside>
        </div>
      {{else}}
        <p class="no-message placeholder">Select a message to see its details</p>
      {{/if}}
    </div>
  </template>
}
