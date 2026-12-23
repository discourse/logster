import Component from "@glimmer/component";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { tracked } from "@glimmer/tracking";
import BackTrace from "client-app/components/back-trace";
import { foldLibraryLines, parseBacktrace } from "client-app/lib/backtrace";
import { getLocalStorage, setLocalStorage } from "client-app/lib/utilities";

// A node hangs under what it explains, so the lines it shares with another
// backtrace are always those of its parent.
const TraceNode = <template>
  <li class="trace">
    {{#if @trace.heading}}
      <div class="trace-heading">
        {{#if @trace.label}}
          <span class="trace-label">{{@trace.label}}</span>
        {{/if}}
        {{#if @trace.exception}}
          <strong class="exception-class">{{@trace.exception.class}}</strong>
        {{/if}}
      </div>
      {{#if @trace.exception}}
        <div class="exception-message">{{@trace.exception.message}}</div>
      {{/if}}
    {{/if}}

    {{#if @trace.lines}}
      <BackTrace
        @lines={{@trace.lines}}
        @isLogCall={{@trace.isLogCall}}
        @showAll={{@showAll}}
      />
    {{/if}}
    {{#if @trace.sharedLines}}
      <div class="trace-shared">then the same
        {{@trace.sharedLines}}
        lines as
        {{@trace.sharedWith}}</div>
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

  get traces() {
    const { backtrace, env, title } = this.args.message;
    const exceptions = this.args.message.exceptions || [];
    // an exception without its own backtrace is described by the message's
    const hasLogCall = backtrace && exceptions[0]?.backtrace;

    const traces = exceptions.map((exception, index) => {
      const isDescribedByMessage = index === 0 && !hasLogCall;
      const isInTitle =
        isDescribedByMessage &&
        title.includes(exception.class) &&
        title.includes(exception.message);

      return {
        exception,
        heading: exceptions.length > 1 || !isInTitle,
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
      traces.unshift({
        isLogCall: true,
        heading: true,
        label: "Logged from",
        lines: parseBacktrace(backtrace, env),
      });
    } else if (backtrace && traces.length === 0) {
      traces.push({ lines: parseBacktrace(backtrace, env) });
    }

    return traces;
  }

  get tree() {
    return this.traces.reduceRight(
      (child, trace) => ({ ...trace, child }),
      null
    );
  }

  get canFold() {
    return this.traces.some(({ lines, isLogCall }) =>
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

      {{#if this.tree}}
        <ul class="trace-tree">
          <TraceNode @trace={{this.tree}} @showAll={{this.showAll}} />
        </ul>
      {{else}}
        <p class="placeholder">No backtrace was stored for this message.</p>
      {{/if}}
    </section>
  </template>
}
