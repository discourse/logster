import Preload from "client-app/lib/preload";

const MIN_FOLDED_LINES = 3;

// Lines of gems and of Ruby itself, in the formats that end up in backtraces:
//   /usr/lib/ruby/gems/3.4.0/gems/rack-3.2.9/lib/rack/etag.rb:29
//   rack-3.2.9/lib/rack/etag.rb:29            (`gems_dir` was removed)
//   actionview (8.1.4) lib/action_view/base.rb:281            (from Rails)
//   /usr/lib/ruby/3.4.0/net/http.rb:1             <internal:kernel>:90
const LIBRARY_LINE = new RegExp(
  [
    /^<internal:/,
    /^[\w.-]+-\d+(\.\w+)+\//,
    /^[\w.-]+ \(\d[\w.]*\) /,
    /\/gems\/[\w.-]+-\d[\w.]*\//,
    /\/bundler\/gems\//,
    /\/ruby\/\d[\w.]*\//,
  ]
    .map((format) => format.source)
    .join("|")
);

export function parseBacktrace(backtrace, env) {
  if (!backtrace) {
    return [];
  }

  const lines = backtrace.split("\n");
  const version = applicationVersion(env);
  // the root of an app can change with every release, so other paths only
  // belong to libraries when the backtrace also has lines of this release
  const appRoot = appendSlash(Preload.get("root_dir"));
  const isFromThisRelease = lines.some((line) => isInside(line, appRoot));

  return lines.map((line) => {
    const text = displayLine(line);
    const [, path, file = text, call] =
      text.match(/^([^:]*\/)?([^/:]+:\d+)(.*)$/) || [];
    return {
      text,
      path,
      file,
      call,
      url: findGithubURL(line, shortenLine(line), version),
      isLibrary:
        isLibrary(line) || (isFromThisRelease && isOutsideApp(line, appRoot)),
    };
  });
}

// Splits lines into runs and folds the long runs of library lines. The first
// line of an exception is never folded, because the error happened there. The
// first lines of a log call are in the logger, so they can be folded.
export function foldLibraryLines(lines, { isLogCall = false } = {}) {
  if (lines.every((line) => line.isLibrary)) {
    return lines.length > 0 ? [{ lines, isFolded: false }] : [];
  }

  const runs = [];
  lines.forEach((line, index) => {
    const isFolded = line.isLibrary && (isLogCall || index > 0);
    if (runs.at(-1)?.isFolded === isFolded) {
      runs.at(-1).lines.push(line);
    } else {
      runs.push({ lines: [line], isFolded });
    }
  });

  return runs.map((run) => ({
    ...run,
    isFolded: run.isFolded && run.lines.length >= MIN_FOLDED_LINES,
  }));
}

function isInside(line, directory) {
  return Boolean(directory) && line.startsWith(directory);
}

function isLibrary(line) {
  return isInside(line, Preload.get("gems_dir")) || LIBRARY_LINE.test(line);
}

function isOutsideApp(line, appRoot) {
  return (
    line.startsWith("/") &&
    !isInside(line, appRoot) &&
    !projectDirectories().some(({ path }) => line.startsWith(path))
  );
}

function applicationVersion(env) {
  const event = [env].flat().find((e) => e?.application_version);
  return event?.application_version || Preload.get("application_version");
}

function projectDirectories() {
  return Preload.get("directories") || [];
}

function appendSlash(str) {
  if (str && str[str.length - 1] !== "/") {
    return `${str}/`;
  }
  return str;
}

function shortenLine(line) {
  const gemsDir = Preload.get("gems_dir");
  return line.startsWith(gemsDir) ? line.substring(gemsDir.length) : line;
}

function displayLine(line) {
  const shortenedLine = shortenLine(line);
  const rootDir = appendSlash(Preload.get("root_dir"));
  return rootDir && shortenedLine.startsWith(rootDir)
    ? shortenedLine.substring(rootDir.length)
    : shortenedLine;
}

function assembleURL({ repo, path, filename, lineNumber, commitSha = null }) {
  let url = appendSlash(repo);

  if (!/\/tree\//.test(url)) {
    url += "blob/";
    url += commitSha ? `${commitSha}/` : "master/";
  }

  url += path + filename;

  if (/^[0-9]+$/.test(lineNumber)) {
    url += `#L${lineNumber}`;
  }

  return url;
}

function findGithubURL(line, shortenedLine, version) {
  if (!Preload.get("backtrace_links_enabled")) {
    return null;
  }

  const isGem = line.startsWith(Preload.get("gems_dir"));
  const isApp = projectDirectories().some(({ path }) => line.startsWith(path));

  return isGem || !isApp
    ? githubURLForGem(shortenedLine)
    : githubURLForApp(line, version);
}

function githubURLForGem(line) {
  const [, gemWithVersion, path, filename, lineNumber] =
    line.match(/^\/?([^/]+)\/([^:]*\/)([^/:]+):(\d+):/) || [];
  if (!gemWithVersion) {
    return null;
  }

  const match = Preload.get("gems_data")
    .filter((gem) => gemWithVersion.startsWith(`${gem.name}-`))
    .sort((a, b) => b.name.length - a.name.length)[0];

  return match
    ? assembleURL({ repo: match.url, path, filename, lineNumber })
    : null;
}

function githubURLForApp(line, version) {
  const match = projectDirectories()
    .filter((directory) => line.startsWith(directory.path))
    .sort((a, b) => b.path.length - a.path.length)[0];

  if (!match) {
    return null;
  }

  const lineWithoutRoot = line.substring(appendSlash(match.path).length);
  const [, path = "", filename, lineNumber] =
    lineWithoutRoot.match(/^([^:]*\/)?([^/:]+):(\d+):/) || [];
  if (!filename) {
    return null;
  }

  return assembleURL({
    repo: match.url,
    path,
    filename,
    lineNumber,
    commitSha: match.main_app ? version : null,
  });
}
