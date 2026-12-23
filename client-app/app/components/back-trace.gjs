import Component from "@glimmer/component";
import { foldLibraryLines } from "client-app/lib/backtrace";

const BacktraceLine = <template>
  <div class="backtrace-line {{if @line.isLibrary 'library'}}">
    {{~#if @line.path~}}
      <span class="line-path">{{@line.path}}</span>
    {{~/if~}}
    {{~#if @line.url~}}
      <a
        class="line-file"
        href={{@line.url}}
        target="_blank"
        rel="noopener noreferrer"
      >{{@line.file}}</a>
    {{~else~}}
      <span class="line-file">{{@line.file}}</span>
    {{~/if~}}
    <span class="line-call">{{@line.call}}</span>
  </div>
</template>;

export default class BackTrace extends Component {
  get runs() {
    const runs = this.args.showAll
      ? [{ lines: this.args.lines, isFolded: false }]
      : foldLibraryLines(this.args.lines, { isLogCall: this.args.isLogCall });
    return runs.map((run, index) => ({
      ...run,
      // a new key closes the run again when showing another backtrace
      key: `${index} ${run.lines.length} ${run.lines[0]?.text}`,
    }));
  }

  <template>
    <div class="backtrace" ...attributes>
      {{#each this.runs key="key" as |run|}}
        {{#if run.isFolded}}
          <details class="backtrace-fold">
            <summary>{{run.lines.length}} library lines</summary>
            {{#each run.lines as |line|}}<BacktraceLine @line={{line}} />{{/each}}
          </details>
        {{else}}
          {{#each run.lines as |line|}}<BacktraceLine @line={{line}} />{{/each}}
        {{/if}}
      {{/each}}
      {{yield}}
    </div>
  </template>
}
