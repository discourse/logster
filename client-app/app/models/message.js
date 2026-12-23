import { gt } from "@ember/object/computed";
import EmberObject, { computed } from "@ember/object";
import { tracked } from "@glimmer/tracking";
import { ajax } from "client-app/lib/utilities";
import { getRootPath } from "client-app/lib/preload";

export default class Message extends EmberObject {
  @tracked env = null;
  @tracked protected = false;

  MAX_LEN = 200;

  @gt("count", 1) showCount;

  @computed("MAX_LEN", "expanded", "message.length")
  get hasMore() {
    return !this.expanded && this.message.length > this.MAX_LEN;
  }

  @computed("key")
  get shareUrl() {
    return `${getRootPath()}/show/${this.key}`;
  }

  @computed("MAX_LEN", "expanded", "message.length")
  get displayMessage() {
    let message = this.message;

    if (!this.expanded && this.message.length > this.MAX_LEN) {
      message = this.message.substr(0, this.MAX_LEN);
    }
    return message;
  }

  // The environment of each stored occurrence, from the latest to the oldest.
  // Messages that occurred once store a single object instead of a list.
  get events() {
    const events = Array.isArray(this.env) ? this.env : [this.env];
    return events.filter((event) => event && Object.keys(event).length > 0);
  }

  get title() {
    const [firstLine] = this.message.trim().split("\n");
    return firstLine.length > this.MAX_LEN
      ? `${firstLine.slice(0, this.MAX_LEN)}…`
      : firstLine;
  }

  // The full message, unless the title and the backtrace already show all of it.
  // Rails errors repeat a part of their backtrace in the message.
  get details() {
    const [firstLine, ...lines] = this.message.trim().split("\n");
    const backtrace = new Set(this.backtrace?.split("\n"));
    const isRepeated =
      firstLine === this.title &&
      lines.every((line) => !line.trim() || backtrace.has(line));
    return isRepeated ? null : this.message;
  }

  get canSolve() {
    return (
      this.events.some((event) => event.application_version) &&
      this.backtrace?.length > 0
    );
  }

  @computed("severity")
  get rowClass() {
    switch (this.severity) {
      case 0:
        return "debug";
      case 1:
        return "info";
      case 2:
        return "warn";
      case 3:
        return "error";
      case 4:
        return "fatal";
      default:
        return "unknown";
    }
  }

  @computed("severity")
  get glyph() {
    switch (this.severity) {
      case 0:
        return "";
      case 1:
        return "";
      case 2:
        return "exclamation-circle";
      case 3:
        return "times-circle";
      case 4:
        return "times-circle";
      default:
        return "question-circle";
    }
  }

  get prefix() {
    return "fas";
  }

  @computed("severity")
  get klass() {
    switch (this.severity) {
      case 0:
        return "";
      case 1:
        return "";
      case 2:
        return "warning";
      case 3:
        return "error";
      case 4:
        return "fatal";
      default:
        return "unknown";
    }
  }

  loadEnv() {
    return ajax(`/fetch-env/${this.key}.json`);
  }

  expand() {
    this.set("expanded", true);
  }

  solve() {
    return ajax(`/solve/${this.key}`, { type: "PUT" });
  }

  destroy() {
    return ajax(`/message/${this.key}`, { type: "DELETE" });
  }

  async protect() {
    await ajax(`/protect/${this.key}`, { type: "PUT" });
    this.set("protected", true);
  }

  async unprotect() {
    await ajax(`/unprotect/${this.key}`, { type: "DELETE" });
    this.set("protected", false);
  }
}
