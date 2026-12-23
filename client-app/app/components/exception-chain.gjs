import BackTrace from "client-app/components/back-trace";

function enclosing(exceptions, index) {
  return index ? exceptions[index - 1].class : "the log call below";
}

const ExceptionChain = <template>
  {{#each @exceptions as |exception index|}}
    <div class="exception">
      <div class="exception-title">
        {{if index "Caused by"}}
        <strong>{{exception.class}}</strong>:
        <span class="exception-message">{{exception.message}}</span>
      </div>
      {{#if exception.backtrace}}
        <pre><BackTrace
            @backtrace={{exception.backtrace}}
            @env={{@env}}
          />{{#if exception.shared_frames}}<div
              class="exception-shared-frames"
            >then the same {{exception.shared_frames}} lines as {{enclosing @exceptions index}}</div>{{/if}}</pre>
      {{/if}}
    </div>
  {{/each}}
</template>;

export default ExceptionChain;
