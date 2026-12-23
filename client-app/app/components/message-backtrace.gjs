import Component from "@glimmer/component";
import { fn, or } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { cached, tracked } from "@glimmer/tracking";
import BackTrace from "client-app/components/back-trace";
import { foldLibraryLines, parseBacktrace } from "client-app/lib/backtrace";
import { getLocalStorage, setLocalStorage } from "client-app/lib/utilities";

// Logster::ExceptionChain::MAX_EXCEPTIONS
const MAX_EXCEPTIONS = 10;
// longer chains only open their first and last exception
const MAX_OPEN_EXCEPTIONS = 3;

const TraceHeading = <template>
  {{#if @trace.label}}
    <span class="trace-label">{{@trace.label}}</span>
  {{/if}}
  {{#if @trace.exception}}
    <strong class="exception-class">{{@trace.exception.class}}</strong>
  {{/if}}
  {{#if @trace.isOrigin}}
    <span class="trace-origin">Original error</span>
  {{/if}}
</template>;

const TraceContent = <template>
  {{#if @trace.showMessage}}
    <div class="exception-message">{{@trace.exception.message}}</div>
  {{/if}}
  {{#if @trace.lines}}
    <BackTrace
      @lines={{@trace.lines}}
      @isLogCall={{@trace.isLogCall}}
      @showAll={{@showAll}}
    >
      {{#if @trace.sharedLines}}
        <div class="trace-shared">then the same
          {{@trace.sharedLines}}
          lines as
          {{@trace.sharedWith}}</div>
      {{/if}}
    </BackTrace>
  {{/if}}
</template>;

// A node hangs under what it explains, so the lines it shares with another
// backtrace are always those of its parent. Closing a node keeps its causes.
const TraceNode = <template>
  <li class="trace">
    {{#if @trace.isInTree}}
      <details open={{or @trace.isOpen @showAll}}>
        <summary class="trace-heading">
          <TraceHeading @trace={{@trace}} />
          <span class="trace-preview">{{@trace.preview}}</span>
        </summary>
        <TraceContent @trace={{@trace}} @showAll={{@showAll}} />
      </details>
    {{else}}
      {{#if @trace.showMessage}}
        <div class="trace-heading"><TraceHeading @trace={{@trace}} /></div>
      {{/if}}
      <TraceContent @trace={{@trace}} @showAll={{@showAll}} />
    {{/if}}

    {{#if @trace.child}}
      <ul class="trace-tree">
        <TraceNode @trace={{@trace.child}} @showAll={{@showAll}} />
      </ul>
    {{/if}}
  </li>
</template>;

// Shows a tree of exceptions, each above its cause and with its backtrace, or
// only the backtrace of the message when there are no exceptions.
export default class MessageBacktrace extends Component {
  @tracked showAll = getLocalStorage("showAllBacktraceLines", false);

  get exceptions() {
    return this.args.message.exceptions || [];
  }

  @cached
  get traces() {
    const { exceptions } = this;
    const { backtrace, env, title } = this.args.message;
    // an exception without its own backtrace is described by the message's
    const hasLogCall = Boolean(backtrace && exceptions[0]?.backtrace);
    const isInTree = exceptions.length > 1 || hasLogCall;
    const last = exceptions.length - 1;

    const traces = exceptions.map((exception, index) => {
      const isDescribedByMessage = index === 0 && !hasLogCall;
      const isInTitle =
        title.includes(exception.class) && title.includes(exception.message);

      return {
        exception,
        isInTree,
        isOpen:
          exceptions.length <= MAX_OPEN_EXCEPTIONS ||
          index === 0 ||
          index === last,
        isOrigin: index > 0 && index === last && !this.isCut,
        showMessage: isInTree || !isInTitle,
        preview: exception.message,
        label: index ? "Caused by" : hasLogCall && "While handling",
        lines: parseBacktrace(
          exception.backtrace || (isDescribedByMessage ? backtrace : null),
          env
        ),
        sharedLines: exception.shared_frames,
        sharedWith: index ? exceptions[index - 1].class : "the log call",
      };
    });

    if (hasLogCall) {
      const lines = parseBacktrace(backtrace, env);
      traces.unshift({
        isInTree,
        isOpen: true,
        isLogCall: true,
        preview: lines.find((line) => !line.isLibrary)?.file,
        label: "Logged from",
        lines,
      });
    } else if (backtrace && traces.length === 0) {
      traces.push({ lines: parseBacktrace(backtrace, env) });
    }

    return traces;
  }

  // Nests each node in its parent. The key makes Ember render new nodes for
  // another message or another choice of lines, so that the ones that were
  // opened or closed by hand start over.
  get trees() {
    const tree = this.traces.reduceRight(
      (child, trace) => ({ ...trace, child }),
      null
    );
    return tree
      ? [{ ...tree, key: `${this.args.message.key} ${this.showAll}` }]
      : [];
  }

  get isCut() {
    return this.exceptions.length >= MAX_EXCEPTIONS;
  }

  get canFold() {
    return this.traces.some(
      ({ lines, isInTree, isOpen, isLogCall }) =>
        (isInTree && !isOpen) ||
        foldLibraryLines(lines, { isLogCall }).some((run) => run.isFolded)
    );
  }

  @action
  setShowAll(showAll) {
    this.showAll = showAll;
    setLocalStorage("showAllBacktraceLines", showAll);
  }

  <template>
    <section class="message-backtrace" ...attributes>
      <div class="section-heading">
        <h3>Backtrace</h3>
        {{#if this.canFold}}
          <div class="segmented" role="group" aria-label="Backtrace lines">
            <button
              type="button"
              aria-pressed={{if this.showAll "false" "true"}}
              {{on "click" (fn this.setShowAll false)}}
            >App code</button>
            <button
              type="button"
              aria-pressed={{if this.showAll "true" "false"}}
              {{on "click" (fn this.setShowAll true)}}
            >All lines</button>
          </div>
        {{/if}}
      </div>

      {{#each this.trees key="key" as |tree|}}
        <ul class="trace-tree">
          <TraceNode @trace={{tree}} @showAll={{this.showAll}} />
        </ul>
      {{else}}
        <p class="placeholder">No backtrace was stored for this message.</p>
      {{/each}}
      {{#if this.isCut}}
        <p class="placeholder">Only the first
          {{MAX_EXCEPTIONS}}
          exceptions of a chain are stored.</p>
      {{/if}}
    </section>
  </template>
}
