import BackTrace from "client-app/components/back-trace";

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
          />{{#if exception.omitted_frames}}<div
              class="exception-omitted-frames"
            >… {{exception.omitted_frames}} more lines</div>{{/if}}</pre>
      {{/if}}
    </div>
  {{/each}}
</template>;

export default ExceptionChain;
