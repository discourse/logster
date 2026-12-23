import moment from "moment";
import Preload, { getRootPath } from "client-app/lib/preload";

export function applyRequestHeaders(xhr, settings = {}) {
  if (settings.headers) {
    for (const [header, value] of Object.entries(settings.headers)) {
      xhr.setRequestHeader(header, value);
    }
  }

  xhr.setRequestHeader("X-SILENCE-LOGGER", true);
  xhr.setRequestHeader("X-Requested-With", "XMLHttpRequest");
}

export function ajax(url, settings) {
  // eslint-disable-next-line no-restricted-globals
  return new Promise((resolve, reject) => {
    settings ||= {};
    const xhr = new XMLHttpRequest();
    url = getRootPath() + url;

    if (settings.data) {
      for (const [param, value] of Object.entries(settings.data)) {
        url += url.includes("?") ? "&" : "?";
        url += `${param}=${encodeURIComponent(value)}`;
      }
    }

    xhr.open(settings.method || settings.type || "GET", url);
    applyRequestHeaders(xhr, settings);

    xhr.onreadystatechange = () => {
      if (xhr.readyState === 4) {
        let status = xhr.status;
        if ((status >= 200 && status < 300) || status === 304) {
          const type = xhr.getResponseHeader("Content-Type");
          let data = xhr.responseText;
          if (/\bjson\b/.test(type)) {
            data = JSON.parse(data);
          }
          resolve(data);
        } else {
          reject(xhr);
        }
      }
    };

    xhr.send();
  });
}

export async function preloadOrAjax(url, settings) {
  const preloaded = Preload.get(url.replace(".json", ""));
  if (preloaded) {
    return preloaded;
  } else {
    return await ajax(url, settings);
  }
}

let HIDDEN_PROPERTY;
let TITLE;
let TITLE_COUNT;

export function updateHiddenProperty(property) {
  HIDDEN_PROPERTY = property;
}

export function isHidden() {
  if (HIDDEN_PROPERTY !== undefined) {
    return document[HIDDEN_PROPERTY];
  } else {
    return !document.hasFocus;
  }
}

export function increaseTitleCount(increment) {
  if (!isHidden()) {
    return;
  }

  TITLE ||= document.title;
  TITLE_COUNT ||= 0;
  TITLE_COUNT += increment;
  document.title = `${TITLE} (${TITLE_COUNT})`;
}

export function resetTitleCount() {
  TITLE_COUNT = 0;
  document.title = TITLE || document.title;
}

export function formatTime(timestamp) {
  const time = moment(timestamp);
  const now = moment();

  if (time.diff(now.startOf("day")) > 0) {
    return time.format("h:mm a");
  } else if (time.diff(now.startOf("week")) > 0) {
    return time.format("dd h:mm a");
  } else if (time.diff(now.startOf("year")) > 0) {
    return time.format("D MMM h:mm a");
  } else {
    return time.format("D MMM YY");
  }
}

export function setLocalStorage(key, value, prefix = true) {
  try {
    if (window.localStorage) {
      key = prefix ? "logster-" + key : key;
      window.localStorage.setItem(key, value);
    }
  } catch {
    /* do nothing */
  }
}

export function getLocalStorage(key, fallback, prefix = true) {
  try {
    if (window.localStorage) {
      key = prefix ? "logster-" + key : key;
      const value = window.localStorage.getItem(key);
      if (value === null) {
        // key doesn't exist
        return fallback;
      }
      if (value === "true") {
        return true;
      }
      if (value === "false") {
        return false;
      }
      // Add more cases here for numbers, null, undefined etc. as/when needed
      return value;
    } else {
      return fallback;
    }
  } catch {
    return fallback;
  }
}
