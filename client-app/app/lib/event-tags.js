import Preload from "client-app/lib/preload";

const TAGS = [
  ["application_version", "Version"],
  ["hostname", "Server"],
  ["HTTP_HOST", "Site"],
  ["REQUEST_URI", "URL"],
];

// Counts the values of each tag, the most frequent first:
//   [{ key: "hostname", label: "Server", values: [{ value: "web-1", percent: 67, position: 0 }] }]
// `position` is the latest event with that value.
export function summarizeEvents(events) {
  const appKeys = Preload.get("env_expandable_keys") || [];
  const tags = [
    ...TAGS,
    ...appKeys
      .filter((key) => !TAGS.some(([known]) => known === key))
      .map((key) => [key, key]),
  ];

  return tags
    .map(([key, label]) => ({ key, label, values: countValues(events, key) }))
    .filter((tag) => tag.values.length > 0);
}

function countValues(events, key) {
  const counts = new Map();

  events.forEach((event, position) => {
    for (const value of new Set([event[key]].flat())) {
      if (value === undefined || value === null || value === "") {
        continue;
      }
      const text = String(value);
      const known = counts.get(text) || { value: text, count: 0, position };
      known.count += 1;
      counts.set(text, known);
    }
  });

  return [...counts.values()]
    .sort((a, b) => b.count - a.count)
    .map(({ value, count, position }) => ({
      value,
      position,
      percent: Math.round((count / events.length) * 100),
    }));
}
